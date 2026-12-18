#!/bin/bash
# Railway entrypoint for Snipe-IT: checks the variables, the volume and the database, runs
# the image's own startup steps, then installs (or migrates) the database and creates the
# administrator before Apache opens, so no visitor ever meets the /setup wizard. Anything
# that would crash-loop shows a page saying what to fix instead, and the deploy stays up.
set -uo pipefail
log() { echo "railway: $*"; }
notice() { stop_placeholder; exec railway-notice "$@"; }
# Values shown on the page are escaped for HTML.
esc() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
# The app's own user, the one Apache's workers and the scheduler run as.
as_app() { setpriv --reuid=docker --regid=staff --clear-groups env HOME=/home/docker "$@"; }

placeholder=
stop_placeholder() {
	if [ -n "$placeholder" ]; then
		kill "$placeholder" 2>/dev/null
		wait "$placeholder" 2>/dev/null
		placeholder=
		# The placeholder must have let go of the port before the next server binds it.
		sleep 1
	fi
}
# placeholder TITLE BODY: a page that reloads itself, served while this script works.
placeholder() {
	stop_placeholder
	NOTICE_FOOTER="This page reloads itself." railway-notice "$1" "$2<script>setTimeout(()=>location.reload(),15000)</script>" >/dev/null &
	placeholder=$!
}
# Railway stops the old container with SIGTERM, also while it is still installing.
trap 'stop_placeholder; log "stopped"; exit 0' TERM INT

app=/var/www/html
data=/var/lib/snipeit

case "${PORT:-}" in
'' | *[!0-9]*) export PORT=8080 ;;
esac
export APACHE_HTTP_PORT=$PORT

mem=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo max)
floor=${SNIPEIT_MEMORY_FLOOR:-450000000}
if [ "$mem" != max ] && [ "$mem" -lt "$floor" ]; then
	notice "Snipe-IT needs more memory" "This service may use $((mem / 1000000)) MB, and Snipe-IT needs at least $((floor / 1000000)) MB: its pages, photo uploads and backups would be killed half-way. Raise the service's memory limit to 0.5 GB or more (Settings, Resource limits) and redeploy. (<code>SNIPEIT_MEMORY_FLOOR</code> changes this check.)"
fi

if [ -n "${RAILWAY_ENVIRONMENT:-}" ] && [ "${VOLUME_CHECK:-true}" != false ] \
	&& ! awk -v d="$data" '$2 == d { found = 1 } END { exit !found }' /proc/self/mounts; then
	notice "Attach a volume at $data" "Snipe-IT keeps asset photos, uploaded files, signed acceptances, backups and the API's signing keys in <code>$data</code>, and this service has no volume there, so they would be lost at the next redeploy. Right-click the service on the Railway canvas, choose <b>Attach volume</b>, set the mount path to <code>$data</code>, and redeploy. (<code>VOLUME_CHECK=false</code> skips this check.)"
fi

