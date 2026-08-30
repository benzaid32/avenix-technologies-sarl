param(
    [switch] $ValidateOnly,
    [switch] $RenderSqlBase64
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($ValidateOnly -and $RenderSqlBase64) {
    throw 'Choose either ValidateOnly or RenderSqlBase64.'
}

$projectRef = 'sqdwouelegomxcodahak'
$migrationVersion = '20260828000006'
$migrationName = 'property_profile_and_capacity_changes'
$expectedMigrationHash = '55EDC16927E021CD9B63CA394F18C500D2385644F49E5025E41274D53847603C'
$migrationPath = Join-Path $PSScriptRoot '..\..\supabase\migrations\20260828000006_property_profile_and_capacity_changes.sql'

$actualMigrationHash = (Get-FileHash -LiteralPath $migrationPath -Algorithm SHA256).Hash
if ($actualMigrationHash -cne $expectedMigrationHash) {
    throw 'Migration 006 hash mismatch. No request was sent.'
}

$migrationText = [System.IO.File]::ReadAllText($migrationPath)
$beginMatches = [regex]::Matches($migrationText, '(?im)^[\t ]*begin;[\t ]*\r?$')
$commitMatches = [regex]::Matches($migrationText, '(?im)^[\t ]*commit;[\t ]*\r?$')
if ($beginMatches.Count -ne 1 -or $commitMatches.Count -ne 1) {
    throw 'Migration wrapper validation failed. No request was sent.'
}
if ($beginMatches[0].Index -ge $commitMatches[0].Index) {
    throw 'Migration wrapper order is invalid. No request was sent.'
}
if ($migrationText.Contains('$avenix_history$')) {
    throw 'Migration contains the reserved ledger delimiter. No request was sent.'
}
if ([regex]::IsMatch($migrationText, '(?m)^[\t ]*\\')) {
    throw 'Migration contains a client meta-command. No request was sent.'
}

# Remove only the validated outer wrapper. The exact original text is ledgered.
$innerMigration = $migrationText.Remove($commitMatches[0].Index, $commitMatches[0].Length)
$innerMigration = $innerMigration.Remove($beginMatches[0].Index, $beginMatches[0].Length)
$historyPreflight = @'
do $avenix_history_preflight$
declare
  expected_history constant text[] := array[
    '20260820000001:initial_tenancy',
    '20260820000002:access_control',
    '20260826000003:harden_rls_auto_enable_grants',
    '20260826000004:founder_control_plane',
    '20260827000005:generic_property_onboarding'
  ];
  founder_migration_statements text[];
  onboarding_migration_statements text[];
  founder_migration_digest text;
  onboarding_migration_digest text;
begin
  if current_user <> 'postgres' then
    raise exception 'Migration 006 executor must run as postgres';
  end if;

  if (select array_agg(
        migration.version || ':' || migration.name
        order by migration.version
      )
      from supabase_migrations.schema_migrations as migration)
      is distinct from expected_history then
    raise exception 'Migration 006 executor requires exact hosted history 001 through 005';
  end if;

  select migration.statements
    into strict founder_migration_statements
  from supabase_migrations.schema_migrations as migration
  where migration.version = '20260826000004'
    and migration.name = 'founder_control_plane';

  select migration.statements
    into strict onboarding_migration_statements
  from supabase_migrations.schema_migrations as migration
  where migration.version = '20260827000005'
    and migration.name = 'generic_property_onboarding';

  if cardinality(founder_migration_statements) is distinct from 1
    or cardinality(onboarding_migration_statements) is distinct from 1 then
    raise exception 'Migration 004 or 005 ledger cardinality is incorrect';
  end if;

  founder_migration_digest := pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(founder_migration_statements[1], 'UTF8'),
      'sha256'
    ),
    'hex'
  );
  onboarding_migration_digest := pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(onboarding_migration_statements[1], 'UTF8'),
      'sha256'
    ),
    'hex'
  );

  if founder_migration_digest is distinct from
      'e5022e774209b687dfd131e70473d14c4394cc414bd9f0224f2ef68b83e327b3'
    or onboarding_migration_digest is distinct from
      'e670f7c79860d064c895776dcdad89c174f0cda9a0a15203d45a122ca129fcef' then
    raise exception 'Migration 004 or 005 ledger digest is incorrect';
  end if;
