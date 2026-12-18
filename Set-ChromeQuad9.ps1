#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [ValidateSet('Apply', 'Restore')]
    [string]$Action = 'Apply'
)

$ErrorActionPreference = 'Stop'
$key = 'HKCU:\SOFTWARE\Policies\Google\Chrome'
$machineKey = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$stateKey = 'HKCU:\SOFTWARE\GoodbyeDPI-Superonline-Fix'
$settings = [ordered]@{
    DnsOverHttpsMode = 'secure'
    DnsOverHttpsTemplates = 'https://dns.quad9.net/dns-query{?dns}'
}
$state = Get-ItemProperty -LiteralPath $stateKey -ErrorAction SilentlyContinue
$current = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
$legacyProfile = $current.DnsOverHttpsMode -ceq 'automatic' -and
    $current.DnsOverHttpsTemplates -ceq $settings.DnsOverHttpsTemplates
if ($Action -eq 'Restore') {
    if (-not $state.ChromeDnsBackup) {
        throw 'No Chrome DNS backup was created by this script.'
    }
    $previous = $state.ChromeDnsBackup | ConvertFrom-Json
    foreach ($name in $settings.Keys) {
        if (-not $legacyProfile -and $current.$name -cne $settings[$name]) {
            throw "Chrome policy $name changed externally. Review the current policy before restoring it."
        }
    }
    foreach ($name in $settings.Keys) {
        if ($null -eq $previous.$name) {
            Remove-ItemProperty -LiteralPath $key -Name $name
        } else {
            Set-ItemProperty -LiteralPath $key -Name $name -Value $previous.$name
        }
    }
    Remove-ItemProperty -LiteralPath $stateKey -Name ChromeDnsBackup
    Write-Host 'Previous Chrome DNS policy restored.'
    return
}

$machine = Get-ItemProperty -LiteralPath $machineKey -ErrorAction SilentlyContinue
$previous = [ordered]@{}
$needsChange = $false
foreach ($name in $settings.Keys) {
    if ($null -ne $machine.$name) {
        throw "A machine-wide Chrome policy already controls $name."
    }
    $previous[$name] = $current.$name
    if ($current.$name -cne $settings[$name]) { $needsChange = $true }
}
if (-not $needsChange) {
    Write-Host 'Chrome already uses the Quad9 DNS policy.'
    return
}
if ($state.ChromeDnsBackup) {
    if (-not $legacyProfile) {
        throw 'A previous Chrome DNS backup exists. Review it before changing these policies again.'
    }
    Set-ItemProperty -LiteralPath $key -Name DnsOverHttpsMode -Value $settings.DnsOverHttpsMode -Type String
    Write-Host 'Chrome was upgraded to Quad9 secure DNS. The original rollback backup was kept.'
    return
}

foreach ($path in $key, $stateKey) {
    if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $path -Force | Out-Null }
}
Set-ItemProperty -LiteralPath $stateKey -Name ChromeDnsBackup -Value ($previous | ConvertTo-Json -Compress)
foreach ($name in $settings.Keys) {
    Set-ItemProperty -LiteralPath $key -Name $name -Value $settings[$name] -Type String
}
Write-Host 'Chrome now uses Quad9 over HTTPS in secure mode.'
