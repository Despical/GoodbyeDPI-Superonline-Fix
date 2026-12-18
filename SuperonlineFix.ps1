#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [ValidateSet('Apply', 'Restore', 'Status')]
    [string]$Action = 'Apply'
)

$ErrorActionPreference = 'Stop'
$serviceName = 'GoodbyeDPI'
$serviceKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\GoodbyeDPI'
$stateKey = 'HKLM:\SOFTWARE\GoodbyeDPI-Superonline-Fix'
$dnsArguments = '--dns-addr 9.9.9.9 --dns-port 9953 --dnsv6-addr 2620:fe::fe --dnsv6-port 9953'

function Invoke-ServiceControl([string]$Arguments) {
    $process = Start-Process -FilePath "$env:SystemRoot\System32\sc.exe" `
        -ArgumentList $Arguments -NoNewWindow -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        throw "Service control failed (sc.exe exit code $($process.ExitCode))."
    }
}

function Set-ServiceCommand([string]$Command) {
    $escaped = $Command.Replace('"', '\"')
    Invoke-ServiceControl ('config GoodbyeDPI binPath= "' + $escaped + '"')
    if ((Get-ItemPropertyValue -LiteralPath $serviceKey -Name ImagePath) -cne $Command) {
        throw 'Windows did not save the requested service command.'
    }
}

function Install-UpstreamRuntime {
    $cpu = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    $platform = switch ($cpu) {
        'X64' { 'x86_64' }
        'X86' { 'x86' }
        default { throw "The upstream package does not include a driver for $cpu." }
    }

    $package = 'goodbyedpi-0.2.3rc3-2'
    $programFiles = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
    $root = Join-Path $programFiles 'GoodbyeDPI-Superonline-Fix'
    $folder = Join-Path $root $package
    $executable = Join-Path $folder "$platform\goodbyedpi.exe"
    New-Item -Path $root -ItemType Directory -Force | Out-Null
    $stage = Join-Path $root ([guid]::NewGuid().ToString())
    New-Item -Path $stage -ItemType Directory | Out-Null
    try {
        $archive = Join-Path $stage "$package.zip"
        $uri = "https://github.com/ValdikSS/GoodbyeDPI/releases/download/0.2.3rc3/$package.zip"
        Invoke-WebRequest -Uri $uri -UseBasicParsing -OutFile $archive
        $expected = '37F96B32D050DADCC930A639EBA68E1CCD57ED5C04A5F77DFCA908F01905A4C5'
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $expected) {
            throw 'The upstream archive did not match the pinned SHA-256.'
        }
        Expand-Archive -LiteralPath $archive -DestinationPath $stage
        $verifiedFolder = Join-Path $stage $package
        if (Test-Path -LiteralPath $folder) {
            foreach ($file in Get-ChildItem -LiteralPath (Join-Path $verifiedFolder $platform) -File) {
                $installedFile = Join-Path $folder "$platform\$($file.Name)"
                if ((Get-FileHash -LiteralPath $installedFile).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
                    throw "Existing runtime file does not match upstream: $installedFile"
                }
            }
        } else {
            Move-Item -LiteralPath $verifiedFolder -Destination $folder
        }
    } finally {
        $stagingDirectory = Get-Item -LiteralPath $stage -Force
        if ($stagingDirectory.Parent.FullName -ieq $root -and
            -not ($stagingDirectory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $stagingDirectory.FullName -Recurse -Force
        }
    }
    if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) {
        throw 'The GoodbyeDPI executable was missing from the upstream package.'
    }
    $executable
}

function Restore-ServiceState($Saved) {
    if (Test-Path -LiteralPath $serviceKey) {
        Stop-Service -Name $serviceName
    }
    if ($Saved.OriginalCommand) {
        Set-ServiceCommand $Saved.OriginalCommand
        if ($Saved.WasRunning) {
            Start-Service -Name $serviceName
        }
    } elseif (Test-Path -LiteralPath $serviceKey) {
        Invoke-ServiceControl 'delete GoodbyeDPI'
    }
    Clear-DnsClientCache
}

$current = if (Test-Path -LiteralPath $serviceKey) {
    Get-ItemPropertyValue -LiteralPath $serviceKey -Name ImagePath
}
$backup = if (Test-Path -LiteralPath $stateKey) {
    (Get-ItemProperty -LiteralPath $stateKey).Backup
}
$saved = if ($backup) {
    $backup | ConvertFrom-Json
}

if ($Action -eq 'Status') {
    Get-Service -Name $serviceName -ErrorAction SilentlyContinue
    if ($current) { $current }
    "Rollback available: $([bool]$saved)"
    return
}

if ($Action -eq 'Restore') {
    if (-not $saved) { throw 'No service backup was created by this script.' }
    if ($current -cne $saved.ManagedCommand -and $current -cne $saved.OriginalCommand) {
        throw 'The service command changed externally. Review it before restoring the saved settings.'
    }
    Restore-ServiceState $saved
    Remove-ItemProperty -LiteralPath $stateKey -Name Backup
    Write-Host 'Previous GoodbyeDPI service state restored.'
    return
}

if ($saved -and $current -cne $saved.ManagedCommand) {
    throw 'The service configuration changed since the backup. Restore or review it before applying again.'
}

if ($current) {
    if ($current -notmatch '(?i)^\s*(?:"([^"]+\.exe)"|([^\"]+?\.exe))(?=\s|$)') {
        throw 'Could not identify the executable used by the GoodbyeDPI service.'
    }
    $executable = if ($Matches[1]) { $Matches[1] } else { $Matches[2] }
    if ((Split-Path -Leaf $executable) -ine 'goodbyedpi.exe' -or -not (Test-Path -LiteralPath $executable -PathType Leaf)) {
        throw 'The GoodbyeDPI service does not point to an existing goodbyedpi.exe.'
    }
} else {
    $executable = Install-UpstreamRuntime
}

$target = '"' + $executable + '" -5 ' + $dnsArguments
if ($current -ceq $target) {
    Start-Service -Name $serviceName
    Write-Host 'The Quad9 profile is already active.'
    return
}

$saved = [pscustomobject]@{
    OriginalCommand = $current
    WasRunning = [bool]($current -and (Get-Service -Name $serviceName).Status -eq 'Running')
    ManagedCommand = $target
}
if (-not (Test-Path -LiteralPath $stateKey)) {
    New-Item -Path $stateKey | Out-Null
}
Set-ItemProperty -LiteralPath $stateKey -Name Backup -Value ($saved | ConvertTo-Json -Compress)
try {
    if ($current) {
        Stop-Service -Name $serviceName
        Set-ServiceCommand $target
    } else {
        New-Service -Name $serviceName -BinaryPathName $target -StartupType Automatic | Out-Null
    }
    Start-Service -Name $serviceName
    Clear-DnsClientCache
    Resolve-DnsName 'www.google.com' -Type A -DnsOnly -QuickTimeout | Out-Null
    curl.exe --silent --show-error --fail --output NUL --max-time 10 'https://www.google.com/'
    if ($LASTEXITCODE -ne 0) { throw 'The HTTPS connectivity check failed.' }
} catch {
    $reason = $_.Exception.Message
    try {
        Restore-ServiceState $saved
        Remove-ItemProperty -LiteralPath $stateKey -Name Backup
    } catch {
        throw "Apply failed: $reason. Automatic rollback also failed: $($_.Exception.Message)"
    }
    throw "Apply failed and the previous service state was restored: $reason"
}
Write-Host 'The GoodbyeDPI Quad9 profile is active.'
