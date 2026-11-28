#!/bin/sh
set -eu
PORT="${PORT:-10000}"
case "$PORT" in *[!0-9]*|'') echo "Invalid PORT" >&2; exit 1;; esac
mkdir -p /var/lib/zerif-data/uploads
if [ ! -f /var/lib/zerif-data/uploads/demo/bordo.jpg ]; then
  cp -a /var/www/html/uploads/. /var/lib/zerif-data/uploads/
fi
if [ -L /var/www/html/uploads ]; then rm /var/www/html/uploads; else rm -rf /var/www/html/uploads; fi
ln -s /var/lib/zerif-data/uploads /var/www/html/uploads
chown -R www-data:www-data /var/lib/zerif-data
cat > /etc/apache2/ports.conf <<EOF
Listen ${PORT}
EOF
cat > /etc/apache2/sites-available/000-default.conf <<EOF
<VirtualHost *:${PORT}>
  DocumentRoot /var/www/html
  <Directory /var/www/html>
    AllowOverride None
    Require all granted
    DirectoryIndex index.php
    Options -Indexes
  </Directory>
  ErrorLog /proc/self/fd/2
  CustomLog /proc/self/fd/1 combined
</VirtualHost>
EOF
php <<'PHP' &
<?php
$token = trim((string)getenv('TELEGRAM_BOT_TOKEN'));
$chat = trim((string)getenv('TELEGRAM_CHAT_ID'));
if ($token === '' || $chat === '') {
    echo "Zerif Telegram check: missing configuration\n";
    exit;
}
$context = stream_context_create(['http' => ['timeout' => 4, 'ignore_errors' => true]]);
$base = 'https://api.telegram.org/bot' . $token . '/';
$bot = json_decode((string)@file_get_contents($base . 'getMe', false, $context), true);
$group = json_decode((string)@file_get_contents($base . 'getChat?' . http_build_query(['chat_id' => $chat]), false, $context), true);
$username = preg_replace('/[^a-zA-Z0-9_]/', '', (string)($bot['result']['username'] ?? ''));
echo 'Zerif Telegram check: bot=' . ($username ?: 'unavailable')
    . ' chat=' . (!empty($group['ok']) ? 'visible' : (int)($group['error_code'] ?? 0)) . "\n";
PHP
exec apache2-foreground
