# Moodle security update: 4.5.11+ → 4.5.17 (950003 test and prod)

**Status: done. Test on 17 December 2026 (10:00 to 10:40) and prod the same evening (16:08 to 16:31); both run
4.5.17 with `mod_hvp` 1.28.5.** Results: §4, "Done, 17 Dec".
- Images built from `21261aa` (php `c402ad45`, web `d3afdfbf`, cron `4cc83b8d`); tooling at `3fa0465`. Rehearsed in
  dev on 15 and 16 December.
- Each cluster step, push and workflow run needs the owner's go; each window has its own. Times are Pacific.

## 1. Why now

Test and prod run Moodle **4.5.11+**: prod's weekly build of 25 May 2026 (`2024100711.04`) and test's of 19 May
(`2024100711.03`). That is legacy's exact code, carried over by the replatform. Six point releases have shipped since:

| Release | Date | Advisories |
|---|---|---|
| 4.5.12 | 8 Jun 2026 | 18 (MSA-26-0012 to 0029) |
| 4.5.13 | 10 Aug 2026 | 10 |
| 4.5.14 | 14 Sep 2026 | 2 |
| 4.5.15 | 5 Oct 2026 | 1 |
| 4.5.16 | 12 Nov 2026 | 17 (MSA-26-0046 to 0062) |
| 4.5.17 | 7 Dec 2026 | "a number"; details due about a week after release |

Among the 48 published advisories:
- remote code execution through the admin presets import (MSA-26-0015);
- SQL injection in the question bank web service (0031), the profile availability condition (0042) and the
  external database enrolment plugin (0049);
- arbitrary file reads in the Database activity, backup restore and Blackboard question import (0012, 0014, 0047);
- an email MFA bypass (0013) and a login notification bypass (0043);
- about 20 IDOR or missing capability checks across grades, quiz, forum, wiki, lesson, glossary and badges.

Moodle 4.5 is LTS: security fixes only, no general bug fixes.

`mod_hvp` (H5P) is also behind. Prod's pin is 47 commits before release 1.28.5, which includes two security-advisory
merges and fixes to the view and change-grade permission checks.

## 2. Scope: one change set, the same image digests to test and prod

