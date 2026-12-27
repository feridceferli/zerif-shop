#!/usr/bin/env bash
# Install the existing Zerif shop, without Docker and without touching the SMS bot.
set -euo pipefail
if [[ $EUID != 0 ]]; then echo 'Run: sudo bash deploy/install-debian.sh'; exit 1; fi
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SRC="$REPO/zerif-shop"
WEB=/srv/zerif-shop/public
DATA=/var/lib/zerif-data
CONF=/etc/zerif-shop
SITE=/etc/apache2/sites-available/zerif-shop.conf
PORT=8081
HOST=xn--zerif-dnya-geb.com
[[ -f "$SRC/index.php" && -f "$SRC/includes/install.php" && -d "$SRC/uploads" ]] || { echo 'Shop source missing.'; exit 1; }
# Preserve existing Apache virtual hosts, listeners, MPM and PHP module settings.
LISTENER=/etc/apache2/conf-available/zerif-shop-listen.conf
if [[ ! -f "$CONF/managed" && ( -e "$SITE" || -e "$LISTENER" ) ]]; then
  echo 'A configuration named zerif-shop already exists. Review it before proceeding.'; exit 1
fi
if command -v apache2ctl >/dev/null && [[ -f /etc/apache2/apache2.conf ]]; then
  apache2ctl configtest
fi
if [[ ! -f "$CONF/managed" ]] && [[ -n $(ss -H -ltn 'sport = :8081') ]]; then
  echo 'Port 8081 is already in use. Stop here.'; exit 1
fi
if [[ ! -s "$DATA/shop.sqlite" ]]; then
  if [[ -e "$DATA/shop.sqlite" ]]; then echo 'Existing empty database: review before continuing.'; exit 1; fi
  echo 'No old database found. GitHub contains catalog code, not old orders/chat/admin data.'
  echo 'To restore old data, stop now and copy the verified SQLite backup and uploads first.'
  read -r -p 'Create a NEW database? Type YES to confirm: ' answer
  [[ "$answer" == YES ]] || { echo 'Cancelled without changes.'; exit 1; }
fi
install -d -m 0700 "$CONF"
touch "$CONF/managed"
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y apache2 php-fpm php-cli php-sqlite3 php-curl php-mbstring php-pgsql sqlite3 rsync curl
install -d -m 0755 /srv/zerif-shop "$WEB"
install -d -o www-data -g www-data -m 0750 "$DATA" "$DATA/uploads" "$DATA/sessions"
# Repository code is read-only to the HTTP user; never overwrite existing user uploads.
rsync -a --chown=root:root --chmod=D755,F644 --exclude='/data/' --exclude='/uploads/' "$SRC/" "$WEB/"
rsync -a --ignore-existing --chown=www-data:www-data --chmod=D750,F640 "$SRC/uploads/" "$DATA/uploads/"
chown -R www-data:www-data "$DATA/uploads"
chmod -R u+rwX,g+rX,o-rwx "$DATA/uploads"
# Data must live outside the public document root. Initialise atomically and never overwrite a backup.
if [[ ! -s "$DATA/shop.sqlite" ]]; then
  tmp=$(mktemp "$DATA/.init.XXXXXXXX")
  chown www-data:www-data "$tmp"
  trap 'rm -f "$tmp"' EXIT
  runuser -u www-data -- env DB_PATH="$tmp" UPLOAD_DIR="$DATA/uploads" php -r '
    require $argv[1]."/includes/functions.php";
    require_once $argv[1]."/includes/install.php";
    $pdo = new PDO("sqlite:".DB_PATH);
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    install_schema($pdo); seed_data($pdo);
  ' "$WEB"
  # Link only if the final path does not yet exist.
  ln "$tmp" "$DATA/shop.sqlite"
  rm -f "$tmp"
  trap - EXIT
