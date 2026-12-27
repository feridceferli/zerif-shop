#!/usr/bin/env bash
# One-time setup for the already-installed Zerif shop. Does not reinstall Apache.
set -euo pipefail
[[ $EUID == 0 ]] || { echo 'Run: sudo bash deploy/install-autoupdate.sh'; exit 1; }
[[ -f /etc/zerif-shop/managed && -f /srv/zerif-shop/public/index.php && -s /var/lib/zerif-data/shop.sqlite ]] || {
    echo 'The existing Debian shop installation was not found.'; exit 1;
}
for cmd in git python3 rsync sqlite3 php curl flock runuser systemctl; do
    command -v "$cmd" >/dev/null || { echo "Missing command: $cmd"; exit 1; }
done
install -d -m 0700 /var/lib/zerif-autoupdate /var/lib/zerif-autoupdate/backups
install -d -m 0755 /usr/local/sbin

# The updater is installed locally once, never downloaded or executed as root
# by later automated deployments. Only application assets are fetched.
cat > /usr/local/sbin/zerif-autoupdate <<'UPDATER'
#!/usr/bin/env bash
set -euo pipefail
umask 077
BASE=/srv/zerif-shop
WEB="$BASE/public"
DATA=/var/lib/zerif-data
STATE=/var/lib/zerif-autoupdate
GIT="$STATE/repository.git"
REMOTE=https://github.com/feridceferli/zerif-shop.git
HOST=xn--zerif-dnya-geb.com
[[ -d "$WEB" && ! -L "$WEB" && -s "$DATA/shop.sqlite" ]] || { echo 'Existing shop missing; no deployment.'; exit 1; }
[[ -f /etc/zerif-shop/managed ]] || exit 1
exec 9>"$STATE/update.lock"
flock -n 9 || { echo 'Another update is running.'; exit 0; }

if [[ ! -d "$GIT" ]]; then
    git init --bare --quiet "$GIT"
fi
# A new revision is downloaded over HTTPS from the public, fixed repository.
# Never run its installer, Git hooks, or application code with root privileges.
export GIT_TERMINAL_PROMPT=0
git --git-dir="$GIT" -c core.hooksPath=/dev/null -c gc.auto=0 fetch --quiet --no-tags --depth=1 "$REMOTE" '+refs/heads/main:refs/heads/main'
revision=$(git --git-dir="$GIT" rev-parse refs/heads/main)
tree=$(git --git-dir="$GIT" rev-parse "$revision:zerif-shop")
[[ "$revision" =~ ^[0-9a-f]{40}$ && "$tree" =~ ^[0-9a-f]{40}$ ]] || exit 1
if [[ -f "$STATE/deployed-tree" ]] && [[ $(cat "$STATE/deployed-tree") == "$tree" ]]; then
    echo "Already current: ${revision:0:12}"; exit 0
fi
if [[ -f "$STATE/failed-tree" ]] && [[ $(cat "$STATE/failed-tree") == "$tree" ]]; then
    echo "Skipped previously rejected revision ${revision:0:12}; waiting for a new version."; exit 0
fi
if ! systemctl is-active --quiet apache2; then
    echo 'Apache is not running; will retry at the next scheduled check.'; exit 1
fi

