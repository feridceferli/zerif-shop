#!/usr/bin/env bash
# Run only after the public HTTPS Cloudflare route is verified.
set -euo pipefail
[[ $EUID == 0 ]] || { echo 'Run: sudo bash deploy/configure-chat-debian.sh'; exit 1; }
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CONF=/etc/zerif-shop
WEB=/srv/zerif-shop/public
HOST=xn--zerif-dnya-geb.com
[[ -f "$CONF/managed" && -f "$WEB/index.php" ]] || { echo 'Install the shop first.'; exit 1; }
# Verify the HTTPS hostname really serves this Debian origin, not the old Render app.
probe=$(php -r 'echo bin2hex(random_bytes(16));')
file="$WEB/zerif-check-$probe.txt"
trap 'rm -f "$file"' EXIT
printf '%s' "$probe" > "$file"
chmod 0644 "$file"
[[ $(curl -fsS --max-time 20 "https://$HOST/zerif-check-$probe.txt") == "$probe" ]] || { echo 'Public HTTPS does not reach this server. Check Cloudflare route first.'; exit 1; }
rm -f "$file"
trap - EXIT
echo 'Use only the separate Zerif SHOP support bot, never the SMS PANEL bot.'
read -r -s -p 'Shop Telegram bot token: ' TELEGRAM_BOT_TOKEN; echo
read -r -p 'Shop Telegram chat ID: ' TELEGRAM_CHAT_ID
[[ "$TELEGRAM_BOT_TOKEN" =~ ^[0-9]+:[A-Za-z0-9_-]+$ && "$TELEGRAM_CHAT_ID" =~ ^-?[0-9]+$ ]] || { echo 'Invalid token or group ID format.'; exit 1; }
export TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID
export TELEGRAM_WEBHOOK_SECRET=$(php -r 'echo bin2hex(random_bytes(32));')
export SUPPORT_CHAT_WEBHOOK_URL="https://$HOST/telegram-chat-webhook.php"
umask 077
tmp=$(mktemp "$CONF/.telegram.XXXXXXXX")
trap 'rm -f "$tmp"' EXIT
printf 'SetEnv TELEGRAM_BOT_TOKEN "%s"\nSetEnv TELEGRAM_CHAT_ID "%s"\nSetEnv TELEGRAM_WEBHOOK_SECRET "%s"\nSetEnv SUPPORT_CHAT_WEBHOOK_URL "%s"\n' "$TELEGRAM_BOT_TOKEN" "$TELEGRAM_CHAT_ID" "$TELEGRAM_WEBHOOK_SECRET" "$SUPPORT_CHAT_WEBHOOK_URL" > "$tmp"
mv -f "$tmp" "$CONF/telegram.conf"
trap - EXIT
apache2ctl configtest
systemctl reload apache2
php "$REPO/docker/configure-chat-webhook.php"
unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID TELEGRAM_WEBHOOK_SECRET SUPPORT_CHAT_WEBHOOK_URL
echo 'Test a website chat message and a reply from Telegram.'
