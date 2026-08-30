param(
  [Parameter(Mandatory = $true)]
  [string]$Database,

  [string]$HostName = '127.0.0.1',
  [int]$Port = 55432,
  [string]$DatabaseUser = 'postgres',
  [string]$PsqlPath,
  [string]$PostgresLogPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repositoryRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path

if ([string]::IsNullOrWhiteSpace($PsqlPath)) {
  $PsqlPath = Join-Path $repositoryRoot '.tmp\postgresql-17.11\pgsql\bin\psql.exe'
}

if ([string]::IsNullOrWhiteSpace($PostgresLogPath)) {
  $PostgresLogPath = Join-Path $repositoryRoot '.tmp\pg17.log'
}

$resolvedPsqlPath = (Resolve-Path -LiteralPath $PsqlPath).Path
$resolvedLogPath = (Resolve-Path -LiteralPath $PostgresLogPath).Path
$recipientCanary = 'unhandled-recipient-canary-029@example.invalid'

# Move any pending checkpoint telemetry before the strict byte boundary.
& $resolvedPsqlPath -X -v ON_ERROR_STOP=1 -h $HostName -p $Port -U $DatabaseUser -d $Database -c 'checkpoint' | Out-Null
if ($LASTEXITCODE -ne 0) {
  throw 'Could not establish a clean PostgreSQL log boundary'
}

$logOffset = (Get-Item -LiteralPath $resolvedLogPath).Length

# This is deliberately an uncaught, production-shaped authenticated RPC call.
# AAL1 denial occurs before case lookup, but the raw SQL statement contains a
# recipient canary that would leak if PostgreSQL logged STATEMENT or CONTEXT.
$clientSql = @"
\set ON_ERROR_STOP on
set role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub":"69000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}',
  false
);
select *
from public.control_request_initial_owner_authorization(
  '69000000-0000-4000-8000-000000000002',
  1,
  '$recipientCanary',
  'verified_initial_owner_request',
  '69000000-0000-4000-8000-000000000003'
);
"@

$priorErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
  $clientOutput = $clientSql |
    & $resolvedPsqlPath -X -v ON_ERROR_STOP=1 -h $HostName -p $Port -U $DatabaseUser -d $Database 2>&1
  $clientExitCode = $LASTEXITCODE
}
finally {
  $ErrorActionPreference = $priorErrorActionPreference
}
$clientText = ($clientOutput | Out-String)

if ($clientExitCode -eq 0) {
  throw 'Unhandled authenticated denial unexpectedly succeeded'
}

if ($clientText -notmatch 'ERROR:\s+Platform AAL2 authentication is required') {
  throw 'Unhandled client did not receive the fixed AAL2 denial'
}

$logStream = [System.IO.File]::Open(
  $resolvedLogPath,
  [System.IO.FileMode]::Open,
  [System.IO.FileAccess]::Read,
  [System.IO.FileShare]::ReadWrite
)

try {
  [void]$logStream.Seek($logOffset, [System.IO.SeekOrigin]::Begin)
  $logReader = [System.IO.StreamReader]::new($logStream)
  try {
    $newLogSegment = $logReader.ReadToEnd()
  }
  finally {
    $logReader.Dispose()
  }
}
finally {
  $logStream.Dispose()
}

$nonEmptyLines = @(
  $newLogSegment -split "`r?`n" |
    Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
)

$allowedLogPattern = '^\d{4}-\d{2}-\d{2} .+ \[\d+\] LOG:\s+AVENIX_CONTROL_DENIAL reason_code=control\.auth\.aal2_required$'
$allowedErrorPattern = '^\d{4}-\d{2}-\d{2} .+ \[\d+\] ERROR:\s+Platform AAL2 authentication is required$'

$unexpectedLogShape = ($nonEmptyLines.Count -ne 2) -or ($nonEmptyLines[0] -notmatch $allowedLogPattern) -or ($nonEmptyLines[1] -notmatch $allowedErrorPattern)
if ($unexpectedLogShape) {
  throw "Unhandled denial log segment was not exactly the two allowlisted PII-free records:`n$newLogSegment"
}

$leakedSensitiveContext = ($newLogSegment -match [regex]::Escape($recipientCanary)) -or ($newLogSegment -match '(?m)CONTEXT:') -or ($newLogSegment -match '(?m)STATEMENT:')
if ($leakedSensitiveContext) {
  throw 'Unhandled denial log leaked caller context, statement, or recipient canary'
}

