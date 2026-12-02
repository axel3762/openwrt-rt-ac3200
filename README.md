# OpenWrt on the ASUS RT-AC3200

A hardened, documented home-router build on **OpenWrt 25.12**: network-wide ad blocking, zero-open-port remote access, traffic shaping, a USB file share, monitoring and backups. It also includes a custom **status dashboard** with phone reminders and a safe software-update checker.

![OpenWrt](https://img.shields.io/badge/OpenWrt-25.12-00B5E2?logo=openwrt&logoColor=white)
![Target](https://img.shields.io/badge/target-bcm53xx%2Fgeneric-555)
![Shell](https://img.shields.io/badge/shell-POSIX%20sh-4EAA25?logo=gnubash&logoColor=white)
![License](https://img.shields.io/badge/license-MIT-blue)

<p align="center">
  <img src="screenshots/desktop-light.png" width="62%" alt="Status dashboard, desktop, light mode">
  &nbsp;
  <img src="screenshots/phone-dark.png" width="27%" alt="Status dashboard, phone, dark mode">
</p>

## Highlights

| | |
|---|---|
| **Ad & tracker blocking** | AdGuard Home with DNS-over-HTTPS upstream (Quad9 + Cloudflare). All LAN DNS is forced through it, and DoT/DoH bypass is blocked. |
| **Remote access, no open ports** | Tailscale subnet router + exit node. Ad blocking also works away from home. |
| **Bufferbloat grade A+** | SQM / cake with per-device fairness |
| **Blocklist firewall** | banIP with curated inbound feeds and DoH-bypass blocking |
| **File share & media** | Samba 4 with Apple extensions (full read/write from iPhone and Windows) + MiniDLNA |
| **Observability** | nlbwmon, vnStat, collectd (traffic, CPU, memory, latency), outage log, persistent syslog on USB |
| **Backups** | Nightly config backups to USB (14 kept); everything survives firmware upgrades |
| **Status dashboard** | Single-file, dependency-free web page: live gauges, devices, service status, update checks, phone reminders |

## Hardware

| | |
|---|---|
| Router | ASUS RT-AC3200: Broadcom BCM4709A0, 2 × 1 GHz ARMv7, 256 MB RAM, 128 MB NAND |
| Wi-Fi | 3 × BCM43602 (brcmfmac FullMAC): 2.4 GHz ch 6 HT20 + 5 GHz ch 36 VHT80, WPA2-AES |
| Storage | 32 GB USB stick, ext4, mounted at `/mnt/usb` (data, logs, swap, backups) |
| Line | 100/100 Mbit/s fiber, DHCP on WAN |

See [troubleshooting.md → Hardware limits](docs/troubleshooting.md#hardware-limits-worth-knowing) for this chipset's quirks (one SSID per radio, no DFS, no WPA3).

## Repository layout

```
.
├── docs/
│   ├── installation.md        # full build log: flashing → every service, with every command
│   ├── status-page.md         # dashboard, data endpoint, reminders, security model
│   ├── maintenance.md         # monitoring, backups, update routine, diagnostics
│   └── troubleshooting.md     # problems met and their fixes, hardware limits
├── www/
│   ├── rtac3200.html          # the status dashboard  -> /www/rtac3200.html
│   └── cgi-bin/rtac3200-status  # its JSON endpoint   -> /www/cgi-bin/rtac3200-status
├── scripts/
│   ├── install-status-page.sh # installs the dashboard + reminders
│   ├── install-extras.sh      # logging, outage monitor, latency graphs, nightly backup
│   ├── remind.sh              # ntfy push reminders (daily or every N days)
│   └── wg-add.sh              # optional: add a WireGuard client with a QR code
├── config/
│   ├── adguard-custom-rules.txt
│   ├── crontab.example
│   └── sysupgrade.conf.example
└── screenshots/
```

## Quick start

The full build is described step by step in **[docs/installation.md](docs/installation.md)**. To add the dashboard and add-ons to an existing OpenWrt router with a USB stick at `/mnt/usb`:

```sh
# on the router
cd /tmp
wget -O repo.tar.gz https://github.com/<user>/<repo>/archive/refs/heads/main.tar.gz
tar xzf repo.tar.gz && cd <repo>-main

sh scripts/install-extras.sh        # logging, monitoring, backups
sh scripts/install-status-page.sh   # dashboard + reminders
```

Then open **`https://192.168.1.1/rtac3200.html`**.

## Design principles

- **Nothing exposed to the internet.** There are no WAN port forwards, and remote access is Tailscale only.
- **Manual updates.** The dashboard *checks* for updates and sorts them by risk (app / core / firmware), but never installs anything.
- **Survives reflashing.** Scripts and config are listed in `sysupgrade.conf`, and the package list is saved to USB nightly.
- **Small footprint.** POSIX sh, BusyBox and OpenWrt's own `jshn`/`jsonfilter`. No Python, Node or extra web server.
- **Safe to re-run.** Every install script is idempotent and backs up what it replaces.

## Security notes

- The dashboard has no login and is intended for a trusted LAN / tailnet only. See [status-page.md → Security model](docs/status-page.md#security-model).
- Router backups contain secrets (Wi-Fi key, Tailscale node key, Samba passwords). They're kept on the USB stick, outside the file share, and are excluded by `.gitignore`.
- No credentials, keys or personal identifiers are stored in this repository. Values you must supply are shown as `<PLACEHOLDERS>`.

## Credits & licensing

* Inspiration: [ImAthanasia/rt-ac3200-openwrt](https://github.com/imathanasia/rt-ac3200-openwrt) by [@ImAthanasia](https://github.com/ImAthanasia) (MIT): a ready-to-flash OpenWrt 25.12 build for this router. The idea of an in-router status page at `/rtac3200.html` comes from there; this repository is an independent implementation.
* Base: [OpenWrt](https://openwrt.org) (GPL-2.0). Device support for `asus,rt-ac3200` comes from upstream; images are built with the official [Firmware Selector](https://firmware-selector.openwrt.org/?target=bcm53xx%2Fgeneric&id=asus_rt-ac3200).
* Services: [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) (GPL-3.0), [Tailscale](https://github.com/tailscale/tailscale) (BSD-3-Clause), [banIP](https://github.com/openwrt/packages/tree/master/net/banip) (GPL-3.0), [Samba](https://www.samba.org) (GPL-3.0), [ntfy](https://github.com/binwiederhier/ntfy) (Apache-2.0 / GPL-2.0), installed from the OpenWrt package feeds.
* Recovery utility / stock firmware: ASUS. Not included in this repository.
* This repository's scripts, status page, configs and documentation: [MIT](LICENSE).

No firmware images or third-party binaries are redistributed here; every component keeps its own license.

Not affiliated with ASUS, Broadcom, OpenWrt, Tailscale, AdGuard or the rt-ac3200-openwrt project. Flash at your own risk.

## Disclaimer

This project is shared for educational and personal use, **as is, without warranty of any kind**. Flashing firmware, changing router settings or running these scripts can brick your device, void its warranty, break your internet connection or expose your network if misconfigured. **You use everything here entirely at your own risk.**

The author accepts **no responsibility or liability** for any damage, data loss, downtime, security incident, or misuse arising from this repository or anything derived from it. You are responsible for checking that your use complies with the laws and regulations where you live, and with the terms of your internet provider and of any services you connect to.

Not affiliated with ASUS, Broadcom, OpenWrt, Tailscale, AdGuard or the rt-ac3200-openwrt project. See [LICENSE](LICENSE) for the full terms.
