# Status page and phone reminders

A single self-contained web page served by the router's own web server (uhttpd) at `https://192.168.1.1/rtac3200.html`. It's styled after Apple's design language, adapts to light/dark mode and phones, and needs no extra packages.

| Part | Shows / does |
|---|---|
| **Hero** | Hostname, devices online, uptime, internet status (from the outage monitor) |
| **Gauges** | Temperature, CPU load per core, memory in use |
| **Overview** | Uptime, devices by band (5 GHz / 2.4 GHz / wired), USB free space, swap |
| **Apps** | One-tap links to LuCI, AdGuard Home, Tailscale, SQM, terminal… each with a live status dot |
| **Phone reminders** | Push notifications to phones at set times, every day or every N days |
| **Software Update** | Checks for package and firmware updates **on request** and sorts them by risk. Never installs anything. |
| **Devices** | DHCP leases merged with Wi-Fi station data and the ARP table: band, signal bars, wired / idle / offline |

## Files

| Path on router | Source | Purpose |
|---|---|---|
| `/www/rtac3200.html` | [`www/rtac3200.html`](../www/rtac3200.html) | The page (pure ASCII, no external assets) |
| `/www/cgi-bin/rtac3200-status` | [`www/cgi-bin/rtac3200-status`](../www/cgi-bin/rtac3200-status) | JSON data endpoint (POSIX sh + `jshn`) |
| `/root/remind.sh` | [`scripts/remind.sh`](../scripts/remind.sh) | Sends reminders, rebuilds the cron jobs |
| `/root/reminders.txt` | created on install | The reminder list (edited from the page) |
| `/root/remind-topic` | created on install | The private ntfy topic name |

Install with [`scripts/install-status-page.sh`](../scripts/install-status-page.sh). See the [README](../README.md#quick-start).

## Data endpoint

| Request | Returns |
|---|---|
| `GET /cgi-bin/rtac3200-status` | Live stats and clients (polled every 5 s) |
| `GET ?section=services` | Service states, cached for 30 s so the Tailscale binary isn't started on every poll |
| `GET ?section=updates` / `POST` | Last update-check result / start a check (rate-limited to once per 120 s) |
| `GET ?section=remind` | Reminder list, ntfy topic, last send |
| `POST ?section=remindsave` | Save reminders (JSON) |
| `POST ?section=remindtest` | Send a test notification (rate-limited) |

### Update check

**Check Now** runs `apk update` and `apk list --upgradable` in the background, plus a firmware check against `https://downloads.openwrt.org/.versions.json`. Packages are grouped as follows:

- **app**: safe to update. LuCI packages are grouped into one row, *Update together*.
- **core**: busybox, libc, procd, netifd, firewall4, dnsmasq, dropbear, apk-tools… tagged *System core · with care*.
- **firmware**: `kmod-*`, kernel, base-files. These should come with the next firmware image, not individually.

**Copy Update Command** copies `apk update && apk upgrade <app packages>` for you to paste in a terminal.

Version strings are split with `-[0-9][^-]*(-r[0-9]+)?$`, because LuCI versions look like `26.331.75246~a3a5e96` with no `-rN` suffix.

## Phone reminders

Reminders are delivered with [ntfy](https://ntfy.sh): free, no account needed, apps for iOS and Android, and browser notifications on desktop.

1. Install the **ntfy** app and allow notifications.
2. Add a subscription to the topic shown on the status page (use **Copy**). Any number of phones can subscribe.
3. On the page: **+ Add reminder** → time, repeat (every day … every 30 days), first date, message → **Save**.

**How it works**

- Each reminder is one line in `/root/reminders.txt`: `ON HOUR MINUTE EVERY@FIRSTDATE message`.
- Saving runs `remind.sh --apply`, which rebuilds only the `remind.sh` lines in `/etc/crontabs/root` as `M H * * * /root/remind.sh N`. **Message text never goes into the crontab.**
- For "every N days", cron fires daily and `remind.sh` sends only when `(today − first date) mod N = 0`. Unlike `*/5` in cron, this stays correct across month ends.
- If the internet is down, it retries every minute for 10 minutes, then logs to syslog and `/mnt/usb/logs/outages.txt`.

> **Privacy:** on the public ntfy.sh server, anyone who knows a topic name can read its messages. The topic is random. Keep messages general and don't publish your topic. You can also [self-host ntfy](https://docs.ntfy.sh/install/).

> **Reliability:** a router reminder depends on power and internet. For anything important, keep a reminder on the phone itself as the primary one.

## Security model

- The page has **no login**. It's meant for a trusted LAN and Tailscale only, and no WAN port is opened.
- Everything is read-only except the reminder endpoints and the update **check**. Neither can install software or run arbitrary commands.
- Write requests must be `POST` with `Content-Type: application/json`, and the `Origin` must match the router when present. This blocks cross-site requests from other websites (CSRF), because browsers can't send that content type cross-origin without a CORS preflight, which the endpoint never approves.
- Input is strictly validated: hours 0–23, minutes 0–59, repeat 1–30, real dates, control characters stripped, max 8 reminders, 4 KB body limit.
- Anyone on the LAN can still edit reminders. If that matters, put the page behind uhttpd basic auth or a separate login.
