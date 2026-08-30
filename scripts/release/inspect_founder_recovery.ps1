Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRef = 'sqdwouelegomxcodahak'
$founderEmailSha256 = '10989fdced6525d20b477468458a77902cfcc48970c44c37993e94c22de442b7'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AvenixRecoveryCredentialReader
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

function Get-Sha256Text([string] $value) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($value.Trim().ToLowerInvariant())
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha256.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha256.Dispose()
        [Array]::Clear($bytes, 0, $bytes.Length)
    }
}

function Get-OptionalProperty($object, [string] $name) {
    $property = $object.PSObject.Properties[$name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Protect-LogMessage([string] $message) {
    if ([string]::IsNullOrWhiteSpace($message)) { return '' }
    $safe = $message -replace 'sbp_[A-Za-z0-9_-]+', '[REDACTED_TOKEN]'
    $safe = $safe -replace '(?i)[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', '[REDACTED_EMAIL]'
    $safe = $safe -replace '(?i)(token|code|secret|password)=([^&\s]+)', '$1=[REDACTED]'
    if ($safe.Length -gt 700) { return $safe.Substring(0, 700) + '…' }
    return $safe
}

$credentialPointer = [IntPtr]::Zero
$accessToken = $null
try {
    if (-not [AvenixRecoveryCredentialReader]::CredRead('Supabase CLI:supabase', 1, 0, [ref]$credentialPointer)) {
        throw 'Supabase CLI credential unavailable.'
    }
    $credential = [Runtime.InteropServices.Marshal]::PtrToStructure($credentialPointer, [type][AvenixRecoveryCredentialReader+Credential])
    $credentialBytes = New-Object byte[] $credential.CredentialBlobSize
    [Runtime.InteropServices.Marshal]::Copy($credential.CredentialBlob, $credentialBytes, 0, $credential.CredentialBlobSize)
    foreach ($candidate in @(
        [Text.Encoding]::UTF8.GetString($credentialBytes).Trim([char]0).Trim(),
        [Text.Encoding]::Unicode.GetString($credentialBytes).Trim([char]0).Trim()
    )) {
        if ($candidate -cmatch '^sbp_[A-Za-z0-9_-]+$') { $accessToken = $candidate; break }
    }
    [Array]::Clear($credentialBytes, 0, $credentialBytes.Length)
    if ([string]::IsNullOrWhiteSpace($accessToken)) { throw 'Unexpected credential format.' }
    $headers = @{ Authorization = "Bearer $accessToken" }

    $authConfig = Invoke-RestMethod `
        -Uri "https://api.supabase.com/v1/projects/$projectRef/config/auth" `
        -Headers $headers `
        -Method Get `
        -TimeoutSec 30
    $smtpHost = Get-OptionalProperty $authConfig 'smtp_host'
    $siteUrl = Get-OptionalProperty $authConfig 'site_url'
    $redirectAllowList = Get-OptionalProperty $authConfig 'uri_allow_list'
    $mailerRecoverySubject = Get-OptionalProperty $authConfig 'mailer_subjects_recovery'
    $mailerRecoveryTemplate = Get-OptionalProperty $authConfig 'mailer_templates_recovery_content'

    $projectsResponse = Invoke-RestMethod `
        -Uri 'https://api.supabase.com/v1/projects' `
        -Headers $headers `
        -Method Get `
        -TimeoutSec 30
    $projectsProperty = $projectsResponse.PSObject.Properties['projects']
    $projects = if ($null -ne $projectsProperty) { @($projectsProperty.Value) } else { @($projectsResponse) }
    $project = @($projects | ForEach-Object { $_ } | Where-Object {
        $_.ref -eq $projectRef -or $_.id -eq $projectRef
    })
    if ($project.Count -ne 1) { throw 'The linked Supabase project could not be resolved uniquely.' }
    $organizationId = [string]$project[0].organization_slug
    if ([string]::IsNullOrWhiteSpace($organizationId) -or $organizationId.Contains(' ')) {
        throw 'The linked Supabase organization slug is invalid.'
    }
    $organization = Invoke-RestMethod `
        -Uri "https://api.supabase.com/v1/organizations/$organizationId" `
        -Headers $headers `
        -Method Get `
        -TimeoutSec 30
    $members = @(Invoke-RestMethod `
        -Uri "https://api.supabase.com/v1/organizations/$organizationId/members" `
        -Headers $headers `
        -Method Get `
        -TimeoutSec 30)
    $founderIsTeamMember = @($members | Where-Object {
        $_.email -and (Get-Sha256Text ([string]$_.email)) -ceq $founderEmailSha256
    }).Count -eq 1

    $end = [DateTimeOffset]::UtcNow
    $start = $end.AddHours(-24)
    $logSql = @"
select
  timestamp,
  event_message,
  log_attributes['parsed.error_severity'] as severity,
  log_attributes['parsed.sql_state_code'] as sqlstate,
  log_attributes['parsed.detail'] as detail,
  log_attributes['parsed.hint'] as hint,
  log_attributes['parsed.context'] as context,
  log_attributes['parsed.internal_query_pos'] as internal_query_position,
  log_attributes['parsed.internal_query'] as internal_query,
  log_attributes['parsed.statement_position'] as statement_position,
  length(log_attributes['parsed.query']) as query_length,
  left(log_attributes['parsed.query'], 250) as query_prefix,
  right(log_attributes['parsed.query'], 250) as query_suffix
from logs
where source = 'postgres_logs'
  and lower(log_attributes['parsed.error_severity']) in ('error', 'fatal', 'panic')
order by timestamp desc
limit 100
"@
    $logUri = "https://api.supabase.com/v1/projects/$projectRef/analytics/endpoints/logs" +
        '?sql=' + [Uri]::EscapeDataString($logSql) +
        '&iso_timestamp_start=' + [Uri]::EscapeDataString($start.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')) +
        '&iso_timestamp_end=' + [Uri]::EscapeDataString($end.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ'))
    $logResponse = Invoke-RestMethod -Uri $logUri -Headers $headers -Method Get -TimeoutSec 45
    $logRows = @($logResponse.result)
    $keySql = @"
select arrayJoin(mapKeys(log_attributes)) as key
from logs
where source = 'postgres_logs'
  and event_message = 'syntax error at or near "."'
order by key
limit 100
"@
    $keyUri = "https://api.supabase.com/v1/projects/$projectRef/analytics/endpoints/logs" +
        '?sql=' + [Uri]::EscapeDataString($keySql) +
        '&iso_timestamp_start=' + [Uri]::EscapeDataString($start.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')) +
        '&iso_timestamp_end=' + [Uri]::EscapeDataString($end.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ'))
    $keyResponse = Invoke-RestMethod -Uri $keyUri -Headers $headers -Method Get -TimeoutSec 45
    $errorAttributeKeys = @($keyResponse.result | ForEach-Object { $_.key })
    $relevantErrors = @($logRows | Where-Object {
        $message = [string]$_.event_message
        $message -match '(?i)control_|founder|supabase_migrations|schema_migrations|migration|syntax error|transaction'
    } | Select-Object -First 12 | ForEach-Object {
        [ordered]@{
            timestamp = $_.timestamp
            severity = $_.severity
            sqlstate = $_.sqlstate
            message = Protect-LogMessage ([string]$_.event_message)
            detail = Protect-LogMessage ([string]$_.detail)
            hint = Protect-LogMessage ([string]$_.hint)
            context = Protect-LogMessage ([string]$_.context)
            internal_query_position = $_.internal_query_position
            internal_query = Protect-LogMessage ([string]$_.internal_query)
            statement_position = $_.statement_position
            query_length = $_.query_length
            query_prefix = Protect-LogMessage ([string]$_.query_prefix)
            query_suffix = Protect-LogMessage ([string]$_.query_suffix)
        }
    })

    [ordered]@{
        organization_plan = Get-OptionalProperty $organization 'plan'
        custom_smtp_configured = -not [string]::IsNullOrWhiteSpace([string]$smtpHost)
        founder_is_supabase_team_member = $founderIsTeamMember
        organization_member_count = $members.Count
        hosted_site_url = $siteUrl
        hosted_redirect_allow_list = $redirectAllowList
        recovery_subject_configured = -not [string]::IsNullOrWhiteSpace([string]$mailerRecoverySubject)
        recovery_template_configured = -not [string]::IsNullOrWhiteSpace([string]$mailerRecoveryTemplate)
        recovery_template_uses_confirmation_url = ([string]$mailerRecoveryTemplate).Contains('{{ .ConfirmationURL }}')
        recovery_template_uses_direct_token_hash = (
            ([string]$mailerRecoveryTemplate).Contains('{{ .TokenHash }}') -and
            ([string]$mailerRecoveryTemplate).Contains('{{ .RedirectTo }}')
        )
        migration_error_attribute_keys = $errorAttributeKeys
        relevant_postgres_errors = $relevantErrors
    } | ConvertTo-Json -Depth 8 -Compress
}
finally {
    $accessToken = $null
    if ($credentialPointer -ne [IntPtr]::Zero) { [AvenixRecoveryCredentialReader]::CredFree($credentialPointer) }
}
