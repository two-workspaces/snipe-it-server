# The official Snipe-IT image (Ubuntu, Apache with PHP 8.5, the Laravel scheduler under
# supervisord), pinned to a release. The wrapper adds what Railway needs: the database
# migrated and the administrator created before Apache opens, so the /setup wizard is never
# offered to a visitor; Apache behind Railway's TLS edge and sized from the plan's memory;
# and a page that says what to fix instead of a crash loop.
FROM snipe/snipe-it:v8.8.6

COPY railway/apache.conf /etc/apache2/conf-enabled/zz-railway.conf
COPY railway/php.ini /etc/php/8.5/apache2/conf.d/99-railway.ini
COPY railway/db.php railway/bootstrap.php railway/notice.php railway/upload-queue.php /usr/local/share/railway/
COPY --chmod=0755 railway/railway-notice railway/railway-scheduler /usr/local/bin/
COPY --chmod=0755 railway-entrypoint.sh /usr/local/bin/railway-entrypoint

# The image's startup script migrates without checking the result and then starts
# supervisord. The wrapper runs the script's other steps and does those two itself, so the
# build stops if a new version changes either line. The scheduler loop is upstream's minus
# the "No scheduled commands" line it logs every minute.
RUN set -eux; \
	a2enmod remoteip headers >/dev/null; \
	grep -qx 'php artisan migrate --force' /startup.sh; \
	tail -n 1 /startup.sh | grep -qx 'exec supervisord -c /supervisord.conf'; \
	sed -e '/^php artisan migrate --force$/d' -e '/^exec supervisord /d' /startup.sh >/usr/local/share/railway/image-startup.sh; \
	grep -q '^command=/bin/bash -c .*artisan schedule:run' /supervisord.conf; \
	sed -i 's#^command=/bin/bash -c .*artisan schedule:run.*#command=/usr/local/bin/railway-scheduler#' /supervisord.conf; \
	grep -q 'access.log combined$' /etc/apache2/sites-enabled/000-default.conf; \
	sed -i 's/access.log combined$/access.log combined env=!healthcheck/' /etc/apache2/sites-enabled/000-default.conf; \
	for f in access other_vhosts_access; do ln -sf /dev/stdout /var/log/apache2/$f.log; done; \
	ln -sf /dev/stderr /var/log/apache2/error.log; \
	echo ok >/usr/local/share/railway/healthz

ENTRYPOINT ["railway-entrypoint"]
CMD []
