<?php
// Runs before each PHP request on plans under 2 GB (see the entrypoint). Resizing a phone
// photo takes over 100 MB for a second, so several at once would run a small plan out of
// memory and one of them would be killed. Requests with a large body take turns instead;
// everything else passes straight through. PHP releases the lock when the request ends.
(static function (): void {
    if ((int) ($_SERVER['CONTENT_LENGTH'] ?? 0) < 300000) {
        return;
    }
    // Receive the whole body first, so a slow connection never holds up the others.
    if ($in = fopen('php://input', 'r')) {
        while (!feof($in) && fread($in, 65536) !== false);
        fclose($in);
    }
    if ($lock = @fopen('/tmp/railway-uploads.lock', 'c')) {
        flock($lock, LOCK_EX);
        $GLOBALS['__railway_upload_lock'] = $lock;
    }
})();
