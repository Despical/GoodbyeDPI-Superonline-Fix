# GoodbyeDPI Superonline Fix

A Windows service configuration for an existing [GoodbyeDPI](https://github.com/ValdikSS/GoodbyeDPI) installation on Turkcell Superonline. It keeps the tested `-5` mode and sends redirected UDP DNS queries to Quad9 on port `9953`.

## Why switch to Quad9?

On the tested connection, the Yandex DNS profile intermittently coincided with DNS timeouts in Windows. Websites and apps stopped loading across the PC even though Ethernet stayed connected. Disabling GoodbyeDPI restored access. Yandex answered later tests, so we could not confirm where the intermittent DNS failure occurred.

The first replacement, Cloudflare on standard DNS port `53`, resolved ordinary sites, but the sites we needed remained inaccessible. We switched to Quad9 because it offers a documented alternate port for plain UDP DNS. GoodbyeDPI's DNS redirection uses plain UDP, and Quad9 listens for those requests on `9953`. [Quad9 service documentation](https://docs.quad9.net/services/#alternate-ports)

| Setting | Previous profile | Tested profile |
| --- | --- | --- |
| GoodbyeDPI mode | `-5` | `-5` |
| IPv4 DNS | `77.88.8.8` | `9.9.9.9` |
| IPv6 DNS | `2a02:6b8::feed:0ff` | `2620:fe::fe` |
| DNS port | `1253` | `9953` |

After the switch, both Quad9 addresses answered DNS queries and Discord, Roblox, and Google returned HTTP 200 over HTTPS. The connection was stable during initial use on one Superonline line. Long-term reliability is still unverified.

## Apply the profile

Use an existing Windows service named `GoodbyeDPI` that runs the `-5` mode with the Yandex DNS flags shown below. Run these blocks in an elevated PowerShell window. Restarting the service can briefly interrupt access.

First, load the service settings and helper. Run this block again if you open a new PowerShell window to roll back.

```powershell
$service = 'GoodbyeDPI'
$serviceKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\GoodbyeDPI'
$backup = Join-Path $env:LOCALAPPDATA 'GoodbyeDPI-Superonline-ImagePath.txt'

function Set-GoodbyeDpiCommand([string]$command) {
    $escapedCommand = $command.Replace('"', '\"')
    $arguments = 'config GoodbyeDPI binPath= "' + $escapedCommand + '"'
    $change = Start-Process -FilePath "$env:SystemRoot\System32\sc.exe" `
        -ArgumentList $arguments -NoNewWindow -Wait -PassThru

    if ($change.ExitCode -ne 0) {
        throw "Could not update the GoodbyeDPI service (sc.exe exit code $($change.ExitCode))."
    }
    if ((Get-ItemPropertyValue -LiteralPath $serviceKey -Name ImagePath) -cne $command) {
        throw 'The saved service command differs from the requested command.'
    }
}

function Restart-GoodbyeDpi {
    Stop-Service -Name $service -ErrorAction Stop
    Start-Service -Name $service -ErrorAction Stop
    Clear-DnsClientCache -ErrorAction Stop
    Get-Service -Name $service
}
```

Save the original service command, replace the four DNS flags, and restart the service.

```powershell
$oldDns = '--dns-addr 77.88.8.8 --dns-port 1253 --dnsv6-addr 2a02:6b8::feed:0ff --dnsv6-port 1253'
$newDns = '--dns-addr 9.9.9.9 --dns-port 9953 --dnsv6-addr 2620:fe::fe --dnsv6-port 9953'
$current = Get-ItemPropertyValue -LiteralPath $serviceKey -Name ImagePath -ErrorAction Stop

if ($current -notmatch '\s-5(?:\s|$)' -or -not $current.EndsWith($oldDns)) {
    throw 'The active service command does not match the tested Yandex profile.'
}
if (Test-Path -LiteralPath $backup) {
    if ((Get-Content -LiteralPath $backup -Raw -ErrorAction Stop) -cne $current) {
        throw 'The existing backup differs from the current service command. Keep it and review both commands before proceeding.'
    }
} else {
    Set-Content -LiteralPath $backup -Value $current -Encoding UTF8 -NoNewline -ErrorAction Stop
}

Set-GoodbyeDpiCommand ($current.Replace($oldDns, $newDns))
Restart-GoodbyeDpi
```

Open [Quad9's resolver check](https://on.quad9.net/) and try the sites you need. A browser configured to use its own Secure DNS provider can bypass the Windows DNS path GoodbyeDPI redirects.

## Roll back

Use the same elevated PowerShell window, or run the first PowerShell block above in a new one. Restore the saved service command and restart GoodbyeDPI. For the tested setup, this brings back Yandex on port `1253`.

```powershell
$original = Get-Content -LiteralPath $backup -Raw -ErrorAction Stop
Set-GoodbyeDpiCommand $original
Restart-GoodbyeDpi
```