# Exercise failures after successful AAL2/operator authentication. These paths
# prove that the sensitive request/review functions themselves suppress the
# caller statement and PL/pgSQL context for every exception they propagate, not
# only denials raised by the nested authorization primitive.
$requesterId = '69000000-0000-4000-8000-000000000011'
$reviewerId = '69000000-0000-4000-8000-000000000012'
$totpTimestamp = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

$setupSql = @"
\set ON_ERROR_STOP on
begin;
insert into auth.users (
  id, aud, role, email, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  (
    '$requesterId', 'authenticated', 'authenticated',
    'control-log-requester-029@example.invalid', statement_timestamp(),
    '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
    statement_timestamp(), statement_timestamp()
  ),
  (
    '$reviewerId', 'authenticated', 'authenticated',
    'control-log-reviewer-029@example.invalid', statement_timestamp(),
    '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
    statement_timestamp(), statement_timestamp()
  );
insert into app_private.control_operator_principals (
  user_id, operator_role, authority_reference, expires_at
) values
  (
    '$requesterId', 'requester', 'synthetic-log-requester-029',
    statement_timestamp() + interval '1 day'
  ),
  (
    '$reviewerId', 'reviewer', 'synthetic-log-reviewer-029',
    statement_timestamp() + interval '1 day'
  );
commit;
"@

$setupOutput = $setupSql |
  & $resolvedPsqlPath -X -v ON_ERROR_STOP=1 -h $HostName -p $Port -U $DatabaseUser -d $Database 2>&1
if ($LASTEXITCODE -ne 0) {
  throw "Could not create reserved log-verification principals:`n$($setupOutput | Out-String)"
}

function Get-NewPostgresLogSegment {
  param([long]$Offset)

  $stream = [System.IO.File]::Open(
    $resolvedLogPath,
    [System.IO.FileMode]::Open,
    [System.IO.FileAccess]::Read,
    [System.IO.FileShare]::ReadWrite
  )

  try {
    [void]$stream.Seek($Offset, [System.IO.SeekOrigin]::Begin)
    $reader = [System.IO.StreamReader]::new($stream)
    try {
      return $reader.ReadToEnd()
    }
    finally {
      $reader.Dispose()
    }
  }
  finally {
    $stream.Dispose()
  }
}

function Assert-SensitiveRpcFailureLog {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Sql,
    [Parameter(Mandatory = $true)]
    [string]$ExpectedClientError,
    [Parameter(Mandatory = $true)]
    [string]$CommandName,
    [Parameter(Mandatory = $true)]
    [string]$SqlState,
    [Parameter(Mandatory = $true)]
    [string]$Canary
  )

  & $resolvedPsqlPath -X -v ON_ERROR_STOP=1 -h $HostName -p $Port -U $DatabaseUser -d $Database -c 'checkpoint' | Out-Null
  if ($LASTEXITCODE -ne 0) {
    throw "Could not establish a clean log boundary for $CommandName"
  }

  $offset = (Get-Item -LiteralPath $resolvedLogPath).Length
  $savedPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $output = $Sql |
      & $resolvedPsqlPath -X -v ON_ERROR_STOP=1 -h $HostName -p $Port -U $DatabaseUser -d $Database 2>&1
    $exitCode = $LASTEXITCODE
  }
  finally {
    $ErrorActionPreference = $savedPreference
  }

  $outputText = $output | Out-String
  if ($exitCode -eq 0 -or $outputText -notmatch [regex]::Escape($ExpectedClientError)) {
    throw "Sensitive RPC $CommandName unexpectedly succeeded or changed its fixed client error:`n$outputText"
  }

  $segment = Get-NewPostgresLogSegment -Offset $offset
  $lines = @(
    $segment -split "`r?`n" |
      Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
  )
  $safeCommand = [regex]::Escape($CommandName)
  $safeState = [regex]::Escape($SqlState)
  $failurePattern = "^\d{4}-\d{2}-\d{2} .+ \[\d+\] LOG:\s+AVENIX_CONTROL_SENSITIVE_RPC_FAILURE command=$safeCommand sqlstate=$safeState$"
  $errorPattern = "^\d{4}-\d{2}-\d{2} .+ \[\d+\] ERROR:\s+$([regex]::Escape($ExpectedClientError))$"

  if ($lines.Count -ne 2 -or $lines[0] -notmatch $failurePattern -or $lines[1] -notmatch $errorPattern) {
    throw "Sensitive RPC $CommandName emitted a non-allowlisted log shape:`n$segment"
  }

  if ($segment -match [regex]::Escape($Canary) -or $segment -match '(?m)CONTEXT:' -or $segment -match '(?m)STATEMENT:') {
    throw "Sensitive RPC $CommandName leaked caller context, statement, or recipient canary"
  }
}

