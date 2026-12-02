#!/bin/sh
# wg-add.sh - add a WireGuard client to interface wg0 and print its config as a QR code.
# Requires the wg0 server setup from docs/installation.md (Appendix: WireGuard).
#
# Usage:  sh /root/wg-add.sh NAME NUMBER      (NUMBER 2-254, unique per device)
# Example: sh /root/wg-add.sh phone-1 2
# After scanning the QR code, delete the client's private key and config from the router.

ENDPOINT='your.ddns.name'     # <-- set to your dynamic DNS name

NAME="$1"; N="$2"
[ -z "$NAME" ] || [ -z "$N" ] && { echo "Usage: sh $0 name number"; exit 1; }
umask 077; mkdir -p /etc/wireguard/peers; cd /etc/wireguard/peers || exit 1

wg genkey > "$NAME.key"; wg pubkey < "$NAME.key" > "$NAME.pub"; wg genpsk > "$NAME.psk"

SID=$(uci add network wireguard_wg0)
uci set network.$SID.description="$NAME"
uci set network.$SID.public_key="$(cat "$NAME.pub")"
uci set network.$SID.preshared_key="$(cat "$NAME.psk")"
uci add_list network.$SID.allowed_ips="10.10.0.$N/32"
uci commit network

printf '%s\n' \
  '[Interface]' \
  "PrivateKey = $(cat "$NAME.key")" \
  "Address = 10.10.0.$N/32" \
  'DNS = 10.10.0.1' \
  '' \
  '[Peer]' \
  "PublicKey = $(cat /etc/wireguard/server.pub)" \
  "PresharedKey = $(cat "$NAME.psk")" \
  "Endpoint = $ENDPOINT:51820" \
  'AllowedIPs = 0.0.0.0/0, ::/0' \
  'PersistentKeepalive = 25' > "$NAME.conf"

service network reload
qrencode -t ansiutf8 < "$NAME.conf"
echo "Scan the QR code, then run: rm /etc/wireguard/peers/$NAME.key /etc/wireguard/peers/$NAME.conf"
