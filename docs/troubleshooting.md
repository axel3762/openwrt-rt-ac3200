# Troubleshooting

Problems met while building this setup, and how they were solved.

| Problem | Cause | Fix |
|---|---|---|
| SSH: *Remote host identification has changed* | New host key after flashing | `ssh-keygen -R 192.168.1.1`, accept the new fingerprint |
| Packages missing after flashing | Image built without a package list | `apk add …` (see installation §2) |
| Wi-Fi networks don't start | 25.12 disables wifi-iface sections by default | `uci set wireless.default_radioN.disabled='0'` |
| Both 5 GHz radios on channel 36 | brcmfmac can't run an AP on DFS channels | Turn radio2 off, or 36/44 at 40 MHz |
| All Wi-Fi down after adding a guest network | The Broadcom chip runs only one SSID per radio | Remove it; a second network needs its own radio |
| Can't mount a FAT32 stick | FAT driver not installed | Format as ext4, or `apk add kmod-fs-vfat kmod-nls-cp437 kmod-nls-iso8859-1` |
| DNS *Connection refused* after moving AdGuard to USB | Slow first start from the stick | Wait; fallback `work_dir=/var/lib/adguardhome` |
| iPhone: share read-only / error -8058 | ksmbd lacks Apple SMB extensions | Samba 4 with `macos=1` |
| Windows uploads truncated to a few bytes | ksmbd + `streams_xattr` | Replaced ksmbd with Samba 4 |
| Samba running but not on port 445 | ksmbd still held the port | `service samba4 restart` |
| Share not reachable via Tailscale IP | Samba binds to the LAN address | Use `\\192.168.1.1\share` with Tailscale on |
| LuCI menu missing after installing a package | Menu cache | `rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache; service rpcd restart`, log in again |
| cron shows as *stopped* | No crontab existed yet | Created when jobs are added |
| Long commands jumbled when pasted into SSH | Terminal echo | `cat > /tmp/x.sh`, paste, Ctrl+D, `sh /tmp/x.sh` |
| Uploaded HTML shows `?` instead of symbols | Windows PowerShell 5.1 re-encodes non-ASCII when piping | Keep files pure ASCII (HTML entities / `\uXXXX`) |
| Scripts fail with `\r` errors | PowerShell adds CRLF line endings | `sed -i 's/\r$//' FILE` (the installer does this) |
| `scp` fails | Dropbear has no SFTP server | `scp -O …`, or `type FILE \| ssh root@192.168.1.1 "cat > /path/FILE"` |
| Update list showed name+version glued together | Parser expected a `-rN` suffix | Regex `-[0-9][^-]*(-r[0-9]+)?$` |

## Hardware limits worth knowing

- **One SSID per radio**, no AP on DFS channels (only 36–48 on 5 GHz).
- **No usteer / 802.11r:** the FullMAC firmware handles those frames itself.
- **WPA3 is unreliable.** Use WPA2-AES (`psk2+ccmp`).
- **The closed Broadcom Wi-Fi firmware is no longer updated.**
- **CPU:** SQM/cake and WireGuard handle ~200–300 Mbit/s, OpenVPN only tens of Mbit/s, Samba ~30–50 MB/s.
- **USB 3.0 can interfere with 2.4 GHz Wi-Fi.** Use the USB 2.0 port if 2.4 GHz devices drop.