# Every link, redirect and image address is built from APP_URL, and Snipe-IT refuses
# requests for any other host name.
url=${APP_URL:-}
url=${url%/}
if ! [[ $url =~ ^https://[A-Za-z0-9.-]+\.[A-Za-z0-9-]+$ ]]; then
	notice "Fix APP_URL" "The service variable <b>APP_URL</b> (<code>$(esc "${APP_URL:-}")</code>) must be the site's public HTTPS address, like <code>https://assets.example.com</code>. The template sets it to <code>https://\${{RAILWAY_PUBLIC_DOMAIN}}</code>; for a custom domain, enter that domain instead. Set it and redeploy."
fi
export APP_URL=$url

# APP_KEY encrypts custom fields, LDAP and other stored passwords, and two-factor secrets.
if ! php -r '$k = getenv("APP_KEY"); exit(str_starts_with($k, "base64:") && strlen((string) base64_decode(substr($k, 7), true)) === 32 ? 0 : 1);'; then
	notice "Fix APP_KEY" "The service variable <b>APP_KEY</b> is missing or isn't a Laravel key: the text <code>base64:</code> followed by 32 random bytes in base64 (44 characters). Snipe-IT encrypts stored passwords, two-factor secrets and encrypted custom fields with it. If this site already has data, put its old key back; a new site can use one from <code>echo base64:\$(openssl rand -base64 32)</code>. Set it and redeploy."
fi
fingerprint=$(printf 'snipe-it:%s' "$APP_KEY" | sha256sum | cut -c1-32)
if [ -s "$data/.app-key-fingerprint" ] && [ "$(cat "$data/.app-key-fingerprint")" != "$fingerprint" ] \
	&& [ "${APP_KEY_CHANGED:-}" != true ]; then
	notice "APP_KEY has changed" "The service variable <b>APP_KEY</b> is not the key this site was installed with. With another key, encrypted custom fields, the LDAP and other stored passwords, and two-factor sign-in can't be read any more. Put the old key back and redeploy. If the change is meant (you rotated the key with <code>artisan snipeit:rotate-key</code>, or restored another site's backup), set <code>APP_KEY_CHANGED</code> to <code>true</code>, redeploy once, then remove it."
fi

for v in DB_HOST DB_DATABASE DB_USERNAME DB_PASSWORD; do
	if [ -z "${!v:-}" ]; then
		notice "Connect the database" "The service variable <b>$v</b> is empty. The template wires <code>DB_HOST</code>, <code>DB_DATABASE</code>, <code>DB_USERNAME</code> and <code>DB_PASSWORD</code> to its MariaDB service (<code>\${{MariaDB.MARIADB_PASSWORD}}</code> and so on). Set them back and redeploy."
	fi
done
export DB_PORT=${DB_PORT:-3306}
if ! [[ $DB_PORT =~ ^[0-9]{1,5}$ ]]; then
	notice "Fix DB_PORT" "The service variable <b>DB_PORT</b> (<code>$(esc "$DB_PORT")</code>) is not a port number. Leave it at 3306 for the bundled MariaDB and redeploy."
fi

# PHP stops on an unknown time zone before it can show anything.
export APP_TIMEZONE=${APP_TIMEZONE:-UTC}
if ! php -r 'exit(in_array(getenv("APP_TIMEZONE"), timezone_identifiers_list(DateTimeZone::ALL_WITH_BC), true) ? 0 : 1);'; then
	notice "Fix APP_TIMEZONE" "The service variable <b>APP_TIMEZONE</b> (<code>$(esc "$APP_TIMEZONE")</code>) is not a time zone name. Use one like <code>UTC</code>, <code>Europe/Berlin</code> or <code>America/New_York</code> and redeploy."
fi
export APP_LOCALE=${APP_LOCALE:-en-US}
if ! [ -d "$app/resources/lang/$(basename -- "$APP_LOCALE")" ]; then
	notice "Fix APP_LOCALE" "The service variable <b>APP_LOCALE</b> (<code>$(esc "$APP_LOCALE")</code>) is not a language Snipe-IT has. Use a code like <code>en-US</code>, <code>en-GB</code>, <code>de-DE</code> or <code>fr-FR</code> and redeploy."
fi
if ! [[ ${PHP_UPLOAD_LIMIT:=100} =~ ^[1-9][0-9]{0,4}$ ]]; then
	notice "Fix PHP_UPLOAD_LIMIT" "The service variable <b>PHP_UPLOAD_LIMIT</b> (<code>$(esc "$PHP_UPLOAD_LIMIT")</code>) must be a number of megabytes, like <code>100</code>. Set it and redeploy."
fi
export PHP_UPLOAD_LIMIT

# Cookies only over HTTPS, sign-ins that outlive a redeploy, and errors in the deploy logs.
export APP_ENV=${APP_ENV:-production} SECURE_COOKIES=${SECURE_COOKIES:-true}
export SESSION_PATH=${SESSION_PATH:-$data/sessions} LOG_CHANNEL=${LOG_CHANNEL:-stderr}
mkdir -p "$data/sessions"
chown docker:staff "$data/sessions"
chmod 700 "$data/sessions"

# On a fresh deploy MariaDB may still be initializing: show a page meanwhile. Credentials
# the server refuses get a page that stays until the variables are fixed.
for i in $(seq 100000); do
	out=$(php /usr/local/share/railway/db.php check 2>&1)
	rc=$?
	[ $rc = 0 ] && break
	if [ $rc = 2 ]; then
		notice "The database refused the credentials" "MariaDB at <code>$(esc "$DB_HOST")</code> answered: <code>$(esc "$out")</code>. Check <b>DB_USERNAME</b>, <b>DB_PASSWORD</b> and <b>DB_DATABASE</b> against the MariaDB service's variables (the template wires them as <code>\${{MariaDB.MARIADB_PASSWORD}}</code> and so on), then redeploy."
	fi
	if [ "$i" = 1 ] || [ $((i % 20)) = 0 ]; then log "waiting for the database at $DB_HOST: $out"; fi
	if [ -z "$placeholder" ] && [ "$i" -ge 3 ]; then
		placeholder "Waiting for the database" "Snipe-IT is waiting for MariaDB at <code>$(esc "$DB_HOST")</code> (<code>$(esc "$out")</code>). On a first deploy this takes a minute; if it lasts, check that the MariaDB service is running."
	fi
	if [ "$i" -lt 60 ]; then sleep 5; else sleep 30; fi
done

read -r state marked <<<"$out"

# An install that was begun here and never finished: a redeploy or a restart cut it short.
# The migrations can't carry on from a half-made database (they stop at the first table
# that already exists), so the tables are dropped and the install starts over. The
# administrator is created last, so nobody can have signed in yet; db.php checks that again
# and drops nothing from a database with users, assets or other records. The same state
# without the marker was not begun here, so it is left alone unless the owner asks.
reset_unfinished() {
	if ! dropped=$(php /usr/local/share/railway/db.php reset 2>&1); then
		notice "The unfinished install was not cleared" "The database <code>$(esc "$DB_DATABASE")</code> holds a Snipe-IT install that never finished, but nothing was deleted because $(esc "$dropped"). If none of it is needed, empty the database yourself and redeploy."
	fi
	log "an earlier install did not finish: dropped its $dropped tables to start over"
	state=empty
}
if [ "$state" = unfinished ]; then
	if [ "$marked" != marked ] && [ "${SNIPEIT_RESET_UNFINISHED_INSTALL:-}" != true ]; then
		notice "The database holds an unfinished install" "The database <code>$(esc "$DB_DATABASE")</code> has tables in it but no finished Snipe-IT install (no users or no settings), and this service did not begin one there, so it was left as it is. If it is a first install that was cut short, set the service variable <b>SNIPEIT_RESET_UNFINISHED_INSTALL</b> to <code>true</code> and redeploy: every table in that database is deleted and Snipe-IT installs again. Remove the variable afterwards."
	fi
	reset_unfinished
fi

if [ "$state" = empty ]; then
	# These three replace the setup wizard, which would give the site to the first visitor.
	if [ "$(printf '%s' "${ADMIN_PASSWORD:-}" | wc -m)" -lt 12 ]; then
		notice "Set ADMIN_PASSWORD" "The service variable <b>ADMIN_PASSWORD</b> is empty or shorter than 12 characters. It becomes the password of the first administrator when Snipe-IT installs. Set a long one (the template generates one) and redeploy."
	fi
	if ! [[ ${ADMIN_USERNAME:-} =~ ^[A-Za-z0-9._@-]{2,64}$ ]]; then
		notice "Fix ADMIN_USERNAME" "The service variable <b>ADMIN_USERNAME</b> (<code>$(esc "${ADMIN_USERNAME:-}")</code>) must be 2 to 64 letters, digits, dots, dashes or underscores. Set it and redeploy."
	fi
	if ! php -r 'exit(filter_var(getenv("ADMIN_EMAIL"), FILTER_VALIDATE_EMAIL) ? 0 : 1);'; then
		notice "Fix ADMIN_EMAIL" "The service variable <b>ADMIN_EMAIL</b> (<code>$(esc "${ADMIN_EMAIL:-}")</code>) must be an email address. Set it and redeploy."
	fi
	# Marks the database before the first table is made, so a later boot can tell an install
	# that was cut short from a database it must not touch.
	if [ "$marked" != marked ] && ! out=$(php /usr/local/share/railway/db.php begin 2>&1); then
		notice "The database could not be written to" "MariaDB at <code>$(esc "$DB_HOST")</code> answered: <code>$(esc "$out")</code>. The database user needs all rights on <code>$(esc "$DB_DATABASE")</code>. Fix that and redeploy."
	fi
	marked=marked
	log "first boot: installing Snipe-IT into an empty database"
	placeholder "Installing Snipe-IT" "Snipe-IT is creating its database. On a first deploy this takes a minute or two."
else
	placeholder "Starting Snipe-IT" "Snipe-IT is checking its database after a deploy. This takes a few seconds, or a minute after an update."
fi

# The image's own startup steps: folders on the volume and their owners, upload and header
# limits, Apache's port, the cached configuration.
startup_log=/tmp/image-startup.log
if ! (cd "$app" && bash /usr/local/share/railway/image-startup.sh) >"$startup_log" 2>&1; then
	cat "$startup_log"
	notice "Snipe-IT could not be prepared" "The image's startup script stopped: <code>$(esc "$(tail -n 3 "$startup_log")")</code>. The deploy logs have the details. Fix the cause and redeploy."
fi
grep -v -E '^\s*$|^(Module|Site|Conf) |^To activate|systemctl' "$startup_log"
chown -R docker:root "$app/bootstrap/cache" "$app/storage/logs" "$app/storage/framework"

# run LABEL COMMAND...: one install step as the app's user, with its output kept for the page.
# In the background, so that SIGTERM is handled at once instead of after the step.
step_log=/tmp/install.log
run() {
	(cd "$app" && exec setpriv --reuid=docker --regid=staff --clear-groups env HOME=/home/docker "$@") >"$step_log" 2>&1 &
	wait $!
}
if ! run php artisan migrate --force; then
	tail -n 60 "$step_log"
	notice "The database could not be migrated" "Snipe-IT's database migrations stopped: <code>$(esc "$(grep -v '^\s*$' "$step_log" | grep -iE 'SQLSTATE|exception|error|fail' | head -n 3 | cut -c1-600)")</code>. The deploy logs have the details. Fix the cause and redeploy."
fi
log "database migrations: $(grep -cE ' DONE$' "$step_log") run"
for what in keys admin; do
	if ! run php /usr/local/share/railway/bootstrap.php "$what"; then
		cat "$step_log"
		notice "Snipe-IT could not be installed" "The install stopped while creating the $([ "$what" = keys ] && echo "API keys" || echo "administrator"): <code>$(esc "$(grep -v '^\s*$' "$step_log" | head -n 3 | cut -c1-600)")</code>. The deploy logs have the details. Fix the cause and redeploy."
	fi
	[ -s "$step_log" ] && sed 's/^/railway: /' "$step_log"
done
# The install finished: from here on the database is a site and is never cleared.
if [ "$marked" = marked ] && ! out=$(php /usr/local/share/railway/db.php finish 2>&1); then
	notice "Snipe-IT could not be installed" "Snipe-IT installed, but the database refused the last step: <code>$(esc "$out")</code>. Redeploy the service."
fi
printf '%s\n' "$fingerprint" >"$data/.app-key-fingerprint"

# Prefork runs one process per concurrent request, so the count follows the plan's memory
# limit (Railway sets the cgroup limit to it), never the host's CPUs.
[ "$mem" = max ] && mem=$((8 << 30))
workers=$(((mem / 1048576 - 192) / 64))
workers=${SNIPEIT_APACHE_WORKERS:-$((workers < 3 ? 3 : workers > 48 ? 48 : workers))}
printf '<IfModule mpm_prefork_module>\n\tServerLimit %s\n\tMaxRequestWorkers %s\n\tStartServers 2\n\tMinSpareServers 1\n\tMaxSpareServers 3\n\tMaxConnectionsPerChild 500\n</IfModule>\n' "$workers" "$workers" \
	>/etc/apache2/conf-enabled/zz-workers.conf

# Photo uploads take turns on small plans.
if [ "$mem" -lt 2000000000 ]; then
	echo 'auto_prepend_file = /usr/local/share/railway/upload-queue.php' >/etc/php/8.5/apache2/conf.d/99-upload-queue.ini
fi

stop_placeholder
log "Snipe-IT is up at $APP_URL with up to $workers Apache workers"
cd "$app" && exec supervisord -c /supervisord.conf
