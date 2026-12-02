#!/bin/sh
# install-extras.sh - monitoring and maintenance add-ons for an OpenWrt router with a USB stick at /mnt/usb
#
# Installs:  persistent system log on USB + weekly rotation
#            outage monitor (/root/netcheck.sh, every minute)
#            latency graphs (collectd ping)
#            nightly config backup to USB (keeps 14)
# Also:      limits ttyd (browser terminal) to the LAN, removes Wake-on-LAN if installed.
# Safe to run more than once.

grep -q ' /mnt/usb ' /proc/mounts || { echo "USB stick not mounted at /mnt/usb - stopping."; exit 1; }
say() { echo; echo "=== $1"; }

say "Installing packages"
apk update >/dev/null || echo "WARNING: apk update failed"
for p in collectd-mod-ping; do
  apk add "$p" >/dev/null 2>&1 && echo "  ok: $p" || echo "  FAILED: $p"
done

say "Wake-on-LAN: remove if installed"
WOL=""
for p in luci-app-wol etherwake; do apk info -e "$p" >/dev/null 2>&1 && WOL="$WOL $p"; done
if [ -n "$WOL" ]; then apk del $WOL >/dev/null 2>&1 && echo "  removed:$WOL" || echo "  could not remove:$WOL"; else echo "  not installed - nothing to do"; fi

say "Terminal (ttyd): home network only"
if uci -q get ttyd.@ttyd[0] >/dev/null; then
  uci set ttyd.@ttyd[0].interface='@lan'
  uci commit ttyd
  service ttyd enable; service ttyd restart
  echo "  ok"
else
  echo "  ttyd config not found - skipped"
fi

say "Persistent system log on USB"
mkdir -p /mnt/usb/logs
uci set system.@system[0].log_file='/mnt/usb/logs/system.log'
uci set system.@system[0].cronloglevel='9'
uci commit system
service log restart
if ! grep -q 'service log restart' /etc/rc.local; then
  if grep -q '^exit 0' /etc/rc.local; then
    sed -i '/^exit 0/i (sleep 30; service log restart) &' /etc/rc.local
  else
    echo '(sleep 30; service log restart) &' >> /etc/rc.local
  fi
fi
cat > /root/rotate-logs.sh <<'EOF'
#!/bin/sh
# Weekly log rotation, keeps 8 weeks
cd /mnt/usb/logs || exit 1
[ -s system.log ] && mv system.log "system-$(date +%F).log" && service log restart
gzip system-*.log 2>/dev/null
ls -t system-*.log.gz 2>/dev/null | tail -n +9 | xargs -r rm
EOF
echo "  ok"

say "Outage monitor"
cat > /root/netcheck.sh <<'EOF'
#!/bin/sh
# Runs every minute. Logs when the internet goes down and comes back.
STATE=/tmp/netcheck.state
if ping -c 2 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -c 2 -W 2 9.9.9.9 >/dev/null 2>&1; then NOW=up; else NOW=down; fi
OLD=$(cat $STATE 2>/dev/null || echo up)
echo $NOW > $STATE
[ "$NOW" = "$OLD" ] && exit 0
if [ "$NOW" = down ]; then
  date +%s > /tmp/netcheck.since
  MSG="Internet DOWN"
else
  S=$(cat /tmp/netcheck.since 2>/dev/null || date +%s)
  MSG="Internet UP again after about $(( ($(date +%s) - S) / 60 )) min"
fi
logger -t netcheck "$MSG"
echo "$(date '+%F %T') $MSG" >> /mnt/usb/logs/outages.txt
EOF
echo "  ok"

say "Latency graphs (collectd ping)"
GW=$(ip route show default | awk '{print $3; exit}')
uci set luci_statistics.collectd_ping=statistics
uci set luci_statistics.collectd_ping.enable='1'
uci set luci_statistics.collectd_ping.Interval='30'
uci -q delete luci_statistics.collectd_ping.Hosts
uci add_list luci_statistics.collectd_ping.Hosts='1.1.1.1'
uci add_list luci_statistics.collectd_ping.Hosts='9.9.9.9'
[ -n "$GW" ] && uci add_list luci_statistics.collectd_ping.Hosts="$GW"
uci commit luci_statistics
service luci_statistics restart
echo "  ok (ISP gateway: ${GW:-not found})"

say "Nightly backup"
cat > /root/backup.sh <<'EOF'
#!/bin/sh
# Nightly config backup to the USB stick, keeps 14 days
grep -q ' /mnt/usb ' /proc/mounts || { logger -t backup "USB not mounted - skipped"; exit 1; }
DIR=/mnt/usb/backup; mkdir -p "$DIR"; chmod 700 "$DIR"
F="$DIR/config-$(date +%F).tar.gz"
if sysupgrade -b "$F" >/dev/null 2>&1; then logger -t backup "Saved $F"; else logger -t backup "Backup FAILED"; fi
cp /etc/apk/world /mnt/usb/packages.txt
ls -t "$DIR"/config-*.tar.gz | tail -n +15 | xargs -r rm
EOF
echo "  ok"

say "Scheduled jobs"
chmod +x /root/rotate-logs.sh /root/netcheck.sh /root/backup.sh
touch /etc/crontabs/root
addcron() { grep -qF "$2" /etc/crontabs/root || echo "$1 $2" >> /etc/crontabs/root; }
addcron "* * * * *" "/root/netcheck.sh"
addcron "30 3 * * *" "/root/backup.sh"
addcron "0 4 * * 0" "/root/rotate-logs.sh"
service cron enable; service cron restart
cat /etc/crontabs/root

say "Keep everything on firmware upgrades"
printf '/root/\n/etc/crontabs/root\n/www/rtac3200.html\n/www/cgi-bin/rtac3200-status\n' >> /etc/sysupgrade.conf
sort -u /etc/sysupgrade.conf -o /etc/sysupgrade.conf
echo "  ok"

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache; service rpcd restart

say "Tests"
/root/backup.sh
/root/netcheck.sh
logger install-extras-test
sleep 1
echo "cron running:      $(pgrep crond >/dev/null && echo yes || echo NO)"
echo "wake-on-lan gone:  $(apk info -e luci-app-wol >/dev/null 2>&1 && echo NO || echo yes)"
echo "ttyd listening:    $(netstat -tln 2>/dev/null | grep -q ':7681 ' && echo yes || echo NO)"
echo "internet:          $(cat /tmp/netcheck.state)"
echo "log on USB:        $(grep -q install-extras-test /mnt/usb/logs/system.log 2>/dev/null && echo yes || echo NO)"
echo "latest backup:     $(ls -t /mnt/usb/backup/config-*.tar.gz 2>/dev/null | head -n 1)"
echo "free RAM:          $(awk '/MemAvailable/{print int($2/1024)" MB"}' /proc/meminfo)"
echo
echo "Done. Log out of LuCI and back in to see the new menus."