end;
$avenix_history_preflight$;
'@
$ledgerStatement = "insert into supabase_migrations.schema_migrations(version, name, statements) values ('$migrationVersion', '$migrationName', array[`$avenix_history`$" + $migrationText + "`$avenix_history`$]);"
$atomicSql = "begin;`r`n" + $historyPreflight + "`r`n" + $innerMigration + "`r`n" + $ledgerStatement + "`r`ncommit;"

if ($ValidateOnly) {
    [ordered]@{
        status = 'VALIDATED_ONLY'
        project_ref = $projectRef
        migration_sha256 = $actualMigrationHash
        migration_version = $migrationVersion
        migration_name = $migrationName
        atomic_query_characters = $atomicSql.Length
        wrapper_begin_count = $beginMatches.Count
        wrapper_commit_count = $commitMatches.Count
    } | ConvertTo-Json -Compress
    exit 0
}

if ($RenderSqlBase64) {
    Write-Output ([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($atomicSql)))
    exit 0
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class AvenixMigration006CredentialReader
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct Credential
    {
        public UInt32 Flags;
        public UInt32 Type;
        public IntPtr TargetName;
        public IntPtr Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public UInt32 CredentialBlobSize;
        public IntPtr CredentialBlob;
        public UInt32 Persist;
        public UInt32 AttributeCount;
        public IntPtr Attributes;
        public IntPtr TargetAlias;
        public IntPtr UserName;
    }

    [DllImport("advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredRead(string target, UInt32 type, UInt32 flags, out IntPtr credential);

    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern void CredFree(IntPtr credential);
}
'@

$credentialPointer = [IntPtr]::Zero
$accessToken = $null
try {
    if (-not [AvenixMigration006CredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'The existing Supabase CLI credential is unavailable. No request was sent.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure(
        $credentialPointer,
        [type][AvenixMigration006CredentialReader+Credential]
    )
    $credentialBytes = New-Object byte[] $credential.CredentialBlobSize
    [Runtime.InteropServices.Marshal]::Copy($credential.CredentialBlob, $credentialBytes, 0, $credential.CredentialBlobSize)
    foreach ($candidate in @(
        [Text.Encoding]::UTF8.GetString($credentialBytes).Trim([char]0).Trim(),
        [Text.Encoding]::Unicode.GetString($credentialBytes).Trim([char]0).Trim()
    )) {
        if ($candidate -cmatch '^sbp_[A-Za-z0-9_-]+$') {
            $accessToken = $candidate
            break
        }
    }
    [Array]::Clear($credentialBytes, 0, $credentialBytes.Length)
    if ([string]::IsNullOrWhiteSpace($accessToken)) {
        throw 'The stored Supabase CLI credential has an unexpected format. No request was sent.'
    }

    $requestBody = @{ query = $atomicSql } | ConvertTo-Json -Compress
    $null = Invoke-RestMethod `
        -Uri "https://api.supabase.com/v1/projects/$projectRef/database/query" `
        -Method Post `
        -Headers @{ Authorization = "Bearer $accessToken" } `
        -ContentType 'application/json' `
        -Body $requestBody `
        -TimeoutSec 120

    Write-Output 'ATOMIC_MIGRATION_006_OK'
}
catch {
    $statusCode = $null
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
        $statusCode = [int]$_.Exception.Response.StatusCode
    }
    if ($null -ne $statusCode) {
        Write-Error "Atomic migration 006 failed with Management API HTTP status $statusCode. Release stopped."
    }
    else {
        $safeMessage = $_.Exception.Message -replace 'sbp_[A-Za-z0-9_-]+', '[REDACTED]'
        Write-Error "Atomic migration 006 failed: $safeMessage Release stopped."
    }
    exit 1
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) {
        [AvenixMigration006CredentialReader]::CredFree($credentialPointer)
    }
}
