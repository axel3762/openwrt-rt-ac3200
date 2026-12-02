#!/bin/sh
# install-status-page.sh - installs the status page, its data script and phone reminders.
# Run on the router from the repository folder:   sh scripts/install-status-page.sh
# Safe to run more than once. Existing reminders and the ntfy topic are kept.
set -e
cd "$(dirname "$0")/.."

for f in www/rtac3200.html www/cgi-bin/rtac3200-status scripts/remind.sh; do
  [ -f "$f" ] || { echo "Missing $f - run this from the repository folder."; exit 1; }
done
sed -i 's/\r$//' www/rtac3200.html www/cgi-bin/rtac3200-status scripts/remind.sh

echo "=== Backup of current files to /root/pre-status-page/ (first run only)"
if [ ! -d /root/pre-status-page ]; then
  mkdir -p /root/pre-status-page
  cp /www/rtac3200.html /www/cgi-bin/rtac3200-status /root/remind.sh /etc/crontabs/root /root/pre-status-page/ 2>/dev/null || true
fi

echo "=== Status page"
cp www/rtac3200.html /www/rtac3200.html
cp www/cgi-bin/rtac3200-status /www/cgi-bin/rtac3200-status
chmod +x /www/cgi-bin/rtac3200-status
rm -f /tmp/rtac-services.json

echo "=== Phone reminders"
[ -s /root/remind-topic ] || echo "remind-$(cut -c1-18 /proc/sys/kernel/random/uuid)" > /root/remind-topic
touch /root/reminders.txt
cp scripts/remind.sh /root/remind.sh
chmod +x /root/remind.sh
/root/remind.sh --apply

echo "=== Keep on firmware upgrades"
printf '/root/\n/etc/crontabs/root\n/www/rtac3200.html\n/www/cgi-bin/rtac3200-status\n' >> /etc/sysupgrade.conf
sort -u /etc/sysupgrade.conf -o /etc/sysupgrade.conf

echo
echo "Done. Open https://192.168.1.1/rtac3200.html"
echo "Subscribe to this topic in the ntfy app on your phone(s):  $(cat /root/remind-topic)"
