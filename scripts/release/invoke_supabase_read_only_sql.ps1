param(
    [Parameter(Mandatory = $true)]
    [string] $QueryPath,
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Fa-f0-9]{64}$')]
    [string] $ExpectedSha256
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRef = 'sqdwouelegomxcodahak'
$workspaceRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$verificationRoot = [System.IO.Path]::GetFullPath((Join-Path $workspaceRoot 'supabase\verification'))
$resolvedQueryPath = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $QueryPath).Path)
if (-not $resolvedQueryPath.StartsWith($verificationRoot + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The read-only query must be inside supabase/verification.'
}
if ((Get-FileHash -LiteralPath $resolvedQueryPath -Algorithm SHA256).Hash -cne $ExpectedSha256.ToUpperInvariant()) {
    throw 'Read-only query hash mismatch. No request was sent.'
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AvenixReadOnlyCredentialReader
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
    if (-not [AvenixReadOnlyCredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'Supabase CLI credential unavailable. No request was sent.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure($credentialPointer, [type][AvenixReadOnlyCredentialReader+Credential])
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

    $requestBody = @{ query = [System.IO.File]::ReadAllText($resolvedQueryPath) } | ConvertTo-Json -Compress
    $result = Invoke-RestMethod `
        -Uri "https://api.supabase.com/v1/projects/$projectRef/database/query/read-only" `
        -Method Post `
        -Headers @{ Authorization = "Bearer $accessToken" } `
        -ContentType 'application/json' `
        -Body $requestBody `
        -TimeoutSec 45
    $result | ConvertTo-Json -Depth 8 -Compress
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) { [AvenixReadOnlyCredentialReader]::CredFree($credentialPointer) }
}
