# Installation guide

A complete, repeatable log of replacing the stock ASUS firmware on an **RT-AC3200** with **OpenWrt 25.12**, then adding ad blocking, remote access, a USB file share, traffic shaping, statistics and a blocklist firewall. Every command that was run is here, along with the problems that came up and how they were fixed.

> **Placeholders.** Values in angle brackets are yours to fill in: `<SSID>`, `<WIFI_PASSWORD>`, `<COUNTRY>` (two-letter code, e.g. `DE`), `<ZONENAME>` / `<TZ_STRING>` (e.g. `Europe/Berlin` / `CET-1CEST,M3.5.0,M10.5.0/3`), `<SHARE_USER>`, `<TAILSCALE_IP>`. Never commit real passwords; keep them in a password manager.

> **Pasting long blocks into SSH.** Pasting many lines straight into the shell can get jumbled. Paste into a file instead: `cat > /tmp/step.sh`, paste, press Enter, then **Ctrl+D**, then `sh /tmp/step.sh`.

## Contents

1. [Flashing](#1-flashing)
2. [Health check and packages](#2-health-check-and-packages)
3. [Wi-Fi](#3-wi-fi)
4. [AdGuard Home](#4-adguard-home)
5. [Tailscale](#5-tailscale)
6. [USB stick](#6-usb-stick)
7. [File share (Samba 4) and DLNA](#7-file-share-samba-4-and-dlna)
8. [SQM / cake](#8-sqm--cake)
9. [Bandwidth statistics](#9-bandwidth-statistics)
10. [banIP](#10-banip)
11. [Security hardening](#11-security-hardening)
12. [Backups and upgrades](#12-backups-and-upgrades)
13. [Appendix: WireGuard](#appendix-wireguard)

---

## 1. Flashing

**Preparation**

1. Download the stock ASUS firmware and the **ASUS Firmware Restoration** tool, as a way back.
2. Build the image in the [OpenWrt Firmware Selector](https://firmware-selector.openwrt.org/?target=bcm53xx%2Fgeneric&id=asus_rt-ac3200): ASUS RT-AC3200, release 25.12.x, file `…-asus_rt-ac3200-squashfs.trx`. Verify its SHA256.

**Flash in rescue mode**

1. Cable from the PC to LAN port 1, WAN unplugged, PC Wi-Fi off.
2. Give the PC a fixed address: `192.168.1.10`, mask `255.255.255.0`, no gateway.
3. Power off, hold **Reset**, power on, keep holding ~10 s until the power LED blinks slowly. Check with `ping 192.168.1.1`.
4. Run ASUS Firmware Restoration as administrator → Browse → the `.trx` → Upload.
5. Wait 3–5 minutes without touching the power.
6. Set the PC back to DHCP, open `http://192.168.1.1`, and set a root password under **System → Administration**.

**SSH host key warning.** The first SSH login warns *REMOTE HOST IDENTIFICATION HAS CHANGED*. That's expected, because OpenWrt generates a new host key. On the PC:

```powershell
ssh-keygen -R 192.168.1.1
ssh root@192.168.1.1
```

Compare the fingerprint with the one the router reports:

```sh
dropbearkey -y -f /etc/dropbear/dropbear_ed25519_host_key | grep -i fingerprint
```

## 2. Health check and packages

```sh
cat /etc/openwrt_release | grep DESCRIPTION
free -m          # BusyBox shows KB even with -m
df -h /overlay
iw dev           # phy0, phy1, phy2 expected
```

OpenWrt 25.12 uses **apk** instead of opkg. Install the packages:

```sh
apk update
apk add luci-ssl block-mount kmod-usb-storage-uas kmod-fs-ext4 e2fsprogs \
  luci-proto-wireguard qrencode \
  luci-app-minidlna \
  luci-app-nlbwmon luci-app-vnstat2 luci-app-statistics collectd-mod-interface \
  luci-app-sqm luci-app-banip
apk add adguardhome tailscale
```

> Packages installed with apk are **not** part of the firmware image. After a reflash they must be reinstalled from the saved list (see [section 12](#12-backups-and-upgrades)).

**Time zone and hostname**

```sh
uci set system.@system[0].zonename='<ZONENAME>'
uci set system.@system[0].timezone='<TZ_STRING>'
uci set system.@system[0].hostname='rt-ac3200'
uci commit system && service system reload
```

## 3. Wi-Fi

| Radio | Band | Setting |
|---|---|---|
| radio1 (phy1) | 2.4 GHz | Channel 6, HT20 |
| radio0 (phy0) | 5 GHz | Channel 36, VHT80 |
| radio2 (phy2) | 5 GHz | **Disabled**, because the driver can't use DFS channels (see below) |

```sh
SSID='<SSID>'
PASS='<WIFI_PASSWORD>'
for r in radio0 radio1 radio2; do
  uci set wireless.$r.country='<COUNTRY>'
  uci set wireless.$r.disabled='0'
done
uci set wireless.radio1.channel='6';  uci set wireless.radio1.htmode='HT20'
uci set wireless.radio0.channel='36'; uci set wireless.radio0.htmode='VHT80'
for i in default_radio0 default_radio1 default_radio2; do
  uci set wireless.$i.ssid="$SSID"
  uci set wireless.$i.encryption='psk2+ccmp'
  uci set wireless.$i.key="$PASS"
  uci set wireless.$i.network='lan'
  uci set wireless.$i.disabled='0'   # 25.12 disables wifi-iface sections by default
done
uci set wireless.radio2.disabled='1'
uci commit wireless
wifi reload
```

**Pitfalls on this hardware**

- In 25.12 the **wifi-iface** sections are disabled by default, separately from the radios. Without `disabled='0'` on `default_radioN`, `iwinfo` shows only *Mode: Client*.
- `command failed: I/O error (-5)` in the log is harmless. The Broadcom driver rejects optional settings such as transmit power.
- radio2 offers channel 100, but **brcmfmac can't run an AP on DFS channels** and falls back to 36, colliding with radio0. Either turn radio2 off (used here), or run both 5 GHz radios at 40 MHz on 36 and 44.
- **One SSID per radio.** Adding a second network (for example a guest network) to radio0/radio1 took all Wi-Fi down. A guest network needs its own radio.

Check: `iwinfo | grep -E 'ESSID|Mode|Channel'`

## 4. AdGuard Home

**Move dnsmasq to port 54** and hand out the router as gateway and DNS:

```sh
uci set dhcp.@dnsmasq[0].port='54'
uci set dhcp.@dnsmasq[0].domain='lan'
uci set dhcp.@dnsmasq[0].local='/lan/'
uci add_list dhcp.lan.dhcp_option='3,192.168.1.1'
uci add_list dhcp.lan.dhcp_option='6,192.168.1.1'
uci commit dhcp
service dnsmasq restart
```

(`udhcpc: no lease, failing` on restart is good: there is no other DHCP server on the LAN.)

**Start it and run the wizard** at `http://192.168.1.1:3000`. Admin UI: all interfaces, **port 8080** (80 is LuCI). DNS: all interfaces, **port 53**.

```sh
uci set adguardhome.config.enabled='1' 2>/dev/null; uci commit adguardhome
service adguardhome enable
service adguardhome start
```

**Memory limit** (256 MB RAM):

```sh
uci set adguardhome.config.memlimit='100'
uci set adguardhome.config.gc='50'
uci commit adguardhome
service adguardhome restart
```

**Settings in the AdGuard Home UI**

| Setting | Value |
|---|---|
| Upstream DNS (DoH) | `https://dns.quad9.net/dns-query`, `https://cloudflare-dns.com/dns-query`, mode *Load balancing* |
| Bootstrap DNS | `9.9.9.9`, `1.1.1.1` |
| Private reverse DNS | `127.0.0.1:54`, with *Use private reverse DNS resolvers* on (shows device names) |
| Blocklists | AdGuard DNS filter; optionally HaGeZi Multi Normal. At most 2–3 big lists (RAM) |
| Custom rules | Optional household rules: [`config/adguard-custom-rules.txt`](../config/adguard-custom-rules.txt) |

AdGuard Home identifies clients by **IP address**, because dnsmasq hands out addresses, so per-device rules need fixed DHCP leases.

**Test**

```sh
nslookup doubleclick.net 192.168.1.1   # -> 0.0.0.0 (blocked)
nslookup openwrt.org 192.168.1.1       # -> real address
```

## 5. Tailscale

**Interface and firewall zone**

```sh
uci set network.tailscale=interface
uci set network.tailscale.proto='none'
uci set network.tailscale.device='tailscale0'
uci commit network

uci add firewall zone
uci set firewall.@zone[-1].name='tailscale'
uci set firewall.@zone[-1].network='tailscale'
uci set firewall.@zone[-1].input='ACCEPT'
uci set firewall.@zone[-1].output='ACCEPT'
uci set firewall.@zone[-1].forward='ACCEPT'
uci set firewall.@zone[-1].masq='1'
uci set firewall.@zone[-1].mtu_fix='1'
for pair in tailscale:lan lan:tailscale tailscale:wan; do
  uci add firewall forwarding
  uci set firewall.@forwarding[-1].src="${pair%%:*}"
  uci set firewall.@forwarding[-1].dest="${pair##*:}"
done
uci commit firewall
service tailscale enable
service tailscale start
```

**Log in**, advertising the LAN and an exit node:

```sh
tailscale up --advertise-routes=192.168.1.0/24 --advertise-exit-node --accept-dns=false --netfilter-mode=off
```

**In the Tailscale admin console**

1. Router → *Edit route settings*: approve `192.168.1.0/24` and *Use as exit node*.
2. Router → *Disable key expiry* (otherwise it logs out after 180 days).
3. DNS → add the router's Tailscale IP (`<TAILSCALE_IP>`) as nameserver and enable *Override DNS servers*, so ad blocking works away from home too.

No ports are opened on the WAN. All remote access goes through Tailscale.

## 6. USB stick

**Format as ext4 and mount at `/mnt/usb` by label**

```sh
umount /dev/sda1 2>/dev/null
mkfs.ext4 -F -L usb /dev/sda1
[ -f /etc/config/fstab ] || block detect > /etc/config/fstab
mkdir -p /mnt/usb
uci set fstab.@global[0].anon_mount='0'
uci add fstab mount
uci set fstab.@mount[-1].label='usb'
uci set fstab.@mount[-1].target='/mnt/usb'
uci set fstab.@mount[-1].options='rw,noatime'
uci set fstab.@mount[-1].enabled='1'
uci commit fstab
block mount
df -h /mnt/usb
```

**256 MB swap file** (a safety net only):

```sh
dd if=/dev/zero of=/mnt/usb/swapfile bs=1M count=256
chmod 600 /mnt/usb/swapfile
mkswap /mnt/usb/swapfile
uci add fstab swap
uci set fstab.@swap[-1].device='/mnt/usb/swapfile'
uci set fstab.@swap[-1].enabled='1'
uci commit fstab
echo 'vm.swappiness=10' > /etc/sysctl.d/99-swap.conf
sysctl -p /etc/sysctl.d/99-swap.conf
swapon /mnt/usb/swapfile
```

**Move AdGuard Home's data to the stick**

```sh
service adguardhome stop
mkdir -p /mnt/usb/adguardhome
cp -a /var/lib/adguardhome/. /mnt/usb/adguardhome/ 2>/dev/null
chown -R adguardhome:adguardhome /mnt/usb/adguardhome
uci set adguardhome.config.work_dir='/mnt/usb/adguardhome'
uci commit adguardhome
service adguardhome start
```

> Right after this, DNS may answer *Connection refused* for a short while: the first start loads blocklists from the stick. Wait. Emergency fallback: set `work_dir` back to `/var/lib/adguardhome`.

The stick works on the USB 2.0 or the USB 3.0 port (`cat /sys/bus/usb/devices/*/speed` shows `5000` for USB 3). USB 3.0 is known to interfere with 2.4 GHz Wi-Fi. If 2.4 GHz devices start dropping, move it back to USB 2.0.

## 7. File share (Samba 4) and DLNA

> The share first ran on **ksmbd**. iPhones saw it as read-only, and with `streams_xattr` (added for iOS error -8058) uploads from Windows were truncated. **Samba 4 with Apple extensions** fixed both.

**User and folders**

```sh
. /lib/functions.sh
group_add <SHARE_USER> 1000
user_add <SHARE_USER> 1000 1000 <SHARE_USER> /var /bin/false
mkdir -p /mnt/usb/share/Video /mnt/usb/share/Music /mnt/usb/share/Pictures /mnt/usb/share/Files
chown -R <SHARE_USER>:<SHARE_USER> /mnt/usb/share
chmod -R 775 /mnt/usb/share
```

**Samba 4**

```sh
apk add samba4-server luci-app-samba4
uci set samba4.@samba[0].workgroup='WORKGROUP'
uci set samba4.@samba[0].description='RT-AC3200'
uci set samba4.@samba[0].interface='lan'
uci set samba4.@samba[0].macos='1'
uci set samba4.@samba[0].disable_netbios='1'
uci set samba4.@samba[0].disable_ad_dc='1'
uci set samba4.@samba[0].disable_winbind='1'
uci add samba4 sambashare
uci set samba4.@sambashare[-1].name='share'
uci set samba4.@sambashare[-1].path='/mnt/usb/share'
uci set samba4.@sambashare[-1].read_only='no'
uci set samba4.@sambashare[-1].guest_ok='no'
uci set samba4.@sambashare[-1].users='<SHARE_USER>'
uci set samba4.@sambashare[-1].create_mask='0664'
uci set samba4.@sambashare[-1].dir_mask='0775'
uci commit samba4
smbpasswd -a <SHARE_USER>
service samba4 enable; service samba4 restart
netstat -tln | grep ':445'
```

| Setting | Why |
|---|---|
| `interface = lan` | Binds to 192.168.1.1. Tailscale clients reach it through the subnet route at the same address. |
| `macos = 1` | Apple SMB extensions (vfs_fruit), giving iPhones full read/write |
| `users = <SHARE_USER>` | Only this account can log in |

**Connecting:** Windows `\\192.168.1.1\share` · iPhone *Files → Connect to Server* `smb://192.168.1.1`. Away from home, use the same address with Tailscale on. The router's Tailscale IP does **not** work for the share.

**DLNA (MiniDLNA)**

```sh
mkdir -p /mnt/usb/.minidlna
uci set minidlna.config.enabled='1'
uci set minidlna.config.interface='br-lan'
uci set minidlna.config.friendly_name='Home Media'
uci set minidlna.config.db_dir='/mnt/usb/.minidlna'
uci set minidlna.config.log_dir='/mnt/usb/.minidlna'
uci -q delete minidlna.config.media_dir
uci add_list minidlna.config.media_dir='V,/mnt/usb/share/Video'
uci add_list minidlna.config.media_dir='A,/mnt/usb/share/Music'
uci add_list minidlna.config.media_dir='P,/mnt/usb/share/Pictures'
uci set minidlna.config.inotify='1'
uci commit minidlna
chown -R "$(uci -q get minidlna.config.user || echo root)" /mnt/usb/.minidlna
service minidlna enable; service minidlna restart
```

## 8. SQM / cake

Line measured at ~106/106 Mbit/s (fiber), so SQM is set ~10 % lower, with per-device fairness.

```sh
uci set firewall.@defaults[0].flow_offloading='0'
uci commit firewall
WANDEV=$(uci get network.wan.device)
uci set sqm.@queue[0].interface="$WANDEV"
uci set sqm.@queue[0].enabled='1'
uci set sqm.@queue[0].download='95000'
uci set sqm.@queue[0].upload='95000'
uci set sqm.@queue[0].qdisc='cake'
uci set sqm.@queue[0].script='piece_of_cake.qos'
uci set sqm.@queue[0].linklayer='ethernet'
uci set sqm.@queue[0].overhead='44'
uci set sqm.@queue[0].qdisc_advanced='1'
uci set sqm.@queue[0].squash_dscp='1'
uci set sqm.@queue[0].squash_ingress='1'
uci set sqm.@queue[0].ingress_ecn='ECN'
uci set sqm.@queue[0].egress_ecn='NOECN'
uci set sqm.@queue[0].qdisc_really_really_advanced='1'
uci set sqm.@queue[0].iqdisc_opts='nat dual-dsthost ingress'
uci set sqm.@queue[0].eqdisc_opts='nat dual-srchost'
uci commit sqm
service firewall restart
service sqm enable; service sqm restart
```

| Setting | Why |
|---|---|
| 95000 / 95000 | ~10 % below line rate, so queues form where cake controls them |
| ethernet, overhead 44 | Framing overhead for fiber over Ethernet |
| `nat dual-dsthost` / `dual-srchost` | Fair share per device, not per connection |
| `flow_offloading = 0` | Offloading bypasses SQM |

Result on the [Waveform bufferbloat test](https://www.waveform.com/tools/bufferbloat): **A+**.

## 9. Bandwidth statistics

```sh
WANDEV=$(uci get network.wan.device)
mkdir -p /mnt/usb/nlbwmon /mnt/usb/vnstat /mnt/usb/rrd

# nlbwmon - per device
uci set nlbwmon.@nlbwmon[0].database_directory='/mnt/usb/nlbwmon'
uci set nlbwmon.@nlbwmon[0].commit_interval='6h'
uci set nlbwmon.@nlbwmon[0].database_generations='24'
uci commit nlbwmon
service nlbwmon enable; service nlbwmon restart

# vnstat2 - totals per day/month
service vnstat stop 2>/dev/null
sed -i 's|^;*DatabaseDir.*|DatabaseDir "/mnt/usb/vnstat"|' /etc/vnstat.conf
chown -R vnstat:vnstat /mnt/usb/vnstat 2>/dev/null
uci -q delete vnstat.@vnstat[0].interface
uci add_list vnstat.@vnstat[0].interface="$WANDEV"
uci commit vnstat
service vnstat enable; service vnstat start

# collectd - graphs
uci set luci_statistics.collectd_rrdtool.DataDir='/mnt/usb/rrd'
uci set luci_statistics.collectd_interface.enable='1'
uci -q delete luci_statistics.collectd_interface.Interfaces
for i in "$WANDEV" br-lan phy0-ap0 phy1-ap0; do
  uci add_list luci_statistics.collectd_interface.Interfaces="$i"
done
uci set luci_statistics.collectd_cpu.enable='1'
uci set luci_statistics.collectd_memory.enable='1'
uci -q set luci_statistics.collectd_load.enable='1'
uci commit luci_statistics
service luci_statistics enable; service luci_statistics restart
```

If a new LuCI menu doesn't appear: `rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache; service rpcd restart`, then log out and in.

| Tool | Where in LuCI | Shows |
|---|---|---|
| nlbwmon | Services → Netlink Bandwidth Monitor | Traffic per device and protocol |
| vnstat2 | Status → vnStat Traffic Monitor | Totals per hour/day/month |
| collectd | Statistics → Graphs | Traffic, CPU, memory, ping over time |

## 10. banIP

Feeds per the banIP starter recommendation (~20,000 addresses): `cinsscore`, `debl`, `turris` on inbound traffic, and `doh` on LAN → internet so devices can't bypass AdGuard Home with their own DNS-over-HTTPS.

```sh
mkdir -p /mnt/usb/banip/base /mnt/usb/banip/report /mnt/usb/banip/backup
uci set banip.global.ban_enabled='1'
uci set banip.global.ban_autodetect='1'
uci set banip.global.ban_basedir='/mnt/usb/banip/base'
uci set banip.global.ban_reportdir='/mnt/usb/banip/report'
uci set banip.global.ban_backupdir='/mnt/usb/banip/backup'
uci set banip.global.ban_cores='1'
uci set banip.global.ban_splitsize='1024'
uci set banip.global.ban_reportelements='0'
uci -q delete banip.global.ban_feed
uci -q delete banip.global.ban_blockinput
uci -q delete banip.global.ban_blockforwardwan
uci -q delete banip.global.ban_blockforwardlan
for f in cinsscore debl turris; do
  uci add_list banip.global.ban_feed="$f"
  uci add_list banip.global.ban_blockinput="$f"
  uci add_list banip.global.ban_blockforwardwan="$f"
done
uci add_list banip.global.ban_feed='doh'
uci add_list banip.global.ban_blockforwardlan='doh'
uci commit banip
service banip enable
service banip start
service banip status
```

If something breaks: `service banip stop`.

## 11. Security hardening

**SSH keys only.** On the PC (PowerShell):

```powershell
ssh-keygen -t ed25519
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh root@192.168.1.1 "cat > /etc/dropbear/authorized_keys && chmod 600 /etc/dropbear/authorized_keys"
```

After confirming a password-less login from a new window, turn passwords off on the router:

```sh
uci set dropbear.@dropbear[0].PasswordAuth='off'
uci set dropbear.@dropbear[0].RootPasswordAuth='off'
uci commit dropbear && service dropbear restart
```

Back up the private key. If it's lost, log in to LuCI and re-enable password login under *System → Administration → SSH Access*.

**HTTPS for LuCI**

```sh
uci set uhttpd.main.redirect_https='1'
uci commit uhttpd && service uhttpd restart
```

**Force all DNS through the router and block DNS-over-TLS**

```sh
uci add firewall redirect
uci set firewall.@redirect[-1].name='Force-DNS'
uci set firewall.@redirect[-1].src='lan'
uci set firewall.@redirect[-1].src_dport='53'
uci set firewall.@redirect[-1].dest_port='53'
uci set firewall.@redirect[-1].proto='tcp udp'
uci set firewall.@redirect[-1].target='DNAT'
uci add firewall rule
uci set firewall.@rule[-1].name='Block-DoT'
uci set firewall.@rule[-1].src='lan'
uci set firewall.@rule[-1].dest='wan'
uci set firewall.@rule[-1].dest_port='853'
uci set firewall.@rule[-1].proto='tcp udp'
uci set firewall.@rule[-1].target='REJECT'
uci commit firewall && service firewall restart
```

Test from a PC: `nslookup doubleclick.net 8.8.8.8` returns `0.0.0.0`. The query is intercepted and answered by AdGuard Home.

**Security assessment**

| Area | State | Possible improvement |
|---|---|---|
| Internet exposure | No open WAN ports, no UPnP/WPS, banIP, IPv6 firewall | – |
| Administration | SSH key only, HTTPS | Strong root password |
| Remote access | Tailscale, outbound only | 2FA on the Tailscale account; optional Tailnet Lock |
| DNS | DoH upstream, forced DNS, DoH/DoT bypass blocked | – |
| Segmentation | One flat LAN | Separate IoT network on its own radio or access point |
| Wi-Fi | WPA2-AES; Broadcom firmware no longer updated | Long random passphrase |

## 12. Backups and upgrades

**Keep files on upgrade:** see [`config/sysupgrade.conf.example`](../config/sysupgrade.conf.example).

```sh
cp /etc/apk/world /mnt/usb/packages.txt
```

**Backup:** LuCI → *System → Backup / Flash Firmware → Generate archive*, or automatically every night with [`scripts/install-extras.sh`](../scripts/install-extras.sh).

**Upgrading OpenWrt**

1. Download the new `asus_rt-ac3200-squashfs.trx` and verify its SHA256.
2. LuCI → *System → Backup / Flash Firmware → Flash image*, with **Keep settings** ticked.
3. Reinstall packages and reboot:

```sh
apk update && apk add $(cat /mnt/usb/packages.txt)
reboot
```

**Recovery:** if the router stops booting, use rescue mode ([section 1](#1-flashing)) to flash OpenWrt or the stock firmware, then restore the backup archive in LuCI.

---

## Appendix: WireGuard

Not used by default (Tailscale covers remote access), but ready if needed. It requires opening UDP 51820 and a dynamic DNS name. It won't work behind CGNAT.

```sh
umask 077; mkdir -p /etc/wireguard/peers
wg genkey > /etc/wireguard/server.key
wg pubkey < /etc/wireguard/server.key > /etc/wireguard/server.pub
uci set network.wg0=interface
uci set network.wg0.proto='wireguard'
uci set network.wg0.private_key="$(cat /etc/wireguard/server.key)"
uci set network.wg0.listen_port='51820'
uci add_list network.wg0.addresses='10.10.0.1/24'
uci commit network
uci add_list firewall.@zone[0].network='wg0'
uci add firewall rule
uci set firewall.@rule[-1].name='Allow-WireGuard'
uci set firewall.@rule[-1].src='wan'
uci set firewall.@rule[-1].proto='udp'
uci set firewall.@rule[-1].dest_port='51820'
uci set firewall.@rule[-1].target='ACCEPT'
uci commit firewall
service network reload; sleep 3; service firewall restart
```

Then add devices with [`scripts/wg-add.sh`](../scripts/wg-add.sh), and add `/etc/wireguard/` to `/etc/sysupgrade.conf`.
