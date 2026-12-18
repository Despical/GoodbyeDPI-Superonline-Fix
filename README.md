# GoodbyeDPI Superonline Fix

A Windows installer and rollback utility for [GoodbyeDPI](https://github.com/ValdikSS/GoodbyeDPI) on Turkcell Superonline. The tested profile uses GoodbyeDPI mode `-5` and Quad9 DNS on port `9953`.

The [GoodbyeDPI folder](GoodbyeDPI/) contains a byte-for-byte copy of the Windows installation used for testing, including the x86 and x64 executables, WinDivert files, original Turkey batch profiles, and [license notices](GoodbyeDPI/licenses/). Use the installer below for the Quad9 profile. [GoodbyeDPI source and release](https://github.com/ValdikSS/GoodbyeDPI/tree/0.2.3rc3) · [WinDivert source](https://github.com/basil00/WinDivert)

## Install

Download or clone this repository. Open PowerShell as Administrator from the Windows account that runs Chrome, then run the commands below from the repository folder.

```powershell
.\SuperonlineFix.ps1
.\SuperonlineFix.ps1 -Action Status
```

The installer updates an existing `GoodbyeDPI` service in place, keeps its executable and startup type, and saves its original command and running state. If there is no service, the installer downloads the official [GoodbyeDPI 0.2.3rc3-2 runtime archive](https://github.com/ValdikSS/GoodbyeDPI/releases/tag/0.2.3rc3), verifies its pinned SHA-256, and installs the executable, WinDivert DLL, driver, and included licenses under Program Files. Fresh installs use an automatic service. If the service or connectivity check fails, the installer attempts to restore the prior service state.

## Why Quad9?

The previous Yandex profile coincided with intermittent Windows DNS timeouts. Browsers and apps stopped loading across the PC while Ethernet remained connected. The resolver answered later tests, so the cause of those timeouts is still unconfirmed.

Cloudflare on standard port `53` worked for ordinary sites in the initial test, while the restricted sites needed on the tested line remained inaccessible. Quad9 supports plain UDP DNS on `9953`, which GoodbyeDPI can use for UDP DNS redirection. [Quad9 alternate ports](https://docs.quad9.net/services/#alternate-ports)

| Setting | Previous profile | Tested profile |
| --- | --- | --- |
| GoodbyeDPI mode | `-5` | `-5` |
| IPv4 DNS | `77.88.8.8` | `9.9.9.9` |
| IPv6 DNS | `2a02:6b8::feed:0ff` | `2620:fe::fe` |
| DNS port | `1253` | `9953` |

Discord, Roblox, and Google returned HTTP 200 after the switch. The profile was tested on one line. Long-term reliability remains unverified.

## If Chrome reports a certificate name mismatch

On the test PC, an existing Chrome session resolved a restricted domain to block-page IP addresses and received a `*.btk.gov.tr` certificate. Windows DNS and a clean Chrome profile reached the site's server and received its own certificate. Both HTTP/2 and HTTP/3 worked in the clean profile.

Run the optional Chrome script from an elevated PowerShell window under the same Windows account. It sets two per-user [Chrome DNS policies](https://chromeenterprise.google/policies/dns-over-https-mode/) and saves their previous values.

| Chrome policy | Value |
| --- | --- |
| `DnsOverHttpsMode` | `secure` |
| `DnsOverHttpsTemplates` | `https://dns.quad9.net/dns-query{?dns}` |

The earlier `automatic` mode allowed fallback to system DNS, and the certificate warning recurred. In `secure` mode, Chrome uses Quad9 over HTTPS without falling back to unencrypted DNS. The affected page opened after the switch. If Quad9 over HTTPS becomes unavailable, Chrome can report DNS errors until it returns. Other apps continue using their existing DNS configuration, and GoodbyeDPI still uses Quad9 on port `9953`.

```powershell
.\Set-ChromeQuad9.ps1
```

Use **Reload policies** at `chrome://policy`, confirm `DnsOverHttpsMode` is `secure`, then retry the page. If you installed the earlier `automatic` profile with this script, rerun the command above to upgrade it and keep the original rollback backup.

## Roll back

From elevated PowerShell, run the restore command for each script you applied.

```powershell
.\Set-ChromeQuad9.ps1 -Action Restore
.\SuperonlineFix.ps1 -Action Restore
```

The Chrome script restores the prior DNS policies. The service script restores the previous GoodbyeDPI command and running state or removes the service if it created it. The upstream files remain in Program Files after a fresh installation is rolled back. If the installer found the Quad9 service profile already active, it leaves that configuration in place and creates no service backup.