stage=$(mktemp -d "$BASE/.autodeploy-XXXXXXXX")
dbstage=
swapped=0
swap_dirs() {
    # Linux renameat2 atomically exchanges two directories on the same filesystem.
    # No interval with a missing DocumentRoot, and no change to Apache config.
    python3 - "$WEB" "$stage/new" <<'PY'
import ctypes, os, sys
libc = ctypes.CDLL(None, use_errno=True)
fn = libc.renameat2
fn.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
fn.restype = ctypes.c_int
if fn(-100, os.fsencode(sys.argv[1]), -100, os.fsencode(sys.argv[2]), 2):
    err = ctypes.get_errno()
    raise OSError(err, os.strerror(err))
PY
}
cleanup() {
    rc=$?
    trap - EXIT
    if [[ $swapped == 1 ]]; then
        if swap_dirs; then echo 'Old site files restored.'; else
            echo "Rollback failed; previous files are preserved at $stage/new."
            exit 1
        fi
    fi
    if [[ -n "$dbstage" ]]; then rm -rf -- "$dbstage"; fi
    rm -rf -- "$stage"
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Only ordinary tracked files from the application subtree are allowed.
# Refuse symlinks and submodules before extracting into a root-owned directory.
git --git-dir="$GIT" ls-tree -r -z "$tree" > "$stage/tree"
if ! python3 - "$stage/tree" <<'PY'
import pathlib, sys
for record in pathlib.Path(sys.argv[1]).read_bytes().split(b'\0'):
    if not record:
        continue
    info, path = record.split(b'\t', 1)
    mode, kind, _ = info.split()
    if mode not in (b'100644', b'100755') or kind != b'blob':
        raise SystemExit("Unsupported symlink or submodule in shop tree")
    if any(p in (b'', b'.', b'..', b'.git') for p in path.split(b'/')):
        raise SystemExit("Unsafe path in shop tree")
PY
then
    printf '%s\n' "$tree" > "$STATE/failed-tree"
    exit 1
fi
git --git-dir="$GIT" archive "$revision" zerif-shop | tar --no-same-owner --no-same-permissions -xf - -C "$stage"
src="$stage/zerif-shop"
[[ -f "$src/index.php" && -f "$src/includes/db.php" && -d "$src/uploads" ]] || {
    echo 'Invalid shop source tree.'; printf '%s\n' "$tree" > "$STATE/failed-tree"; exit 1;
}
mkdir -m 0755 "$stage/new"
rsync -a --chown=root:root --chmod=D755,F644 --exclude='/data/' --exclude='/uploads/' "$src/" "$stage/new/"
# Do not execute the remote app in root context: PHP -n -l only checks syntax.
if ! find "$stage/new" -type f -name '*.php' -print0 | xargs -0 -r -n 1 php -n -l > "$stage/lint.log" 2>&1; then
    cat "$stage/lint.log"
    echo 'Syntax error: existing site unchanged.'
    printf '%s\n' "$tree" > "$STATE/failed-tree"
    exit 1
fi

# If the currently served files already match, mark the tree and avoid a needless swap.
# New source-controlled uploads are still copied without overwriting customer/admin uploads.
if diff -qr "$WEB" "$stage/new" >/dev/null 2>&1; then
    rsync -a --ignore-existing --chown=www-data:www-data --chmod=D750,F640 "$src/uploads/" "$DATA/uploads/"
    printf '%s\n' "$tree" > "$STATE/deployed-tree"
    echo "Existing site already matches GitHub ${revision:0:12}."
    exit 0
fi

# Make a transaction-consistent backup while the website remains online.
# SQLite is run as the existing web user, to preserve WAL/SHM ownership.
dbstage=$(mktemp -d "$DATA/.autoupdate-db-XXXXXXXX")
chown www-data:www-data "$dbstage"
runuser -u www-data -- sqlite3 -cmd '.timeout 15000' "$DATA/shop.sqlite" ".backup $dbstage/shop.sqlite"
[[ -s "$dbstage/shop.sqlite" && ! -L "$dbstage/shop.sqlite" ]] || { echo 'Database backup failed; no deployment.'; exit 1; }
backup="$STATE/backups/pre-$(date -u +%Y%m%dT%H%M%SZ)-${revision:0:12}.sqlite"
install -m 0600 "$dbstage/shop.sqlite" "$backup"
[[ $(sqlite3 -readonly "$backup" 'PRAGMA quick_check;') == ok ]] || { echo 'Backup integrity check failed; no deployment.'; exit 1; }
rm -rf -- "$dbstage"
dbstage=

# Copy missing assets only: never delete or overwrite existing uploaded images.
rsync -a --ignore-existing --chown=www-data:www-data --chmod=D750,F640 "$src/uploads/" "$DATA/uploads/"
echo "Deploying main ${revision:0:12}; backup saved."
# The parent stage is private, but the exchanged public directory itself is 0755.
swap_dirs
swapped=1
health() {
    local status
    status=$(curl --noproxy '*' -sS --max-time 120 -H "Host: $HOST" -o "$stage/health.html" -w '%{http_code}' http://127.0.0.1:8081/) || return 1
    [[ "$status" == 200 ]] && grep -qi '<!doctype html' "$stage/health.html"
}
if ! health; then
    sleep 3
    if ! health; then
        echo 'Health check failed. Restoring old site files; database backup retained.'
        printf '%s\n' "$tree" > "$STATE/failed-tree"
        exit 1
    fi
fi

# Successful deployment. Keep the previous code version and the seven latest
# pre-deployment database backups. Never automatically restore a live database.
swapped=0
previous="$BASE/.autoupdate-previous"
rm -rf -- "$previous"
mv -- "$stage/new" "$previous"
chmod 0700 "$previous"
printf '%s\n' "$tree" > "$STATE/deployed-tree.tmp"
mv -f "$STATE/deployed-tree.tmp" "$STATE/deployed-tree"
rm -f "$STATE/failed-tree"
shopt -s nullglob
backups=("$STATE"/backups/pre-*.sqlite)
while (( ${#backups[@]} > 7 )); do
    rm -f -- "${backups[0]}"
    backups=("${backups[@]:1}")
done
echo "Successfully deployed ${revision:0:12}."
UPDATER
chmod 0755 /usr/local/sbin/zerif-autoupdate
chown root:root /usr/local/sbin/zerif-autoupdate
bash -n /usr/local/sbin/zerif-autoupdate

cat > /etc/systemd/system/zerif-autoupdate.service <<'UNIT'
[Unit]
Description=Update Zerif Dunya storefront from GitHub main
Wants=network-online.target
After=network-online.target apache2.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/zerif-autoupdate
TimeoutStartSec=6min
Nice=10
IOSchedulingClass=idle
UMask=0077
UNIT

cat > /etc/systemd/system/zerif-autoupdate.timer <<'UNIT'
[Unit]
Description=Check Zerif Dunya updates every five minutes

[Timer]
OnBootSec=2min
OnUnitInactiveSec=5min
AccuracySec=15s
Unit=zerif-autoupdate.service

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable --now zerif-autoupdate.timer
systemctl start --no-block zerif-autoupdate.service
systemctl is-enabled zerif-autoupdate.timer
systemctl is-active zerif-autoupdate.timer
echo 'Automatic updater enabled for GitHub main. The first check runs in the background.'
echo 'Check log: journalctl -u zerif-autoupdate.service -n 30 --no-pager'
