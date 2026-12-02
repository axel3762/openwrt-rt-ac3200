#!/bin/sh
# Phone reminders: push notifications to phones via ntfy (https://ntfy.sh).
#   remind.sh N         send reminder number N from the list if it is due today (used by cron)
#   remind.sh "text"    send this text now (used for tests)
#   remind.sh --apply   rebuild the cron jobs from the list
# List: /root/reminders.txt, one reminder per line:
#   ON HOUR MINUTE EVERY@FIRSTDATE message     e.g.  1 9 0 5@2026-12-02 Water the plants
#   (ON = 1 or 0; EVERY = repeat every N days, 1 = daily; FIRSTDATE = first day it fires)
#   Older lines without EVERY@FIRSTDATE are treated as daily.
# The list is edited from the status page (https://192.168.1.1/rtac3200.html).
LIST=/root/reminders.txt
TAB=/etc/crontabs/root

if [ "$1" = "--apply" ]; then
  touch "$LIST" "$TAB"
  grep -v '/root/remind.sh' "$TAB" > "$TAB.new"
  n=0
  while read -r on h m rest; do
    n=$((n+1))
    case "$h$m" in ''|*[!0-9]*) continue ;; esac
    [ "$on" = 1 ] && echo "$m $h * * * /root/remind.sh $n" >> "$TAB.new"
  done < "$LIST"
  mv "$TAB.new" "$TAB"
  /etc/init.d/cron restart >/dev/null 2>&1
  exit 0
fi

# Day number of a date (local time); no argument = today
daynum() { echo $(( $(date -d "${1:-$(date +%Y-%m-%d)} 12:00" +%s) / 86400 )); }

T=$(cat /root/remind-topic 2>/dev/null)
[ -n "$T" ] || { logger -t remind "no ntfy topic in /root/remind-topic"; exit 1; }
case "$1" in
  ''|*[!0-9]*) MSG="$1" ;;
  *)
    REST=$(sed -n "${1}p" "$LIST" | cut -d' ' -f4-)
    FIRST=${REST%% *}
    case "$FIRST" in
      *@[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
        EVERY=${FIRST%@*}; START=${FIRST#*@}
        MSG=${REST#"$FIRST"}; MSG=${MSG# }
        case "$EVERY" in ''|*[!0-9]*) EVERY=1 ;; esac
        if [ "$EVERY" -gt 1 ]; then
          t=$(daynum); s=$(daynum "$START") || exit 0
          [ "$t" -ge "$s" ] && [ $(( (t - s) % EVERY )) -eq 0 ] || exit 0
        fi ;;
      *) MSG=$REST ;;
    esac ;;
esac
[ -n "$MSG" ] || MSG="Reminder"

for i in 1 2 3 4 5 6 7 8 9 10; do
  wget -qO- -T 20 --post-data="$MSG" "https://ntfy.sh/$T?title=Reminder&priority=high&tags=bell" >/dev/null 2>&1 && { logger -t remind "sent: $MSG"; exit 0; }
  sleep 60
done
logger -t remind "FAILED to send: $MSG"
echo "$(date '+%F %T') reminder FAILED: $MSG" >> /mnt/usb/logs/outages.txt
