<?php
// Router for `php -S` while Snipe-IT isn't running: every path gets the page that says why,
// with 200, so Railway's health check passes and the service doesn't restart in a loop.
header('Cache-Control: no-store');
if (parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) === '/healthz') {
    header('Content-Type: text/plain');
    echo "ok\n";
    return true;
}
header('Content-Type: text/html; charset=utf-8');
readfile('/tmp/railway-notice/index.html');
return true;
