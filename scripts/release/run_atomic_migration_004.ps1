param(
    [switch] $ValidateOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRef = 'sqdwouelegomxcodahak'
$migrationVersion = '20260826000004'
$migrationName = 'founder_control_plane'
$expectedMigrationHash = 'E5022E774209B687DFD131E70473D14C4394CC414BD9F0224F2EF68B83E327B3'
$migrationPath = Join-Path $PSScriptRoot '..\..\supabase\migrations\20260826000004_founder_control_plane.sql'

$actualMigrationHash = (Get-FileHash -LiteralPath $migrationPath -Algorithm SHA256).Hash
if ($actualMigrationHash -cne $expectedMigrationHash) {
    throw 'Migration 004 hash mismatch. No request was sent.'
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

# Remove only the two validated wrapper statements. All other migration text is unchanged.
$innerMigration = $migrationText.Remove($commitMatches[0].Index, $commitMatches[0].Length)
$innerMigration = $innerMigration.Remove($beginMatches[0].Index, $beginMatches[0].Length)
$ledgerStatement = "insert into supabase_migrations.schema_migrations(version, name, statements) values ('$migrationVersion', '$migrationName', array[`$avenix_history`$" + $migrationText + "`$avenix_history`$]);"
$atomicSql = "begin;`r`n" + $innerMigration + "`r`n" + $ledgerStatement + "`r`ncommit;"

if ($ValidateOnly) {
    [ordered]@{
        status = 'VALIDATED_ONLY'
        migration_sha256 = $actualMigrationHash
        migration_version = $migrationVersion
        migration_name = $migrationName
        atomic_query_characters = $atomicSql.Length
        wrapper_begin_count = $beginMatches.Count
        wrapper_commit_count = $commitMatches.Count
    } | ConvertTo-Json -Compress
    exit 0
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class AvenixCredentialReader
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
    if (-not [AvenixCredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'The existing Supabase CLI credential is unavailable. No request was sent.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure(
        $credentialPointer,
        [type][AvenixCredentialReader+Credential]
    )
    $credentialBytes = New-Object byte[] $credential.CredentialBlobSize
    [Runtime.InteropServices.Marshal]::Copy($credential.CredentialBlob, $credentialBytes, 0, $credential.CredentialBlobSize)
    $utf8Candidate = [Text.Encoding]::UTF8.GetString($credentialBytes).Trim([char]0).Trim()
    $unicodeCandidate = [Text.Encoding]::Unicode.GetString($credentialBytes).Trim([char]0).Trim()
    foreach ($candidate in @($utf8Candidate, $unicodeCandidate)) {
        if ($candidate -cmatch '^sbp_[A-Za-z0-9_-]+$') {
            $accessToken = $candidate
            break
        }
    }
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
        -TimeoutSec 90

    Write-Output 'ATOMIC_MIGRATION_004_OK'
}
catch {
    $statusCode = $null
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
        $statusCode = [int]$_.Exception.Response.StatusCode
    }
    if ($null -ne $statusCode) {
        Write-Error "Atomic migration 004 failed with Management API HTTP status $statusCode. Release stopped."
    }
    else {
        $safeMessage = $_.Exception.Message -replace 'sbp_[A-Za-z0-9_-]+', '[REDACTED]'
        Write-Error "Atomic migration 004 failed: $safeMessage Release stopped."
    }
    exit 1
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) {
        [AvenixCredentialReader]::CredFree($credentialPointer)
    }
}
