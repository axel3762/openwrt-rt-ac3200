# Maintenance, monitoring and backups

[`scripts/install-extras.sh`](../scripts/install-extras.sh) sets up everything on this page. It's safe to run more than once and stops if the USB stick isn't mounted.

## What it installs

| Item | Details |
|---|---|
| **Persistent log** | System log written to `/mnt/usb/logs/system.log`. A line in `/etc/rc.local` restarts logging 30 s after boot, once USB is mounted. `cronloglevel=9` keeps cron quiet. |
| **Log rotation** | `/root/rotate-logs.sh`, Sundays 04:00. Keeps 8 compressed weeks. |
| **Outage monitor** | `/root/netcheck.sh`, every minute. Pings 1.1.1.1 / 9.9.9.9 and writes `up`/`down` to `/tmp/netcheck.state` (used by the status page). Changes are logged to syslog and `/mnt/usb/logs/outages.txt`. |
| **Latency graphs** | `collectd-mod-ping` pings 1.1.1.1, 9.9.9.9 and the ISP gateway every 30 s (*Statistics → Graphs → Ping*). |
| **Nightly backup** | `/root/backup.sh`, 03:30. `sysupgrade -b` into `/mnt/usb/backup/config-YYYY-MM-DD.tar.gz` (folder mode 700, keeps 14), and copies the package list to `/mnt/usb/packages.txt`. |
| **ttyd** | The browser terminal is limited to the LAN interface. |

Schedule: [`config/crontab.example`](../config/crontab.example).

> **Backups contain secrets** (Wi-Fi key, Tailscale node key, Samba password database). Keep them out of any shared folder, and never commit them. The `.gitignore` excludes `*.tar.gz`.

## Update policy

Updates are **manual**. There are no automatic package or firmware upgrades.

**Monthly routine**

1. Press **Check Now** on the status page.
2. Take a backup (or check last night's in `/mnt/usb/backup/`).
3. Install app and LuCI updates a few at a time, ideally on a cable connection. Update all LuCI packages together. Leave core packages and `kmod-*` for the next firmware image.
4. Watch for new 25.12.x releases and upgrade per [installation.md §12](installation.md#12-backups-and-upgrades).

## Quick diagnostics

```sh
service                                     # all services: enabled/running
cat /etc/apk/world                          # packages installed on purpose
free -m; df -h /mnt/usb                     # memory, USB space
iwinfo | grep -E 'ESSID|Mode|Channel'       # Wi-Fi state
nslookup doubleclick.net 127.0.0.1          # AdGuard blocking -> 0.0.0.0
tailscale status | head
tc qdisc show dev $(uci get network.wan.device) | grep cake
service banip status
logread | tail -n 50; tail /mnt/usb/logs/outages.txt
cat /etc/crontabs/root; pgrep crond
ls -l /mnt/usb/backup
cat /sys/class/thermal/thermal_zone0/temp   # millidegrees C (~50000 is normal)
cat /sys/bus/usb/devices/*/speed            # 5000 = USB 3
/www/cgi-bin/rtac3200-status | head -c 300  # status page data
```
