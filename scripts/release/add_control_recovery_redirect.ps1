Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRef = 'sqdwouelegomxcodahak'
$requiredRedirect = 'http://localhost:3100/auth/callback?flow=recovery'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AvenixAuthConfigCredentialReader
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
    if (-not [AvenixAuthConfigCredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'Supabase CLI credential unavailable. No request was sent.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure($credentialPointer, [type][AvenixAuthConfigCredentialReader+Credential])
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

    $headers = @{ Authorization = "Bearer $accessToken" }
    $configUri = "https://api.supabase.com/v1/projects/$projectRef/config/auth"
    $before = Invoke-RestMethod -Uri $configUri -Headers $headers -Method Get -TimeoutSec 30
    $beforeSiteUrl = [string]$before.site_url
    if ([string]::IsNullOrWhiteSpace($beforeSiteUrl)) {
        throw 'Hosted Auth site URL is unexpectedly empty. No change was made.'
    }
    $beforeRawAllowList = [string]$before.uri_allow_list
    $beforeEntries = @($beforeRawAllowList -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $newEntries = @($beforeEntries)
    if ($newEntries -cnotcontains $requiredRedirect) {
        $newEntries += $requiredRedirect
    }
    $newRawAllowList = $newEntries -join ','

    if ($newRawAllowList -cne $beforeRawAllowList) {
        $patchBody = @{ uri_allow_list = $newRawAllowList } | ConvertTo-Json -Compress
        $null = Invoke-RestMethod `
            -Uri $configUri `
            -Headers $headers `
            -Method Patch `
            -ContentType 'application/json' `
            -Body $patchBody `
            -TimeoutSec 30
    }

    $after = Invoke-RestMethod -Uri $configUri -Headers $headers -Method Get -TimeoutSec 30
    $afterRawAllowList = [string]$after.uri_allow_list
    $afterEntries = @($afterRawAllowList -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $siteUrlPreserved = [string]$after.site_url -ceq $beforeSiteUrl
    $requiredRedirectPresent = $afterEntries -ccontains $requiredRedirect
    $existingEntriesPreserved = @(
        $beforeEntries | Where-Object { $afterEntries -cnotcontains $_ }
    ).Count -eq 0
    if (-not ($siteUrlPreserved -and $requiredRedirectPresent -and $existingEntriesPreserved)) {
        throw 'Hosted Auth redirect read-back failed. Release stopped.'
    }

    [ordered]@{
        auth_site_url_preserved = $true
        required_recovery_redirect_present = $true
        redirect_entry_count = $afterEntries.Count
        hosted_auth_redirect_update = 'verified'
    } | ConvertTo-Json -Compress
}
catch {
    $statusCode = $null
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
        $statusCode = [int]$_.Exception.Response.StatusCode
    }
    if ($null -ne $statusCode) {
        Write-Error "Hosted Auth redirect update failed with Management API HTTP status $statusCode. Release stopped."
    }
    else {
        $safeMessage = $_.Exception.Message -replace 'sbp_[A-Za-z0-9_-]+', '[REDACTED]'
        Write-Error "Hosted Auth redirect update failed: $safeMessage Release stopped."
    }
    exit 1
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) { [AvenixAuthConfigCredentialReader]::CredFree($credentialPointer) }
}
