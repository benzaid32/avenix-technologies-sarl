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
$migrationVersion = '20260827000005'
$migrationName = 'generic_property_onboarding'
$expectedMigrationHash = 'E670F7C79860D064C895776DCDAD89C174F0CDA9A0A15203D45A122CA129FCEF'
$migrationPath = Join-Path $PSScriptRoot '..\..\supabase\migrations\20260827000005_generic_property_onboarding.sql'

$actualMigrationHash = (Get-FileHash -LiteralPath $migrationPath -Algorithm SHA256).Hash
if ($actualMigrationHash -cne $expectedMigrationHash) {
    throw 'Migration 005 hash mismatch. No request was sent.'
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

# Remove only the validated outer wrapper. The original full text is ledgered.
$innerMigration = $migrationText.Remove($commitMatches[0].Index, $commitMatches[0].Length)
$innerMigration = $innerMigration.Remove($beginMatches[0].Index, $beginMatches[0].Length)
$historyPreflight = @'
do $avenix_history_preflight$
declare
  expected_versions constant text[] := array[
    '20260820000001',
    '20260820000002',
    '20260826000003',
    '20260826000004'
  ];
begin
  if current_user <> 'postgres' then
    raise exception 'Migration 005 executor must run as postgres';
  end if;

  if (select array_agg(migration.version order by migration.version)
      from supabase_migrations.schema_migrations as migration)
      is distinct from expected_versions then
    raise exception 'Migration 005 executor requires exact hosted history 001 through 004';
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

public static class AvenixMigration005CredentialReader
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
    if (-not [AvenixMigration005CredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'The existing Supabase CLI credential is unavailable. No request was sent.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure(
        $credentialPointer,
        [type][AvenixMigration005CredentialReader+Credential]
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

    Write-Output 'ATOMIC_MIGRATION_005_OK'
}
catch {
    $statusCode = $null
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
        $statusCode = [int]$_.Exception.Response.StatusCode
    }
    if ($null -ne $statusCode) {
        Write-Error "Atomic migration 005 failed with Management API HTTP status $statusCode. Release stopped."
    }
    else {
        $safeMessage = $_.Exception.Message -replace 'sbp_[A-Za-z0-9_-]+', '[REDACTED]'
        Write-Error "Atomic migration 005 failed: $safeMessage Release stopped."
    }
    exit 1
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) {
        [AvenixMigration005CredentialReader]::CredFree($credentialPointer)
    }
}
