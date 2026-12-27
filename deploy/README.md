# Zərif Dünya — Debian server (2 GB RAM)

This is an additive deployment for the original PHP/SQLite site. The existing `ivasmss` bot on port 8080 and Cloudflare Tunnel are not modified. The shop is served on `127.0.0.1:8081` with a dedicated on-demand PHP-FPM pool, without changing any existing Apache listeners or sites. The domain is `zerif-dünya.com` (`xn--zerif-dnya-geb.com`).

## Before installation

The source repository is not a backup of the old SQLite database. If available, copy a consistent SQLite backup (e.g. produced via SQLite `.backup`) to `/var/lib/zerif-data/shop.sqlite`, and old uploaded images to `/var/lib/zerif-data/uploads/`. Do not copy a live SQLite file without its WAL data. Keep a separate private backup. The installer refuses to silently start a new database and asks for confirmation if one is absent. Fresh catalog records are initialized from the repository and the existing catalog sync logic; they may not match all previous admin edits. Do not remove the old Render service or its data until the migration is verified.

## Install

```bash
cd ~
git clone -b self-host-debian https://github.com/feridceferli/zerif-shop.git
cd zerif-shop
sudo bash deploy/install-debian.sh
```

Existing Apache configurations are preserved. The installer adds a separate listener and virtual host. It stops if port 8081 is occupied or Apache configuration validation fails. Set a strong admin password when prompted. Do not share passwords or bot tokens in screenshots. Use a separate terminal for these commands if needed.

```bash
systemctl is-active apache2
curl -sS -o /dev/null -w '%{http_code}\n' --max-time 180 http://127.0.0.1:8081/
```

The first catalog request may take longer than usual because the existing application synchronizes listings from external sources. Check `sudo tail -n 30 /var/log/apache2/zerif-shop-error.log` if it fails. Existing external catalog imports may populate incrementally.

## Cloudflare

Add only the `.com` domain to the same Cloudflare account if not already active there. Verify existing DNS records first, change only the `.com` nameservers at its registrar to the Cloudflare-assigned nameservers, then wait for activation. Preserve email and other unrelated records. In the existing `azesmspanel` tunnel add a Published application route with the subdomain empty, domain `zerif-dünya.com`, Path empty, service URL `http://127.0.0.1:8081`. If the apex already has a conflicting DNS record, replace only that record after confirming the new server is ready. Add `www` as a second published application if desired. Do not modify the `.org` route. Enable HTTPS redirects in the `.com` zone if needed, and verify the home page and admin login over HTTPS before advertising the new site.

## Telegram support chat

After the website is working over HTTPS, install the separate shop bot's Telegram webhook. It must not be the ivasmss bot. Obtain the shop's own token and chat ID privately from the previous configuration; revoke/replace exposed credentials before use.

```bash
cd ~/zerif-shop
sudo bash deploy/configure-chat-debian.sh
```

The helper verifies that the public hostname reaches this Debian server before registering the webhook. It stores the settings in a root-owned Apache configuration outside the website and repository. Test both directions of the chat after setup.

## Data and restart

SQLite is stored outside the public web directory at `/var/lib/zerif-data/shop.sqlite` and uploads at `/var/lib/zerif-data/uploads`. Apache starts at boot. Existing `cloudflared` must be active and enabled. Keep the computer powered on, connected, and prevent automatic suspend. Keep private regular SQLite `.backup` snapshots and upload copies on a separate drive. Do not delete the database for an update.

## Automatic website updates (optional, once)

For an already-working Debian deployment, install the updater:

```bash
cd ~/zerif-shop
git pull --ff-only
sudo bash deploy/install-autoupdate.sh
```

This enables the `zerif-autoupdate.timer` systemd timer, which checks the GitHub **main** branch roughly every five minutes, including after a reboot. It updates only the application files in the `zerif-shop/` subtree; the deployment installer, existing Apache/FPM/Cloudflare configuration, SMS bot, admin credentials, SQLite database and existing uploaded files are not overwritten. New upload assets are copied without replacing existing filenames. All changes to the deployed PHP/CSS/JS site should go to main; self-host-debian contains installation tooling.

On a changed application release, the updater validates PHP syntax, saves a consistent SQLite backup, exchanges the web directory atomically and checks the local home page. If that check fails, it restores the old code and waits for a new revision. It does not automatically roll back the live database (that could discard new orders); keep independent backups and review database migrations. The latest seven successful pre-deployment database snapshots are retained in `/var/lib/zerif-autoupdate/backups` (root-only), along with the previous code at `/srv/zerif-shop/.autoupdate-previous`. Avoid editing files directly in the deployed public directory, since GitHub main is authoritative.

Check status and recent logs:

```bash
systemctl is-active zerif-autoupdate.timer
sudo journalctl -u zerif-autoupdate.service -n 30 --no-pager
```

Temporarily disable automatic checks with `sudo systemctl disable --now zerif-autoupdate.timer`. This stops future automatic checks, not the site. A scheduled update already running may finish.
