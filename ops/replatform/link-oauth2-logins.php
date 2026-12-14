<?php
// Pre-create OAuth 2 linked logins for accounts that have never signed in with an issuer (2026-12-14, prod).
//
// Why: on a first sign-in, auth_oauth2 matches the login to an existing account by email with an exact comparison
// (core_user::get_user_by_email). Legacy's MariaDB compared case-insensitively (utf8mb4_unicode_ci); Postgres doesn't.
// Our identity provider sends lower-case emails, while psaelmsync creates accounts with ELM's mixed case, so the match
// fails and Moodle stops with "A user already exists on this site with this username" (accountexists). Accounts that
// signed in before have a linked login and are found by username, so only first sign-ins fail.
//
// What it does: for each account with auth oauth2, not deleted, local, username = lower(email) (the username our
// identity provider sends for that address) and no linked login on the issuer, it calls Moodle's own
// \auth_oauth2\api::link_login(), as auth_oauth2 itself did on MariaDB after its email match. No user record changes.
// Skipped: accounts whose username is already linked to another account on the issuer (a second link with the same
// username would make match_username_to_user() find two rows and break that sign-in).
//
//   php link-oauth2-logins.php --issuer=<id>            dry run: counts only, changes nothing
//   php link-oauth2-logins.php --issuer=<id> --apply    creates the linked logins
//
// In a pod, from stdin: oc exec -i <php pod> -c php -- php -- --issuer=2 [--apply] < link-oauth2-logins.php
// Output is counts and linked-login ids only: never usernames or emails. Rollback for an --apply run: delete the
// linked logins with the ids it printed (or usermodified = the admin id it printed, timecreated within its run).

define('CLI_SCRIPT', true);
require((getenv('MOODLE_ROOT') ?: '/var/www/html') . '/config.php');
require_once($CFG->libdir . '/clilib.php');

[$options, $unrecognised] = cli_get_params(['issuer' => null, 'apply' => false, 'help' => false], ['h' => 'help']);
if ($unrecognised) {
    cli_error('Unknown option: ' . implode(', ', $unrecognised), 2);
}
if ($options['help'] || empty($options['issuer']) || !ctype_digit((string)$options['issuer'])) {
    echo "Usage: php link-oauth2-logins.php --issuer=<id> [--apply]\n";
    exit($options['help'] ? 0 : 2);
}

global $DB, $CFG;
$issuer = new \core\oauth2\issuer((int)$options['issuer']);
if (!$issuer->get('id')) {
    cli_error('No issuer with id ' . $options['issuer'], 2);
}
if (!$issuer->get('enabled')) {
    cli_error('Issuer ' . $issuer->get('id') . ' is not enabled; refusing.', 2);
}
$iid = (int)$issuer->get('id');

$base = "FROM {user} u
        WHERE u.auth = :auth AND u.deleted = 0 AND u.mnethostid = :mnet
          AND u.username = LOWER(u.email)
          AND NOT EXISTS (SELECT 1 FROM {auth_oauth2_linked_login} l WHERE l.userid = u.id AND l.issuerid = :iid1)";
$conflict = "EXISTS (SELECT 1 FROM {auth_oauth2_linked_login} l2 WHERE l2.issuerid = :iid2 AND l2.username = u.username)";
$params = ['auth' => 'oauth2', 'mnet' => $CFG->mnet_localhost_id, 'iid1' => $iid, 'iid2' => $iid];

$all = $DB->count_records_sql("SELECT COUNT(1) $base", $params);
$conflicts = $DB->count_records_sql("SELECT COUNT(1) $base AND $conflict", $params);
$tolink = $DB->count_records_sql("SELECT COUNT(1) $base AND NOT $conflict", $params);
$capitals = $DB->count_records_sql("SELECT COUNT(1) $base AND NOT $conflict AND u.email <> LOWER(u.email)", $params);
$suspended = $DB->count_records_sql("SELECT COUNT(1) $base AND NOT $conflict AND u.suspended = 1", $params);
$unconfirmed = $DB->count_records_sql("SELECT COUNT(1) $base AND NOT $conflict AND u.confirmed = 0", $params);
$recent = $DB->count_records_sql("SELECT COUNT(1) $base AND NOT $conflict AND u.timecreated >= :since",
    $params + ['since' => time() - 7 * DAYSECS]);

echo "issuer {$iid} (" . $issuer->get('name') . "): requireconfirmation=" . (int)$issuer->get('requireconfirmation') . "\n";
echo "accounts without a linked login on this issuer (oauth2, username = lower(email)): {$all}\n";
echo "  skipped, username already linked to another account on this issuer: {$conflicts}\n";
echo "  to link: {$tolink}\n";
echo "    of which the stored email has capitals (these fail today): {$capitals}\n";
echo "    of which suspended (stay unable to sign in): {$suspended}; unconfirmed: {$unconfirmed}\n";
echo "    of which created in the last 7 days: {$recent}\n";

if (!$options['apply']) {
    echo "DRY RUN: nothing changed. Run with --apply to create {$tolink} linked logins.\n";
    exit(0);
}

$admin = get_admin();
\core\session\manager::set_user($admin);
$start = time();
$created = [];
$failed = [];
$rs = $DB->get_recordset_sql("SELECT u.id, u.username, u.email $base AND NOT $conflict ORDER BY u.id", $params);
foreach ($rs as $u) {
    try {
        $link = \auth_oauth2\api::link_login(
            ['username' => $u->username, 'email' => \core_text::strtolower($u->email)], $issuer, $u->id, true);
        $created[] = (int)$link->get('id');
    } catch (\Throwable $e) {
        $code = ($e instanceof \moodle_exception) ? $e->errorcode : get_class($e);
        $failed[$code] = ($failed[$code] ?? 0) + 1;
    }
}
$rs->close();

echo "APPLIED: created " . count($created) . " linked logins on issuer {$iid} as user {$admin->id}, " .
    "between " . date('c', $start) . " and " . date('c') . "\n";
foreach ($failed as $code => $n) {
    echo "  not created ({$code}): {$n}\n";
}
echo "created linked-login ids: " . implode(',', $created) . "\n";
exit($failed ? 1 : 0);