| Component | Now in prod | Target |
|---|---|---|
| Moodle core | 4.5.11+ `32d78752` (`2024100711.04`) | **v4.5.17** commit `9bf85a81`, tag `18f438f1` (`2024100717.00`) |
| `mod_hvp` | `a36099fe` | **`a21ab39d`** (1.28.5) |
| `local_psaelmsync` | `ce1e3b32` + hotfix H1 | unchanged (see below) |
| `block_course_search`, `theme_bcgovpsa`, `mod_pathcurator` | pinned | unchanged (already upstream's HEAD) |
| `report_allbackups` | `a816aa7b` | unchanged (upstream has only features and CI since) |
| PHP time-zone data | PHP's own 2026.1: America/Vancouver at UTC−8 in winter | **PECL `timezonedb` 2026.6**: UTC−7 all year |
| PHP 8.3.37, nginx, Valkey, Postgres 15 | | unchanged |

- **Times shown move one hour later, and become right.**
  - The issue was recorded on soak night 1 (2 December; replatform runbook): BC is on UTC−7 all year, but PHP's own
    data still moved Vancouver to UTC−8 for the winter, so both stacks showed BC times an hour behind.
  - The site time zone is America/Vancouver, and 1,205 users use the site default (count of 2 December).
  - Stored times don't change; only how they're shown does. A date someone typed while times were shown an hour behind
    was saved an hour later than they typed, and was always applied at that saved time. From now on it shows as that
    time.
  - **Moodle's scheduled times run an hour earlier in real time.** Their hours are in Moodle's time, which has been an
    hour behind BC's.
    - Prod's automated course backups (set to 22:00 on 10 Dec, running at 23:00 PT until now) will start at 22:00 PT,
      still well clear of the 02:30 nightly backup.
    - The Kubernetes CronJobs (the 02:30 nightly backup and the others) don't move: the cluster's time-zone data already
      had BC at UTC−7.
  - The image build refuses to finish unless Vancouver is at −07:00 in December.
- **Test comes back into line.** It moves from `.03` to 4.5.17 with prod, so `.mbz` course moves keep working.
- **The database upgrade is light.**
  - Core has one step after prod's version (`2024100711.05`: H5P content dependencies rebuilt lazily).
  - `enrol_database` and `mod_hvp` have their own small steps; hvp's adds an index.
- **psaelmsync stays out of this window.** Keeping it out leaves the urgent core update small.
  - Upstream `main` is 24 commits and about 1,250 lines past prod's pin (10 July to 17 August). They include its own
    August security fixes (stored XSS in the dashboard, signed manual-intake payloads, stray webroot files).
  - **22 Dec: H1 became a commit on prod's own psaelmsync, with no upgrade.** The commit is `071eb19` on upstream's
    `production` branch: 1.7.4 (`ce1e3b32`) plus H1, version unchanged at `2026052201`.
    - Target `release-4.5.17-h1` builds it.
    - Its tree is `5126640f…`, release-4.5.17's tree with H1. So test and prod already run exactly this code, and
      no build, deploy or window is needed for it.
    - Proven on 22 Dec in two ways: the strict build script (`build-exact-tree.sh`), and a check that all 34 plugin
      files match prod's php pod.
  - **The planned 22 and 23 Dec release of upstream `main` with H1 ported was dropped.**
    - The review found that upstream commit `d089da0` ("Fix silent failures in the sync pipeline", 6 Aug) changes
      the sync's high-water mark. The mark now stops below the lowest record that failed, and every run processes
      everything after that record again.
    - Processing isn't idempotent. Nothing checks for records already done: the hash is stored but not queried
      (since 1.5). So welcome emails and failure emails would repeat every 10 minutes.
    - Prod had sync errors on 19 of the 30 days to 21 Dec.
    - The design is that the mark always advances, and a failed record is logged and emailed once (the owner, 22
      Dec). That is what test and prod run.
  - **All of upstream's later changes are dealt with properly in the new year (the owner, 22 Dec)** (§7).

## 3. Tooling changes (in this repository; local tests and lint first, pushed on the owner's go)

Pushed in `e34708d` (15 Dec), then fixed during the rehearsal (items 6 to 9):

1. **`ops/replatform/exact-code.json`: a release target, `release-4.5.17`** (`kind: "release"`).
   - Core commit `9bf85a81` (the v4.5.17 tag object is `18f438f1`; the builder checks out commits), `mod_hvp`
     `a21ab39d` (1.28.5); the other add-ons and H1 as prod.
   - The overlay (`exact-overlay/release-4.5.17/`) keeps only `favicon.ico` (core has none); core's own
     `composer.json` and `composer.lock` are used, and legacy's `.github/security-tools.json` is gone.
   - Tree hash `d71a4d8b…` and, with H1, `5126640f…`, recorded from the first build (Ubuntu 24.04, as CI). Every later
     build must reproduce them. H1 applies exactly, as on prod (same patch, same psaelmsync commit).
   - Core 4.5.17 is strictly ahead of prod's (316 commits) and test's (319) core, and hvp 1.28.5 of the current hvp
     (47 commits): nothing is removed.
2. **`build-exact-tree.sh` and `build-exact.yml` accept the release target.** Messages say "the recorded release tree"
   instead of "legacy's code"; the Valkey scan uses prod's values for a release. The build scans as now, and a fixable
   CRITICAL fails it.
3. **The chart: an upgrade Job** (`templates/job-upgrade.yaml`, `upgrade.enabled`, `upgrade.from`).
   - A `post-upgrade` hook: Helm runs it once the Deployments are ready on the new images, and waits for it. One
     attempt (`backoffLimit: 0`), a 60-minute deadline; the Job and its log stay for 7 days.
   - It refuses, changing nothing, unless `climaintenance.html` exists (CLI maintenance, and not the nightly backup's
     pause page), the database is at `upgrade.from`, and Moodle reports an upgrade pending. Then
     `admin/cli/upgrade.php --non-interactive`; it fails unless afterwards nothing is pending and the database is at the
     image's version. `upgrade.php` doesn't touch `climaintenance.html`, so the site stays closed.
   - NetworkPolicies: the `upgrade` component may reach Postgres and Valkey (both directions); nothing else changes
     in the rendered chart when the Job is off.
   - Tested: renders, three bad inputs refused (no `from`, a malformed `from`, fenced), and the Job's script run in
     Ubuntu's `sh` with a stubbed `php` through all six paths (four refusals, success, still pending).
4. **`deploy-950003.yml`: profile `upgrade` and input `upgrade_from`** (the tenth input).
   - As `precommit` (outbound off, external egress off, cron off, nightly set suspended) plus the Job.
   - Refuses unless `upgrade_from` looks like a Moodle version, `REVIEWER_ADMINS` is set (outbound off makes only
     them admins, and `upgrade.php` ends with `get_admin()`; the owner's id 69 in all three environments since
     16 Dec), a running php pod shows CLI maintenance, and the version
     check pod reports the database at `upgrade_from` with newer code and an upgrade pending. `upgrade_from` is refused
     with any other profile.
   - Helm's timeout is 75 minutes for this profile (the job's 90); the Job's log is printed whatever the outcome (the Job
     carries the run's ID, so another run's Job is never shown as this one's); the verify step requires this run's Job
     to have succeeded and cron at 0, then runs the usual guard and cache checks.
   - actionlint, shellcheck (0.11) and yamllint pass locally.