try {
  $requestFailureCanary = 'post-auth-request-canary-029@example.invalid'
  $requestFailureSql = @"
\set ON_ERROR_STOP on
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '$requesterId',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', $totpTimestamp
    ))
  )::text,
  false
);
set role authenticated;
select * from public.control_request_initial_owner_authorization(
  null,
  1,
  '$requestFailureCanary',
  'verified_initial_owner_request',
  '69000000-0000-4000-8000-000000000013'
);
"@
  Assert-SensitiveRpcFailureLog `
    -Sql $requestFailureSql `
    -ExpectedClientError 'A verified initial-owner request is required' `
    -CommandName 'control.initial_owner.request' `
    -SqlState '22023' `
    -Canary $requestFailureCanary

  $reviewFailureCanary = 'post-auth-review-canary-029@example.invalid'
  $reviewFailureSql = @"
\set ON_ERROR_STOP on
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '$reviewerId',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', $totpTimestamp
    ))
  )::text,
  false
);
set role authenticated;
select * from public.control_review_initial_owner_authorization(
  null,
  1,
  '$reviewFailureCanary',
  'approve',
  'verified_recipient_approved',
  '69000000-0000-4000-8000-000000000014'
);
"@
  Assert-SensitiveRpcFailureLog `
    -Sql $reviewFailureSql `
    -ExpectedClientError 'A fixed recipient review decision is required' `
    -CommandName 'control.initial_owner.review' `
    -SqlState '22023' `
    -Canary $reviewFailureCanary
}
finally {
  $cleanupSql = @"
\set ON_ERROR_STOP on
begin;
delete from app_private.control_operator_principals
where user_id in ('$requesterId'::uuid, '$reviewerId'::uuid);
delete from auth.users
where id in ('$requesterId'::uuid, '$reviewerId'::uuid);
commit;
"@
  $cleanupOutput = $cleanupSql |
    & $resolvedPsqlPath -X -v ON_ERROR_STOP=1 -h $HostName -p $Port -U $DatabaseUser -d $Database 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw "Could not clean reserved log-verification principals:`n$($cleanupOutput | Out-String)"
  }
}

# Prove the suppression is scoped to the denial primitive. An unrelated
# unhandled error must retain ordinary PostgreSQL statement logging.
$unrelatedCanary = 'unrelated-error-canary-029'
$unrelatedLogOffset = (Get-Item -LiteralPath $resolvedLogPath).Length
$priorErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
  $unrelatedOutput = "select 1 / 0 /* $unrelatedCanary */;" |
    & $resolvedPsqlPath -X -v ON_ERROR_STOP=1 -h $HostName -p $Port -U $DatabaseUser -d $Database 2>&1
  $unrelatedExitCode = $LASTEXITCODE
}
finally {
  $ErrorActionPreference = $priorErrorActionPreference
}

$unrelatedClientFailedUnexpectedly = ($unrelatedExitCode -eq 0) -or (($unrelatedOutput | Out-String) -notmatch 'ERROR:\s+division by zero')
if ($unrelatedClientFailedUnexpectedly) {
  throw 'Unrelated control verification error unexpectedly succeeded or changed message'
}

$logStream = [System.IO.File]::Open(
  $resolvedLogPath,
  [System.IO.FileMode]::Open,
  [System.IO.FileAccess]::Read,
  [System.IO.FileShare]::ReadWrite
)

try {
  [void]$logStream.Seek($unrelatedLogOffset, [System.IO.SeekOrigin]::Begin)
  $logReader = [System.IO.StreamReader]::new($logStream)
  try {
    $unrelatedLogSegment = $logReader.ReadToEnd()
  }
  finally {
    $logReader.Dispose()
  }
}
finally {
  $logStream.Dispose()
}

$unrelatedLoggingWasSuppressed = ($unrelatedLogSegment -notmatch 'ERROR:\s+division by zero') -or ($unrelatedLogSegment -notmatch 'STATEMENT:') -or ($unrelatedLogSegment -notmatch [regex]::Escape($unrelatedCanary))
if ($unrelatedLoggingWasSuppressed) {
  throw 'Denial-specific suppression leaked into unrelated PostgreSQL error logging'
}

Write-Output 'PASS 029_control_plane_unhandled_denial_log.verify'
Write-Output 'Observed exactly one fixed denial event and one fixed 42501 error; no caller SQL/context/canary.'
Write-Output 'Observed fixed post-auth request/review failures with no caller SQL/context/recipient canary.'
Write-Output 'Unrelated error retained ordinary PostgreSQL statement logging.'
