# Test's window, 3 December 2026: 950003-test moved to psa-moodle

**Result: committed.** At 22:35Z (14:35 Pacific) test's public hostname began serving the new stack (psa-moodle on Crunchy Postgres)
to everyone. Legacy test (moodle-nginx on Galera) is frozen at the freeze point and still running, so a return (§14)
stays possible until the bail-out window closes after **Tuesday 8 December** (3 business days, D2).

The owner approved the window's steps as one set (the operator checklist, V1508), made each go/no-go call (CP1 to CP3)
and approved every `deploy-950003` gate. The owner brought the window forward to Thursday 3 December, starting in the
late morning Pacific; test had been in web maintenance, with no users, since before it. All times are UTC.

## What ran
| | |
|---|---|
| Images | `build-exact` at `7370097` (test's pinned code): php `081e87e6…`, web `fb6f7e7b…`, cron `cf2e9019…`. Ops `1524d085…` until the commit point's backup, then `e8260a0e…` from `build-exact` at `9f80c6f` (the backup space fix below). Both builds' scans passed: no fixable critical (V1508) |
| Chart and scripts | `deploy-950003` from `main`: `7134c98` through the review profile, `9f80c6f` for the ops-only review and `commit` |
| Shape | php 2, web 2, cron 1, Valkey 1; Postgres 2 instances (primary and replica, G3) and the pgBackRest repository host |
| Legacy target | `legacy` (test has no fixture) |

## Timeline
**Staging (17:53 to 18:40).**
- Captured `test-pre-e4`.
- E4: test's pod-health-monitor to 0, and legacy's deploy workflow disabled in `bcgov/moodle-nginx`, so no legacy deploy
  can run in any environment.
- Captured `test-staged`. The collision check passed (0).
- `deploy-950003` `bootstrap` (run 47167855878): Postgres and volumes, no application.
  - Crunchy's first backup Job succeeded on its fourth attempt, the start-up race known from Pass A.
- The temporary Route was restricted from creation (S15), and a phone on a cellular network was refused before any data
  was loaded.
- The owner skipped the pre-copy of files, because the window's own copy takes about 1.5 minutes.

**Step 1: our own backup of test, before E7 (18:53 to 18:55, read-only).**
- The dump came from `mariadb-dump --single-transaction` and was verified by its content (S6): 713 tables, the same as
  live, with identical rows (311,986).
- It loads locally with the same rows.
- The files: 19 were new since Set B's verified copy of 1 December, and those were copied with `secret/`. That covers
  all 7,234 present.
- The same 9 referenced files are missing, as on 1 December.

**A. E7 on test (19:00 to 19:03).**
- The plugin's code (110 entries) and its rows were saved privately.
- `uninstall_plugins.php` succeeded, and the code was removed from the shared code volume.
- `upgrade.php` refreshed the hashes, and `--is-pending` came back clean.
- Settings changed only on E7's allowlist, apart from githubsync's own 3 rows.
- Legacy cron then completed a run with no failures.
- A post-E7 recovery package (S8) replaces the 30 November one for any rebuild of legacy test.

**B. The freeze (19:03 to 19:10).**
- E1: CLI maintenance came on at 19:03:56.
- The tasks drained in 3 s, then E2 took cron to 0.
- Quiescence held for 5 minutes on all 5 Galera nodes (the commit counter didn't move), with 0 application connections.
- The frozen checksums cover **710 tables**: E7 dropped githubsync's 3 tables, so the 713 of earlier records no longer
  applies.

**C. The load and the checks (19:10 to 19:55).**
- **The final dump:** 710 tables, identical rows (312,172), verified by content.
- **The referenced files:** 7,242 referenced. 7,233 are present; the 9 missing are the known ones.
- **`local-pipeline.sh test all` (100 s):**
  - core and 454 plugins match between code and database;
  - the migration took 69 s, giving 511 tables and 305,811 rows, identical;
  - `compare-local` showed only the expected differences.
- **The copy Job:** 7,233 files intact, and nothing missing beyond the known 9.
- **CP1: go (19:14).**
- **The load:**
  - the known-gaps ConfigMap was created;
  - `pg_restore` took 6 s, and the backup role's grants were checked;
  - every table's row count matched the local conversion;
  - the referenced list matched the final dump's.
- **`precommit` (run 47183008081):**
  - no upgrade needed;
  - the guard is on, and every check passed;
  - the cache is Valkey.
- **Site preparation:**
  - sessions cleared;
  - caches purged;
  - search reindexed (2,943 documents);
  - the encryption canary decrypts.
- **The owner's checks at CP2:** the owner signed in as the reviewer admin, with a temporary password set only for CP2.
  The original password hash was put back afterwards (an exact match), and that account's sessions were deleted.
- **CP2: go (19:52).**
- **`review` (run 47189803805):**
  - the HTTPS policy is present, and the app's SMTP policy is absent;
  - the new cron is at 0;
  - wwwroot is test's public host.
- `restrict-routes.sh` restricted `moodle-web`, then **E3 at 19:55:37** pointed it at `psa-moodle-web`, with the
  timeout at 900 s and the certificate untouched. The router reload took about 10 s, and the first two requests still
  got legacy's maintenance page.

**CP3 checks (19:55 to 19:59).**
- SSO completed on the public host.
- A phone on a cellular network was refused.
- `reviewer-write-check.sql` found one event outside the reviewers, explained below.
- **CP3: go (19:59).**

**D. The commit point (19:59 to 22:38).**
1. **Named pgBackRest full backup** `20261203-195924F`: 16 s and 175 MiB, annotated as the window's.
2. **The moodledata backup by hand** failed twice at its space check, before pausing anything or writing a set (see
   *Found*). The fix (`9f80c6f`) was built, then deployed with `review` and only the ops digest changed; php and web
   didn't restart, and the guard checks passed. The third run:
   - published set `rp-set-20261203T205522Z-1`, paired with the restore point at 20:55:31;
   - **paused writers for 94 s** (drain 9 s, capture 85 s);
   - copied 7,233 files (the first, full set), and its inventory of 7,242 lists the 9 known gaps;
   - passed the database gate, leaving 33% of the backup volume used.
3. **The off-site copy** to the owner's encrypted disk was verified against the sources' manifests:
   - **the set:** 68 chunks, 7,237 files, every filedir SHA-1 right;
   - **the pgBackRest repository:** 2 chunks, 6,033 files.

   The first attempt failed on two faults, fixed in `fac126e` (see *Found*).
4. **The commit point recorded** at 21:15:20, with the exact command and the ELM baseline (the newest
   `local_psaelmsync` log entry and course completion).
5. **`commit` (run 47204655136)**, 22:34:32 to 22:35:48, after the owner's gate:
   - outbound on, and new cron on;
   - the guard shows real values: the real site admins, web services on, email not suppressed, githubsync not installed.
6. **Opened:**
   - `unrestrict-routes.sh` on `moodle-web` put back its original state, no allowlist;
   - `maintenance.php --disable` at 22:36:33.
7. **Verified:**
   - **cron:** the first 2 runs, 84 scheduled tasks and 1 ad hoc, 0 failed;
   - **ELM:** its log unchanged (test's ELM sync is disabled in its own settings);
   - **email:** a test email reached the diverted address (test's `divertallemailsto`);
   - **access:** a phone on a cellular network reached the site;
   - **backups:** the nightly backups are scheduled and unsuspended.

## Durations
- **Users:** test was already in web maintenance, so nobody lost access in the window. Legacy was frozen from 19:03:56
  until the new site opened at 22:36:33, which is 3 h 33 min.
- **Of that, about 2 h 20 min was waiting:**
  - the backup fix's build and deploy, about 55 minutes;
  - the commit gate, 1 h 19 min, while the owner was away;
  - the off-site copy's failed first attempt and its fix, about 7 minutes.
- **From the freeze to CP3,** 56 minutes, which includes the owner's own checks.
- **The commit point's machine steps**, without the detours: about 20 minutes. The off-site copy of the set (10 minutes)
  is the longest.

## Found, and what changed
| Found | Fix | Where |
|---|---|---|
| **The moodledata backup misread its own volume.** In the backup pod both NFS volumes report the same device number, and moodledata is mounted first, so busybox `df /backup` reported moodledata's 3 GiB and the run stopped for lack of space on an empty 5 GiB volume. Dev passed only because its moodledata was larger. Every nightly run on test, and on prod, would have failed the same way | `9f80c6f`: the space check and the used percentage measure `$DEST` with `stat -f`. Prod's images need a `build-exact` at `9f80c6f` or later before prod's window | `scripts/ops/moodledata-backup.sh`; §11.1 |
| **The off-site copy stopped on a published set,** whose folders are read-only: it couldn't clear the copy's own trial folder | `fac126e`: local copies are made owner-writable after extraction and before removal | `offsite-copy.sh` |
| **Crunchy's pgBackRest containers have no `find`,** so the repository's source manifest couldn't be built | `fac126e`: without `find`, the pod lists the chunk with `tar` and hashes each regular file. 34 of 34 local checks pass | `offsite-copy.sh` |
| **A reader pod on the backup volume blocks the backup Job.** The volume is ReadWriteOnce: a reader created before the hand-run backup held it on another node, and the Job's pod waited in Multi-Attach | Create the off-site reader only after the backup Job has finished, and delete it before the next 02:30 run. Pass B had that order; the runbook now states it | §13.3 |
| **The write check flags the CP3 SSO login.** The owner's SSO sign-in (not a reviewer) logs a `user_updated` with acting user 0 in the same second as its `user_loggedin`: the profile refresh from the identity provider, before the session user is set. Nothing changed in the record | Explain it, and accept it at CP3, when it matches that pattern exactly | §13.2 |
| **The site stays in maintenance after the load:** the dump carries E1's `maintenance_enabled = 'cli mode'`, which Moodle treats as web maintenance | Expected: §13.3's `maintenance.php --disable` clears it | §13.2 |
| **Two failed Jobs keep alerting:** the platform's `KubeJobFailed` alert keeps firing until a failed Job is deleted (also seen in Set B step 7) | Delete a failed backup Job once its log is saved (an approved change in test and prod) | §13.5 |
| **`reset_password.php` reads both answers from one piped input**, so the piped form failed (with no change) | Use `--username`, `--password` and `--ignore-password-policy` | CP2's temporary password |

## The bail-out window (to the end of Tuesday 8 December)
- **Every morning, weekends included,** the §13.5 checks:
  - the 02:30 pause stayed within its limits and published a usable set;
  - the backup space and the newest set's age;
  - new errors in the PHP and cron logs;
  - `reverse-precheck.sh`.
- **Site-level administration is frozen** (Q20).
- **Legacy test stays frozen and running:**
  - web 3, php 3, Galera 5 and redis 5;
  - cron and the health monitor at 0;
  - CLI maintenance on;
  - no Route.
- **Night 1 (4 December):**
  - every check passed: a 9 s pause, the database backups and the precheck;
  - **one finding:** the cron liveness probe killed two long cron runs during test's automated course backups. The
    chart fix (`cef4ea2`) was proven in dev and deployed to test the same afternoon (runbook §0.14).
- **The course flow (§10):** a course backed up from the new test must restore into legacy prod. Prod still has
  `local_githubsync` until its own E7, which doesn't affect a course backup: the plugin has no backup or restore code.
