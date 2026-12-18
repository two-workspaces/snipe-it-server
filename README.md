# Deploy and Host Snipe-IT on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/snipe-it-server?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=snipe-it-server)

[Snipe-IT](https://github.com/grokability/snipe-it) is free, open-source IT asset management: who has which laptop, phone or licence, what it cost, when its warranty ends and when it was last audited. This template runs Snipe-IT 8.8.6 (the official image, pinned) with its own private MariaDB database. The database is installed and the administrator created before the site opens.

## About Hosting Snipe-IT

- **No setup wizard for strangers.** A fresh Snipe-IT gives the administrator account to whoever opens `/setup` first. Here the database is installed and the administrator created from the service variables before the web server starts, and `/setup` stays closed. There is no default login.
- **Two services.** Snipe-IT on Apache with PHP 8.5, and MariaDB 11.4 on the private network with no public port. Photos, uploaded files, signed acceptances, backups, sign-in sessions and the API's signing keys are on the Snipe-IT volume at `/var/lib/snipeit`; everything else is in MariaDB on its own volume.
- **Scheduled jobs included.** The image's scheduler runs the daily alerts (low stock, expiring licences and warranties, upcoming audits, overdue check-ins), the weekly backup and the cleanup of old ones.
- **A clear page instead of a crash loop.** If the volume is missing, a variable is unusable, `APP_KEY` has changed or the database refuses the credentials, the service shows a page that says what to fix and touches nothing. A first install that is cut short starts over by itself.

## Common Use Cases

- An IT team tracking laptops, phones and monitors, with check-out to people, locations or other assets
- Software licences with seats, renewal dates and the people who hold them
- Asset tags with QR codes, stocktakes and audit history
- Feeding inventory from scripts through the REST API

## Dependencies for Snipe-IT Hosting

- MariaDB (included)

### Deployment Dependencies

- [Snipe-IT source on GitHub](https://github.com/grokability/snipe-it)
- [Snipe-IT documentation](https://snipe-it.readme.io/docs)
- [Official Snipe-IT Docker image](https://hub.docker.com/r/snipe/snipe-it)
- [Template source on GitHub](https://github.com/two-workspaces/snipe-it-server)

### Implementation Details

**Sign in.** Wait for the first deploy to finish and open the service's domain. The username is `admin` and the password is `ADMIN_PASSWORD` from the Snipe-IT service's **Variables** tab. Change the password and the email address in your profile. Editing the `ADMIN_*` variables later has no effect. What the setup wizard would ask is set to its defaults (US dollars, English) with automatic asset tags switched on; change it under **Admin**.

**Keep a copy of `APP_KEY`.** Snipe-IT encrypts stored passwords (LDAP, email), two-factor secrets and encrypted custom fields with it. Without the same key, those can't be read again, not even from a backup. The service refuses to start with a different key than the one it was installed with.

**Custom domain.** Add it to the Snipe-IT service in Railway, then set `APP_URL` to `https://your-domain` and redeploy. Snipe-IT answers only on the address in `APP_URL`.

**Email.** Out of the box no email is sent: check-out receipts, alerts and password-reset links are dropped, and everything else works. Two ways to turn it on:

- SMTP: set `MAIL_MAILER` to `smtp` and add `MAIL_HOST`, `MAIL_PORT`, `MAIL_USERNAME` and `MAIL_PASSWORD`. Railway opens outbound SMTP only on the Pro plan.
- Microsoft 365 over HTTPS, on any plan: set `MAIL_MAILER` to `microsoft-graph` and add `MICROSOFT_GRAPH_TENANT_ID`, `MICROSOFT_GRAPH_CLIENT_ID` and `MICROSOFT_GRAPH_CLIENT_SECRET`.

In both cases set `MAIL_FROM_ADDR` to an address you may send from.

**Backups.** Snipe-IT backs itself up every week, and on demand under **Admin > Backups**: a zip of the database and the uploaded files, kept on the volume. Download one now and then, because it lives next to the data it protects. Restoring needs the same `APP_KEY`.

**Uploads.** Files up to `PHP_UPLOAD_LIMIT` (100 MB) are accepted. Photos of assets, models and people are served by address without a sign-in (Snipe-IT's own design); files attached to a record are private.

**Upgrades.** Snipe-IT's code comes from the image, and its database migrates itself at the next start after a new image. Make and download a backup first.

**Memory and cost.** The stack runs within the 0.5 GB Free plan limit per service. In tests at 0.5 GB, 16 people clicking through it at once and six 12-megapixel photo uploads during a backup and a CSV export took Snipe-IT to about 320 MB and MariaDB to about 135 MB; at 1 GB with 24 people, 374 MB and 146 MB. Between requests they settle near 100 to 200 MB and 115 to 145 MB. Allow about $2 to $4 a month for memory at that level, plus CPU, volume storage and traffic. Under 2 GB, large uploads are handled one at a time so they can't run the service out of memory, and under 0.45 GB a page asks for more memory.

Notes and limits:

- Keep a single replica: the volume can only be attached to one.
- The REST API and the MCP endpoint need a signed-in user's token. As MCP clients expect, an app may register itself without signing in, but one from an unknown address stays pending until an administrator approves it.
- LDAP, SAML and SCIM are set up under **Admin**; a directory server has to be reachable from Railway.
- This template is independent of Grokability, Inc., the makers of Snipe-IT, who also offer paid hosting with support. Snipe-IT is licensed under AGPL-3.0; this template's wrapper files are MIT licensed.

## Why Deploy Snipe-IT on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying Snipe-IT on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.
