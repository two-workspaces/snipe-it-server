<?php
// The steps of Snipe-IT's /setup wizard, from the command line and as the app's own user,
// before Apache opens.
//   php bootstrap.php keys  -> the API's signing keys (on the volume) and the client behind
//                              personal access tokens, when they are missing
//   php bootstrap.php admin -> the first administrator and the site settings, in one
//                              transaction; does nothing once there is a user
use App\Models\Setting;
use App\Models\User;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Laravel\Passport\ClientRepository;
use Laravel\Passport\Passport;

if (PHP_SAPI !== 'cli') {
    exit(1);
}
chdir('/var/www/html');
require '/var/www/html/vendor/autoload.php';
$app = require '/var/www/html/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

function fail(string $message): never
{
    fwrite(STDERR, $message . "\n");
    exit(1);
}

if (($argv[1] ?? '') === 'keys') {
    if (!config('passport.private_key')) {
        $private = @file_get_contents(Passport::keyPath('oauth-private.key'));
        $public = @file_get_contents(Passport::keyPath('oauth-public.key'));
        // Also true for a key file that an interrupted first boot left half-written.
        if (!$private || !$public || !openssl_pkey_get_private($private) || !openssl_pkey_get_public($public)) {
            if (Artisan::call('passport:keys', ['--force' => true]) !== 0) {
                fail(trim(Artisan::output()));
            }
            echo "API signing keys created\n";
        }
    }
    try {
        app(ClientRepository::class)->personalAccessClient('users');
    } catch (RuntimeException) {
        if (Artisan::call('passport:client', ['--personal' => true, '--name' => config('app.name'), '--provider' => 'users', '--no-interaction' => true]) !== 0) {
            fail(trim(Artisan::output()));
        }
        echo "API token client created\n";
    }
    exit(0);
}

if (($argv[1] ?? '') === 'admin') {
    if (Setting::setupCompleted()) {
        exit(0);
    }
    $email = getenv('ADMIN_EMAIL');
    $user = new User;
    $user->first_name = 'Snipe-IT';
    $user->last_name = 'Admin';
    $user->username = getenv('ADMIN_USERNAME');
    $user->email = $email;
    $user->activated = 1;
    $user->permissions = json_encode(['superuser' => 1]);
    $user->password = bcrypt(getenv('ADMIN_PASSWORD'));

    // What the wizard's form would set, with its defaults, plus automatic asset tags.
    $settings = Setting::first() ?? new Setting;
    $settings->site_name = config('app.name');
    $settings->alert_email = $email;
    $settings->alerts_enabled = 1;
    $settings->pwd_secure_min = 10;
    $settings->brand = 1;
    $settings->link_light_color = '#296282';
    $settings->link_dark_color = '#296282';
    $settings->nav_link_color = '#FFFFFF';
    $settings->locale = config('app.locale');
    $settings->default_currency = 'USD';
    $settings->email_domain = substr(strrchr($email, '@'), 1);
    $settings->email_format = 'filastname';
    $settings->auto_increment_assets = 1;
    $settings->next_auto_tag_base = 1;
    $settings->zerofill_count = 5;
    $settings->full_multiple_companies_support = 0;

    DB::transaction(function () use ($user, $settings) {
        if (!$user->save()) {
            fail('The administrator was refused: ' . implode(' ', $user->getErrors()->all()));
        }
        $settings->created_by = $user->id;
        if (!$settings->save()) {
            fail('The settings were refused: ' . implode(' ', $settings->getErrors()->all()));
        }
    });
    if (!Setting::setupCompleted()) {
        fail('The administrator or the settings were not saved.');
    }
    echo "administrator {$user->username} created\n";
    exit(0);
}
exit(64);
