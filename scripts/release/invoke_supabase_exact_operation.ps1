param(
    [Parameter(Mandatory = $true)]
    [string] $OperationPath,
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Fa-f0-9]{64}$')]
    [string] $ExpectedSha256,
    [switch] $ValidateOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRef = 'sqdwouelegomxcodahak'
$workspaceRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$operationsRoot = [System.IO.Path]::GetFullPath((Join-Path $workspaceRoot 'supabase\operations'))
$resolvedOperationPath = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $OperationPath).Path)
if (-not $resolvedOperationPath.StartsWith($operationsRoot + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The operation must be inside supabase/operations.'
}
if ((Get-FileHash -LiteralPath $resolvedOperationPath -Algorithm SHA256).Hash -cne $ExpectedSha256.ToUpperInvariant()) {
    throw 'Operation hash mismatch. No request was sent.'
}
$operationText = [System.IO.File]::ReadAllText($resolvedOperationPath)
if ([regex]::IsMatch($operationText, '(?m)^[\t ]*\\')) {
    throw 'Operation contains a client meta-command. No request was sent.'
}
if ($ValidateOnly) {
    [ordered]@{
        status = 'VALIDATED_ONLY'
        project_ref = $projectRef
        operation_sha256 = $ExpectedSha256.ToUpperInvariant()
        operation_characters = $operationText.Length
    } | ConvertTo-Json -Compress
    exit 0
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AvenixOperationCredentialReader
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct Credential
    {
        public UInt32 Flags; public UInt32 Type; public IntPtr TargetName; public IntPtr Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public UInt32 CredentialBlobSize; public IntPtr CredentialBlob; public UInt32 Persist;
        public UInt32 AttributeCount; public IntPtr Attributes; public IntPtr TargetAlias; public IntPtr UserName;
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
    if (-not [AvenixOperationCredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'Supabase CLI credential unavailable. No request was sent.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure($credentialPointer, [type][AvenixOperationCredentialReader+Credential])
    $credentialBytes = New-Object byte[] $credential.CredentialBlobSize
    [Runtime.InteropServices.Marshal]::Copy($credential.CredentialBlob, $credentialBytes, 0, $credential.CredentialBlobSize)
    foreach ($candidate in @(
        [Text.Encoding]::UTF8.GetString($credentialBytes).Trim([char]0).Trim(),
        [Text.Encoding]::Unicode.GetString($credentialBytes).Trim([char]0).Trim()
    )) {
        if ($candidate -cmatch '^sbp_[A-Za-z0-9_-]+$') { $accessToken = $candidate; break }
    }
    [Array]::Clear($credentialBytes, 0, $credentialBytes.Length)
    if ([string]::IsNullOrWhiteSpace($accessToken)) { throw 'Unexpected credential format. No request was sent.' }

    $requestBody = @{ query = $operationText } | ConvertTo-Json -Compress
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
        Write-Error "Exact Supabase operation failed with Management API HTTP status $statusCode. Release stopped."
    }
    else {
        $safeMessage = $_.Exception.Message -replace 'sbp_[A-Za-z0-9_-]+', '[REDACTED]'
        Write-Error "Exact Supabase operation failed: $safeMessage Release stopped."
    }
    exit 1
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) { [AvenixOperationCredentialReader]::CredFree($credentialPointer) }
}
