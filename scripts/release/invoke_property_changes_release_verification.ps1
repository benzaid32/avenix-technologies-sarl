param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('052', '053')]
    [string] $VerificationId,
    [switch] $ValidateOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRef = 'sqdwouelegomxcodahak'
$workspaceRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$verificationRoot = [System.IO.Path]::GetFullPath((Join-Path $workspaceRoot 'supabase\verification'))
$allowlist = @{
    '052' = @{
        RelativePath = 'supabase\verification\052_property_changes_remote_preflight.verify.sql'
        Sha256 = '3DADECF46E35606ACE3EACAF7C0B74B934E7E7A8E8215B662A70FC4BC2BB0305'
    }
    '053' = @{
        RelativePath = 'supabase\verification\053_property_changes_remote_postflight.verify.sql'
        Sha256 = '831144BC82B4B430A77E14EE05D1DE6D11F3212286095795098021519C77DCE5'
    }
}

$selected = $allowlist[$VerificationId]
$verificationPath = [System.IO.Path]::GetFullPath((Join-Path $workspaceRoot $selected.RelativePath))
if (-not $verificationPath.StartsWith($verificationRoot + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Verification path escaped the allowlisted directory. No request was sent.'
}
if ((Get-FileHash -LiteralPath $verificationPath -Algorithm SHA256).Hash -cne $selected.Sha256) {
    throw "Verification $VerificationId hash mismatch. No request was sent."
}

$verificationText = [System.IO.File]::ReadAllText($verificationPath)
if ([regex]::IsMatch($verificationText, '(?m)^[\t ]*\\')) {
    throw "Verification $VerificationId contains a client meta-command. No request was sent."
}
$readOnlyBeginCount = [regex]::Matches($verificationText, '(?im)^[\t ]*begin[\t ]+read[\t ]+only;[\t ]*\r?$').Count
$rollbackCount = [regex]::Matches($verificationText, '(?im)^[\t ]*rollback;[\t ]*\r?$').Count
$plainBeginCount = [regex]::Matches($verificationText, '(?im)^[\t ]*begin;[\t ]*\r?$').Count
$commitCount = [regex]::Matches($verificationText, '(?im)^[\t ]*commit;[\t ]*\r?$').Count
if ($readOnlyBeginCount -ne 1 -or $rollbackCount -ne 1 -or $plainBeginCount -ne 0 -or $commitCount -ne 0) {
    throw "Verification $VerificationId is not an exact read-only transaction. No request was sent."
}

if ($ValidateOnly) {
    [ordered]@{
        status = 'VALIDATED_ONLY'
        project_ref = $projectRef
        verification_id = $VerificationId
        verification_sha256 = $selected.Sha256
        verification_characters = $verificationText.Length
        read_only_begin_count = $readOnlyBeginCount
        rollback_count = $rollbackCount
    } | ConvertTo-Json -Compress
    exit 0
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class AvenixPropertyChangesVerificationCredentialReader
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
    if (-not [AvenixPropertyChangesVerificationCredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'The existing Supabase CLI credential is unavailable. No request was sent.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure(
        $credentialPointer,
        [type][AvenixPropertyChangesVerificationCredentialReader+Credential]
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

    $requestBody = @{ query = $verificationText } | ConvertTo-Json -Compress
    $result = Invoke-RestMethod `
        -Uri "https://api.supabase.com/v1/projects/$projectRef/database/query" `
        -Method Post `
        -Headers @{ Authorization = "Bearer $accessToken" } `
        -ContentType 'application/json' `
        -Body $requestBody `
        -TimeoutSec 60

    $result | ConvertTo-Json -Depth 8 -Compress
}
catch {
    $statusCode = $null
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
        $statusCode = [int]$_.Exception.Response.StatusCode
    }
    if ($null -ne $statusCode) {
        Write-Error "Property-changes verification $VerificationId failed with Management API HTTP status $statusCode. Release stopped."
    }
    else {
        $safeMessage = $_.Exception.Message -replace 'sbp_[A-Za-z0-9_-]+', '[REDACTED]'
        Write-Error "Property-changes verification $VerificationId failed: $safeMessage Release stopped."
    }
    exit 1
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) {
        [AvenixPropertyChangesVerificationCredentialReader]::CredFree($credentialPointer)
    }
}