fi
chown www-data:www-data "$DATA/shop.sqlite"
chmod 0600 "$DATA/shop.sqlite"
# Reject corrupt or incompatible input before enabling the site. Do not reset a real admin password.
[[ $(runuser -u www-data -- sqlite3 "$DATA/shop.sqlite" 'PRAGMA quick_check;') == ok ]] || { echo 'SQLite integrity check failed.'; exit 1; }
need_password=$(runuser -u www-data -- php -r '
  $db = new PDO("sqlite:".$argv[1]);
  $rows = $db->query("SELECT id,password_hash FROM admins")->fetchAll(PDO::FETCH_ASSOC);
  if (!$rows) throw new RuntimeException("No administrator found");
  foreach($rows as $a) if(password_verify("admin123",$a["password_hash"])) { echo "yes"; exit; }
  echo "no";
' "$DATA/shop.sqlite")
if [[ "$need_password" == yes ]]; then
  echo 'Choose a new administrator password (at least 12 characters). Nothing is displayed as you type.'
  read -r -s -p 'New password: ' pass; echo
  read -r -s -p 'Repeat: ' confirm; echo
  [[ ${#pass} -ge 12 && "$pass" == "$confirm" ]] || { echo 'Passwords differ or are too short; run installer again.'; exit 1; }
  printf '%s' "$pass" | runuser -u www-data -- php -r '
    $password=stream_get_contents(STDIN);
    $db=new PDO("sqlite:".$argv[1]);
    $db->setAttribute(PDO::ATTR_ERRMODE,PDO::ERRMODE_EXCEPTION);
    foreach($db->query("SELECT id,password_hash FROM admins")->fetchAll(PDO::FETCH_ASSOC) as $a) {
      if(password_verify("admin123",$a["password_hash"])) {
        $db->prepare("UPDATE admins SET password_hash=? WHERE id=?")->execute([password_hash($password,PASSWORD_DEFAULT),$a["id"]]);
      }
    }
  ' "$DATA/shop.sqlite"
  unset pass confirm
fi
# Apache reads this root-only include; never store Telegram secrets in the repo.
if [[ ! -f "$CONF/telegram.conf" ]]; then install -m 0600 /dev/null "$CONF/telegram.conf"; fi
PHP_VERSION=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
POOL_DIR="/etc/php/$PHP_VERSION/fpm/pool.d"
FPM_SERVICE="php$PHP_VERSION-fpm"
[[ -d "$POOL_DIR" && -x "/usr/sbin/php-fpm$PHP_VERSION" ]] || { echo 'Matching PHP-FPM installation not found.'; exit 1; }
# A dedicated on-demand pool avoids changing the existing Apache PHP/MPM stack.
cat > "$POOL_DIR/zerif-shop.conf" <<EOF
[zerif-shop]
user = www-data
group = www-data
listen = /run/php/zerif-shop.sock
listen.owner = www-data
listen.group = www-data
listen.mode = 0660
pm = ondemand
pm.max_children = 4
pm.process_idle_timeout = 15s
pm.max_requests = 300
security.limit_extensions = .php
clear_env = yes
php_admin_flag[session.cookie_secure] = on
php_admin_value[session.save_path] = $DATA/sessions
php_admin_value[memory_limit] = 128M
php_admin_value[max_execution_time] = 180
EOF
"/usr/sbin/php-fpm$PHP_VERSION" -t
systemctl enable --now "$FPM_SERVICE"
systemctl reload "$FPM_SERVICE"
# An older managed installation may already have the exact listener in ports.conf.
# Never replace ports.conf or disable another site.
if ! grep -Eq '^[[:space:]]*Listen[[:space:]]+127[.]0[.]0[.]1:8081[[:space:]]*$' /etc/apache2/ports.conf; then
  printf 'Listen 127.0.0.1:%s\n' "$PORT" > "$LISTENER"
fi
cat > "$SITE" <<EOF
<VirtualHost 127.0.0.1:$PORT>
    ServerName $HOST
    ServerAlias www.$HOST
    DocumentRoot $WEB
    DirectoryIndex index.php
    SetEnv DB_PATH $DATA/shop.sqlite
    SetEnv UPLOAD_DIR $DATA/uploads
    Include $CONF/telegram.conf
    ProxyTimeout 180
    <Directory $WEB>
        Options -Indexes -FollowSymLinks
        AllowOverride None
        Require all granted
        <FilesMatch "[.]php$">
            SetHandler "proxy:unix:/run/php/zerif-shop.sock|fcgi://localhost"
        </FilesMatch>
        <FilesMatch "^(config[.]php|composer[.](json|lock)|.*[.](sqlite|sqlite3|db|bak|log|ini)|[.].*)$">
            Require all denied
        </FilesMatch>
    </Directory>
    <Directory $WEB/includes>
        Require all denied
    </Directory>
    <Directory $WEB/data>
        Require all denied
    </Directory>
    Alias /uploads/ $DATA/uploads/
    <Directory $DATA/uploads>
        Options -Indexes -ExecCGI -FollowSymLinks
        AllowOverride None
        Require all denied
        <FilesMatch "(?i)^[^.][^/]*[.](jpg|jpeg|png|gif|webp|svg|avif)$">
            SetHandler None
            Require all granted
        </FilesMatch>
    </Directory>
    ErrorLog /var/log/apache2/zerif-shop-error.log
    CustomLog /var/log/apache2/zerif-shop-access.log combined
</VirtualHost>
EOF
# Only add this site's listener and proxy modules. Preserve existing sites and MPM.
a2enmod env alias proxy proxy_fcgi >/dev/null
site_was_enabled=0
listen_was_enabled=0
[[ ! -e /etc/apache2/sites-enabled/zerif-shop.conf ]] || site_was_enabled=1
[[ ! -e /etc/apache2/conf-enabled/zerif-shop-listen.conf ]] || listen_was_enabled=1
if [[ -f "$LISTENER" ]]; then a2enconf zerif-shop-listen >/dev/null; fi
a2ensite zerif-shop >/dev/null
if ! apache2ctl configtest; then
  if [[ $site_was_enabled == 0 ]]; then a2dissite zerif-shop >/dev/null; fi
  if [[ $listen_was_enabled == 0 && -f "$LISTENER" ]]; then a2disconf zerif-shop-listen >/dev/null; fi
  echo 'Apache configuration did not pass; existing running sites were not reloaded.'; exit 1
fi
systemctl enable apache2
if systemctl is-active --quiet apache2; then
  systemctl reload apache2
else
  systemctl start apache2
fi
systemctl is-active apache2
printf '\nLocal URL: http://127.0.0.1:8081/\nDatabase: %s/shop.sqlite\n' "$DATA"
echo 'Use this local port for the existing Cloudflare tunnel; do not change the SMS route on 8080.'
echo 'Telegram chat still requires credentials and webhook setup after HTTPS is working.'