5. **Found on the way (for the NetworkPolicy review, §12 step 6):** the deploy workflow's version-check pod (`oc run`)
   carries no psa-moodle labels, so it reaches Postgres only through legacy's namespace-wide `allow-all-internal`
   policy. Removing that policy would break every deploy's version check; label the pod or add a rule first.
6. **`7741df7`: versions compared as numbers.** Moodle saves `2024100717.00` as `2024100717`. The Job compared them
   as text and reported a failure after `upgrade.php` had succeeded (pass 1).
7. **`2feeae8`: the version check reads the finished pod's log.** `oc run -i` sometimes attached after the first lines
   and lost the database version (pass 2's first try stopped there, changing nothing).
8. **`21261aa`: the php and cron images carry `timezonedb`** (§2). The release was rebuilt and scanned; the code tree
   is unchanged.
9. **`3fa0465`: fewer connections from the GitHub runner** (see "If the cluster refuses connections", §4).
   - The version check polls every 10 s, not every 3 s.
   - Helm retries once, after 90 s, only when the cluster API was unreachable. It never retries once this run's upgrade
     Job exists (a second Helm run would delete it mid-upgrade), or when it can't confirm the Job doesn't exist.
   - The verify step starts with a 50 s wait.
   - Tested: actionlint; the Helm step run against stub `helm` and `oc` through seven cases.

## 4. The window (test, then prod; each with its own go)

**Before:**
- A recovery set taken on demand: a Job from the nightly `moodledata-backup` CronJob (restore point plus files,
  verified).
- It has to run before maintenance is on, because the backup skips while `climaintenance.html` exists.
- The fence page (`maintenance-message`) is scaled back to 1. The rollback's `fenced` deploy points the Routes at it.
- Every deploy uses the digests from `21261aa`, the same for test and prod.
- At least 2 minutes between deploys (see "If the cluster refuses connections").

| Step | Action | Check |
|---|---|---|
| W1 | `admin/cli/maintenance.php --enable` (CLI maintenance: writes `climaintenance.html`, which the upgrade Job requires), then wait for running tasks to finish | Public pages show the maintenance page; no cron or ad hoc PHP processes |
| W2 | `pg_dump -Fc` of the database (prod about 90 MB) into the private run folder, with a SHA-256 taken in the pod | Checksums match locally; `pg_restore --list` reads it |
| W3 | `deploy-950003` profile `upgrade`, new digests, `upgrade_from` = the version recorded before W1 (test `2024100711.03`, prod `2024100711.04`) | The Job's log ends `OK: database at 2024100717 (4.5.17 (Build: 20261207)), nothing pending` |
| W4 | `review` profile, same digests (HTTPS out for SSO; outbound still off, so only the reviewer admins are admins). Then `maintenance.php --enableold` and delete `climaintenance.html` (in that order, so the site is never open) | Only admins get in |
| W5 | Checks, below | All pass |
| W6 | `commit` profile, same digests (outbound and cron on, nightly set scheduled), still in web maintenance. Test email to the owner (id 69); run the psaelmsync task once; the backup and restore check | Email arrives; the task's log is clean; the course restores |
| W6a | **Prod only:** the `moodle-custom` Route's CA bundle, below | The site sends the Gold G2-signed root; trusted with certificate downloads off; the owner's 27.4 iPad loads it |
| **GNG** | **Go/no-go: reopen?** | |
| W7 | `maintenance.php --disable` | Both hostnames 200 for users; the next cron run is clean |

**W5 checks** (signed in as id 69; cron is off):
- Admin notifications: no plugin missing from disk, nothing to upgrade.
- SSO sign-in. Test's window is the first real check: dev's database is prod's copy, so its SSO points at prod's login
  service with prod's client, and dev can't test it.
- Open a course with H5P content (both `mod_hvp` and core H5P), a quiz and an assignment: test course 74, prod course
  202.
- Displayed times match the clock in BC (the `timezonedb` change, §2).

**W6's backup and restore check** (cron is on, so it runs here, not in W5):
- **Prod** runs backups and restores as ad hoc tasks (`enableasyncbackup=1`), and cron is at 0 until `commit`. Started
  in W5, they only queue. The page can be left while they run.
- **Test** runs them in the page (`enableasyncbackup=0`). Keep the page open until it finishes: leaving it aborts the
  backup (17 Dec).
- Back up one course to `.mbz`, then restore it into a new, hidden course, and delete that course afterwards.
- Not a course with a Path Curator activity: the plugin has no backup code, so its courses can't be backed up (test
  course 90 and one prod course; a fix is planned).
