Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRef = 'sqdwouelegomxcodahak'
$preflightPath = Join-Path $PSScriptRoot '..\..\supabase\verification\030_founder_control_remote_preflight.verify.sql'
$expectedPreflightHash = '86979441CE78B1821C84D6E7EB2D86562609B1B8BF6D0B419934AD1068D64145'
if ((Get-FileHash -LiteralPath $preflightPath -Algorithm SHA256).Hash -cne $expectedPreflightHash) {
    throw 'Preflight hash mismatch. No request was sent.'
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AvenixStatusCredentialReader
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
    if (-not [AvenixStatusCredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'Supabase CLI credential unavailable.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure($credentialPointer, [type][AvenixStatusCredentialReader+Credential])
    $credentialBytes = New-Object byte[] $credential.CredentialBlobSize
    [Runtime.InteropServices.Marshal]::Copy($credential.CredentialBlob, $credentialBytes, 0, $credential.CredentialBlobSize)
    foreach ($candidate in @(
        [Text.Encoding]::UTF8.GetString($credentialBytes).Trim([char]0).Trim(),
        [Text.Encoding]::Unicode.GetString($credentialBytes).Trim([char]0).Trim()
    )) {
        if ($candidate -cmatch '^sbp_[A-Za-z0-9_-]+$') { $accessToken = $candidate; break }
    }
    if ([string]::IsNullOrWhiteSpace($accessToken)) { throw 'Unexpected credential format.' }

    $requestBody = @{ query = [System.IO.File]::ReadAllText($preflightPath) } | ConvertTo-Json -Compress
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
    if ($credentialPointer -ne [IntPtr]::Zero) { [AvenixStatusCredentialReader]::CredFree($credentialPointer) }
}