- Dev, 16 Dec: course 92's backup task ran in 74 s.

**W6a, prod only: the `moodle-custom` Route's CA bundle** (owner, 16 Dec):
- **Why:** learning.gww.gov.bc.ca's SwissSign certificate (issued 15 Dec) is served with the self-signed
  "SwissSign RSA TLS Root CA 2022 - 1".
  - Apple's trust store doesn't include that root yet, but it does include SwissSign Gold CA - G2, which signed another
    copy of the 2022 root.
  - Until now, Apple devices have downloaded that copy from the intermediate's AIA link.
  - The 27.4 betas (iOS, iPadOS, macOS; 15 Dec) no longer download it, so they show "not private". The owner's iPad
    shows this.
- **The change:** send the Gold G2-signed copy (SHA-256 `288B4A9F…`) in place of the self-signed root.
  - Only `spec.tls.caCertificate` changes; the certificate and key stay as they are.
  - The router reloads with no downtime. Test uses the platform's certificate and isn't affected.
- **Tested on 16 Dec**, in the owner's private folder with `route-ca.sh`:
  - this Mac trusts the new chain with certificate downloads off, through Gold G2, but not the current one;
  - OpenSSL accepts it when trusting only the 2022 root (as Chrome, Firefox, Windows and Android do) and when
    trusting only Gold G2 (as Apple does);
  - the script's apply, rollback and refusal paths were tested against a stand-in `oc`.
- **Steps:**
  - `route-ca.sh check`, then `route-ca.sh apply`. Apply refuses unless the live bundle is the saved current one, then
    checks what the site serves.
  - Then the owner loads the site on the 27.4 iPad.
- **Rollback:** `route-ca.sh rollback` puts the saved bundle back. It's independent of Moodle's rollback: no deploy
  touches this Route's TLS.
- **Heads-up to the crypto team** (the owner's call): other sites they've given this chain to will break for Apple users
  when 27.4 ships.

**Rollback:** written now, rehearsed in dev.
- **Before reopening:**
  1. `deploy-950003` `fenced` with the old digests (prod php `eee36da0`, cron `c2022e59`).
  2. Drop and recreate the `moodle` database.
  3. `pg_restore` W2's dump, then `scripts/ops/backup-role-grants.sql`, as in the cutover's §13.2.
  4. Purge caches (Valkey holds 4.5.17's entries); the `precommit` or `commit` profile with the old digests.
- Recreating the database: `pgaudit` and `pg_stat_statements` already come from `template1`, so create them with
  `IF NOT EXISTS`.
- Rehearsed twice in dev:
  - 15 Dec: 3 min 46 s from the fenced deploy to the checks, including one failed first attempt (the extension above).
  - 16 Dec: fenced deploy 67 s, database recreated and restored in 33 s.
  - Both times, all 511 tables' row counts matched the dump.
- moodledata needs nothing: a point upgrade changes only caches there.
- No data is lost, because W2 was taken in maintenance.
- pgBackRest (the on-demand set's restore point) is the second line.
- **After reopening:** fix forward. Rolling back would lose what users have written since.

**Expected outage:** about 30 minutes per environment, mostly the checks.
- The scripted part took about 10 minutes in dev (pass 3):
  - the dump: 17 s, plus about 50 s for the local copy and its checksum;
  - the upgrade deploy: 200 s, of which `upgrade.php` took 16 s;
  - the 2-minute gap between deploys;
  - the review deploy: 132 s;
  - CLI maintenance on to web maintenance: 8 minutes in all.
- Then the W5 checks, `commit` (about 85 s), and the W6 checks.
- Prod's window runs after hours, before the nightly backup at about 01:30.
- **Actual, 17 Dec:** test 40 minutes (including a review rerun and a backup retried in the page), prod 23 minutes.

**If the cluster refuses connections:**
- **What it looks like:** a deploy run fails with `connection refused`, `i/o timeout` or `TLS handshake timeout` from
  the cluster API, or the build's scan can't reach Artifactory.
- **The cause:** the firewall between GitHub's runners and BC Gov allows about 50 connections per 50 s. Bursts of runs
  trip it.
  - On 16 Dec, five deploys in 17 minutes did.
  - A run makes about 20 connections in its version check and 22 in its verify step (measured).
  - On 17 Dec, test's review run still lost the API in its verify step, despite the 2-minute gap. Helm had finished;
    the rerun, about 2 minutes later, passed. Prod's three runs that evening passed first time.
- **Don't rerun straight away.** From the Mac (read-only), first check:
  - Helm's history: was a revision recorded?
  - the upgrade Job: its `psa-moodle/deploy-run` annotation (the run ID) and status;
  - the database version and maintenance state.
- **Then, by where the run stopped:**
  - **Before Helm** (login, version check): nothing changed. Wait 2 minutes or more and rerun the same profile.
  - **In Helm, and this run's upgrade Job exists:** don't run Helm again, since a second run deletes the Job. Follow
    the Job to the end (`oc logs job/psa-moodle-upgrade`).
    - Succeeded: the database is upgraded; go on to W4.
    - Failed: roll back.
    - Rerunning the `upgrade` profile is safe: it refuses, because the database is no longer at `upgrade_from`.
  - **In Helm, with no Job of this run's:** the workflow has already retried once. Wait, then rerun.
  - **In the verify step:** Helm finished. Rerun the same profile when the API answers: Helm changes nothing, and the
    checks run.
  - **Helm reports another operation in progress:** stop and decide with the owner.
- The build: rerun the failed job.

**Done, 17 Dec** (logs, scripts and dumps in the owner's private window folders):

| | Test | Prod |
|---|---|---|
| Recovery set | 09:57 (retaken after the owner's site banner went up) | 16:05 |
| Outage | 10:00:04 to 10:40:13 (40 min) | 16:08:07 to 16:31:27 (23 min) |
| W2 dump | 11 MB in 5 s | 90 MB in 16 s |
| W3 upgrade run | 181 s (`upgrade.php` 11 s) | 182 s (`upgrade.php` 12 s) |
| W4 review run | lost the API in its verify step (198 s); rerun 100 s | 118 s |
| W1 to W4 | 13.5 min (with the rerun) | 8 min 19 s |
| W6 commit run | 133 s | 181 s |
| Backup and restore | course 74, in the page (11 MB; the first try was aborted by leaving the page), restored as course 98 | course 92 as an ad hoc task (71 s), restored as course 275 (10 s once cron took it) |
| After reopening | 72 task runs in 3 min, none failed; no pod restarts | 88 task runs in 4 min, none failed; no pod restarts |

- **Both:**
  - schema OK, nothing pending, 4.5.17 (Build: 20261207);
  - time-zone data 2026.6: Vancouver at −07:00, and Moodle's time matched BC's clock;
  - site admins during the review: id 69 only;
  - W5 passed: SSO, H5P (both kinds), a quiz, an assignment, times;
  - psaelmsync's task: exit 0 and a clean log (prod's was a real sync);
  - the restored course matched its source and was deleted.
- **Test email:** test's was diverted to the owner as usual. Prod's reached id 69's own address, but the receiving
  mailbox filed it as junk. Follow-up: prod's no-reply sender address.
- **Prod's restore was the first ad hoc restore to complete there in the year its log covers.**
  - On legacy, web restores on prod never finished; only CLI restores did (`admin/cli/restore_backup.php`).
  - The cause: the web pods unpacked the `.mbz` on the shared volume, but legacy's cron pod looked for it in its own
    `/tmp` (`backuptempdir`), so the restore task couldn't find it.
  - psa-moodle's php and cron pods share moodledata, and set no `backuptempdir` of their own.
- **W6a:** applied at 16:30:34. The site sends the Gold G2-signed root; this Mac trusts the chain with certificate
  downloads off, and the owner's 27.4 iPad loads the site with no warning.
- The dumps were removed from the database pods (`/pgdata/window-4517`) on 21 December at 13:40 PT, on the owner's
  go, after each matched its local copy's SHA-256. The local copies are now the only ones.

**PHP 8.3.38, done 21 Dec.** An image update with no Moodle upgrade. It went out the day it was built, without
maintenance mode (owner).
- **Build:** pins `ea9c4a9` (fpm `9fb1ae5d…`, cli `ce9d5d5e…`, the tags' digests of 21 December). `build-exact`
  `release-4.5.17` run 50900469556, 14:13 to 14:26 PT. The new php and cron images have no fixable critical or high
  vulnerabilities.
- **Only php and cron changed:**

  | Image | New | Before (the rollback) |
  |---|---|---|
  | php | `da7d755e…` | `c402ad45…` |
  | cron | `5812718a…` | `4cc83b8d…` |

  Web (`d3afdfbf…`) and ops (`cd765134…`) stayed as they were. The same build's new web and ops images show fixable
  highs (13 and 53), which Dependabot's PR #16 (Alpine 3.25, nginx rebuilt) addresses as a separate update.
- **Rollback:** a `commit` run with the old php and cron digests, about 3 minutes. Nothing in the database changes.

| | Dev (prod's copy) | Test | Prod |
|---|---|---|---|
| `deploy-950003` run | 50903517031 (`review`, `dev-pass-c`) | 50907617201 (`commit`) | 50913169335 (`commit`) |
| Time (PT) | 14:30 | 14:51 to 14:54 | 15:20 to 15:24 |
| Rollout | 1 php pod; cron off in dev | php 2 of 2 ready throughout; cron out about 45 s | php 3 of 3 ready throughout; cron out about 45 s; 261 web requests in 8 min, no 5xx; 7 learners active |
| Login page median, before → after | 45 → 42 ms (first load after the restart 392 ms) | 53 → 44 ms | 37 → 46 ms |
| Moodle `checks.php` | as before (cron off in dev) | all OK, as before | all OK, as before |
| Cron after the restart | a scheduled task by hand completed | 4 of 4 ticks rc 0; 69 task runs, none failed | 4 of 4 ticks rc 0; 69 task runs, none failed |

- **In every pod checked**, the PHP version was the only change (dev's cron image in a temporary debug pod):
  - 45 extensions;
  - the same settings (OPcache on, JIT buffer 0);
  - time-zone data 2026.6, with Vancouver at −07:00 in December.
- **No errors or warnings** in the php logs after the rollout.
- Untouched pods (web, Valkey, Postgres, the repository host) kept their pods, with 0 restarts.

## 5. Rehearsal in dev first (prod's copy)

- Dev's psa-moodle holds prod's data at prod's version (`2024100711.04`) on prod's pre-H1 images. That is as close
  to prod as it gets.
- Run the whole window there, then **the rollback** (old digests plus `pg_restore`), then the upgrade again.
- This proves the rollback and times every step.
- Afterwards, S16: delete prod's copy in dev. Done on 23 December.
- Dev has no fence page since legacy dev's deletion. Its rehearsal fences with the chart's Route only, or with a
  fence page restored for the rehearsal.

**Done, 15 and 16 Dec** (log and dump in the owner's private rehearsal folder):

| Pass | Images | Result |
|---|---|---|
| 1 (15 Dec) | first build | `upgrade.php` succeeded in 14 s, but the Job reported a failure (item 6). Rolled back in 3 min 46 s |
| 2 (16 Dec AM) | first build | Upgrade and review passed (`2feeae8`); the first try had stopped at the version check (item 7) |
| 3 (16 Dec) | final, `21261aa` | Rolled back first (`.04` again). Two upgrade runs lost the cluster API before Helm changed anything; with `3fa0465` the upgrade passed |

Pass 3's checks: schema OK, nothing pending, release 4.5.17 (Build: 20261207). Time-zone data 2026.6, Vancouver at
−07:00, and Moodle's own time display matched BC's clock. Site admins: id 69 only.

Dev stays on 4.5.17 in web maintenance for the owner's browser checks.

## 6. Timeline

| Day | Work |
|---|---|
| Tue 15 Dec | This plan; tooling changes (§3); build and scan; rehearsal pass 1 and its rollback. Done |
| Wed 16 Dec | Rehearsal passes 2 and 3; `timezonedb` rebuild; workflow fixes. Legacy test and prod deleted (their own go). Done |
| Thu 17 Dec | Test window, 10:00 to 10:40; prod window, 16:08 to 16:31. Done |
| Fri 18 Dec | Buffer. Nothing ran: S16 and the dump removal moved to Monday |
| Mon 21 Dec | The window dumps removed from test's and prod's database pods, 13:40 PT. Test's backup repository grown to 6 GiB after its weekly peak reached 80% (replatform runbook, 21 December). PHP 8.3.38 built, checked in dev on prod's copy, then live in test (14:54) and prod (15:24), a day ahead of plan (§4). Done |
| Tue 22 Dec | psaelmsync: the planned release of upstream `main` was dropped after its review (§2). Instead, H1 became commit `071eb19` on 1.7.4 (upstream's `production` branch), with target `release-4.5.17-h1`, proven to be the code test and prod already run. No window. Done |
| Wed 23 Dec | S16: prod's copy deleted from dev, 11:48 to 11:51 PT (replatform runbook, 23 December). The redis extension pinned to 6.3.0 (`db47fd4`), since PECL's 6.4.0 doesn't build. Done. The owner is away from 24 December to about 4 January, checking in now and then |

## 7. January: Moodle 5.3 needs PostgreSQL 17

From moodledev.io's release pages:
- **Moodle 5.3** (released 5 Oct 2026) needs:
  - **PHP 8.3 or later**: psa-moodle runs 8.3.38 (from 21 December).
  - **PostgreSQL 17 or later**: psa-moodle runs **15.15**. The minimum rose by one major version per release: 5.0
    needs 14, 5.1 needs 15, 5.2 needs 16.
  - An upgrade from 4.4 or later.

So January is two upgrades, in order:
1. **PostgreSQL 15 → 17** in place, with Crunchy's `PGUpgrade`, which the cluster's operator offers. To confirm in
   dev:
   - the operator version supports 17;
   - the platform registry has PG 17 images;
   - pgBackRest and the nightly backup tooling work on 17.
2. **Moodle 4.5.17 → 5.3.** To check:
   - 5.3 versions of all six add-ons;
   - the 5.x code layout change (the `public/` webroot) for nginx and the images;
   - core plugins that left core in 5.0 (Chat and Survey, if any course uses them).

Both can be rehearsed in dev in early January, after S16 frees it.

**psaelmsync's later changes, also January (the owner, 22 Dec: "we'll deal with all those other changes properly in
the new year").** Upstream `main`'s 24 commits since prod's pin, reviewed on 21 and 22 December:
- **Before anything ships, `d089da0`'s high-water mark goes back to always advancing** (§2). Retrying failed records,
  if wanted, needs its own design that doesn't re-send emails.
- **The OData paging (`@odata.nextLink`, a 50-page bound) is untested.** Dev's ELM mock doesn't page, so it needs
  CData's test endpoint or a mock that pages. A malformed link would stop every run.
- **A new capability, `local/psaelmsync:managedata`** (site admins only), guards manual intake, manual completion,
  the manual sync trigger and the API test page. Before, they needed `viewlogs`. Prod's one system-level manager
  would lose them.
- **`COURSE_COMPLETE_DATE` becomes the learner's real completion date**, from `course_completions.timecompleted`,
  instead of the day the code ran.
- One upgrade step, a nullable `notes` column. Moodle refuses plugin downgrades, so the rollback is a database
  restore.
- The H1 port onto upstream's 1.7.7, as 1.7.8, is kept on the owner's machine: local psaelmsync branch
  `h1-postgres-port` (`968df11`). The matching psa-moodle commit, with the target and the upgrade profile's
  same-core-version check, is on local branch `parked/psaelmsync-1.7.8` (`1c3fcd4`). Nothing of either was pushed.

## 8. Decisions for the owner

Decided:
1. `mod_hvp` 1.28.5 ships with core.
2. psaelmsync gets its own release next week. Changed on 22 Dec (owner): H1 became a commit on prod's own 1.7.4
   (`071eb19`), with no upgrade; upstream's later changes wait for the new year (§2, §7).
3. Window times: test Thursday morning, prod Thursday evening.
4. `timezonedb` ships in this window (16 Dec), not after it.
5. `REVIEWER_ADMINS` is the owner's id 69 in all three environments (16 Dec).
6. Prod's window kept the rehearsed build, PHP 8.3.37 (17 Dec). PHP 8.3.38, a security release that came out the
   same morning, follows as its own update.
   - None of its six critical advisories applies to psa-moodle: it runs PHP-FPM, not the Apache module; the JIT is
     off; the images have only the C and C.utf8 locales; nothing connects to MySQL.
   - Two denial-of-service advisories do apply: temporary files left by aborted uploads, and an OPcache race that can
     crash workers.
   - Pinned on 21 December to the tags' digests of that day. Docker Hub rebuilt both tags on 19 December, so the
     digests noted on 17 December were already stale.
   - Rolled out on 21 December, a day early, to test and prod without maintenance mode (owner): a rolling restart of
     the php pods with no database change, after the dev check passed (§4).
