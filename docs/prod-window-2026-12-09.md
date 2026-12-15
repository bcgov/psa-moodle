# Prod's window, 9 December 2026: 950003-prod moved to psa-moodle

**Result: committed.** At 16:29:36 Pacific, prod's two public hostnames (`learning.gww.gov.bc.ca` on the `moodle-custom`
Route and the platform hostname on `moodle-web`) began serving the new stack (psa-moodle on Crunchy Postgres) to
everyone. Legacy prod (moodle-nginx on Galera) is frozen at the freeze point and still running. A return (§14) was
possible until the bail-out window closed. It was due to close after Wednesday 16 December (5 business days, D2), but
**closed on Tuesday 15 December at 10:13 PT**, a day early, by the owner's decision after that day's clean checks.

The owner approved the window's steps as one set on 8 December (the operator checklist), made each go/no-go call (CP1
to CP3) and approved every `deploy-950003` gate. Learners had a notice; the window started at 15:00 as planned, with
the latest abort set at "not at CP3 by 19:00". The formal load test was not run (owner, 2026-12-06), and the four
remaining drills were deferred (owner, 2026-12-08, §9). All times are Pacific.

## What ran
| | |
|---|---|
| Images | `build-exact` at `ec9b44d` (prod's pinned code, the build accepted in Pass C): php `f0ca0d31…`, web `60856d16…`, cron `2be27e47…`. Ops `2ed9e9da…`, with the backup gate fix (`efc52fc`), chosen because test's 02:30 set published with it that morning |
| Chart and scripts | `deploy-950003` from `main` at `4e601d5` for every profile: `bootstrap`, `precommit`, `review` and `commit` |
| Shape | php 3, web 3, cron 1, Valkey 1; Postgres 3 instances (primary and two replicas) and the pgBackRest repository host |
| Routes | Both of prod's: `moodle-custom` (`learning.gww.gov.bc.ca`, its own certificate) and `moodle-web` |
| Legacy target | `legacy` (prod has no fixture) |

## Timeline
**Staging (09:14 to 09:28).**
- **S1:** test's 02:30 set published with the gate fix, the pair-age check passed and the integrity check was OK, so
  ops `2ed9e9da` stood for prod.
- Captured `prod-pre-e4`. The collision check passed (42 objects rendered, 0 collisions).
- **E4:** prod's pod-health-monitor to 0. Legacy's deploy workflow ("Build and Deploy to OpenShift" in
  `bcgov/moodle-nginx`) is still disabled from test's window; its other workflows run only when it calls them.
- Captured `prod-staged`. The collision check passed again.
- **`deploy-950003` `bootstrap`** (run 48360434919): Postgres and volumes, no application.
  - Crunchy's first backup Job succeeded on its fourth attempt, the start-up race known from Pass A.
- **S8:** the fence page (`maintenance-message`) to 1. It stays up through the bail-out window.
- **S15:** the temporary Route was restricted from creation. Before any data was loaded, the owner's Mac and phone on
  Wi-Fi saw the fence page, and the phone on a cellular network was refused.
- **S9, quota with the bootstrap:**
  - requests: 10,656 MiB of 32 GiB memory and 4,403m of 7 cores;
  - storage: 135,268 MiB of 144 GiB;
  - actual memory: 25.9 of 32 GiB for both stacks together, within Platform Services' condition for the overlap.
- **S7, the pre-copy of files:** run from Set C's list of 7 December. 59 files on that list had since been deleted
  from prod, so rsync exited 23 after copying the rest. The Job ended Failed and the platform's `KubeJobFailed` alert
  fired, so the Job was deleted (owner-approved) after its log was saved (see *Found*).

**A. Before the freeze (15:00 to 15:11).** Legacy cron kept running for E7.
- **A1:** captured `precutover` (T0), including both Routes' original state.
- **A2:** web maintenance on legacy (`maintenance.php --enableold`). Learners saw the maintenance page from 15:00:37.
- **A3, our own backup of prod before E7 (read-only):**
  - **the dump:** `mariadb-dump --single-transaction`, 16 s, 96 MiB. It holds all 719 tables, the same as live, and
    716 have identical rows. The other 3 (`task_log`, `logstore_standard_log`, `local_psaelmsync_runs`) only gained
    rows that cron wrote after the snapshot.
  - It loads locally with the same rows.
  - **The files:** Set C's verified copy plus the 59 files new since, with `secret/`: 60 of 60 extracted and 0
    mismatches.
  - **Referenced files:** 8,778, of which 8,775 are present. The 3 missing are the known ones.
- **A4 and A5, E7 on prod:**
  - the plugin's code (110 entries) and its rows were saved privately;
  - `uninstall_plugins.php` succeeded, and the code was removed from the php, cron and web pods;
  - `upgrade.php` (83 s) refreshed the hashes, and nothing is pending;
  - the first verify stopped on two `tool_task` settings, legacy cron's own timestamps (see *Found*). With those two
    added to the allowlist, the rerun passed: no other setting changed, and legacy cron then ran 32 tasks with 0
    failed.
- **A6:** a post-E7 recovery package (S8, 1.3 GiB) replaces Set C's for any rebuild of legacy prod.

**B. The freeze (15:13 to 15:35).**
- **E1:** CLI maintenance came on at 15:13:17.
- The tasks drained in 2 s, then E2 took cron to 0.
- Quiescence held for 5 minutes on all 5 Galera nodes (the commit counter didn't move), with 0 application connections.
- **The frozen checksums** cover **716 tables**: E7 dropped githubsync's 3 tables, as in test.
- **The final dump:** 15 s, 716 tables, identical rows (5,265,310), verified by content.
- **The referenced files:** 8,778 referenced, 8,775 present, and the same 3 known missing.
- **The copy Job** (15:22 to 15:24), from the final dump's list, resumed onto the pre-copy:
  - 8,775 files intact, 3 known missing;
  - 0 unexpected files, 0 wrong sizes, 0 wrong SHA-1s;
  - `lang/` and `secret/` identical.
- **`local-pipeline.sh prod all`:**
  - core and 454 plugins match between code and database;
  - the migration took 633 s, giving 511 tables and 5,155,312 rows, identical;
  - `compare-local` showed only the expected differences, as in test, Set B and Pass C.

**C. The load and the checks (15:38 to 16:06).**
- **CP1: go (15:38).**
- **The load:**
  - the known-gaps ConfigMap was created (3);
  - `pg_restore` took 26 s in one transaction, and the backup role's grants were checked;
  - every table's row count matched the local conversion.
- **`precommit` (run 48422484868):**
  - no upgrade needed;
  - the guard is on, and every check passed;
  - the cache is Valkey.
- **Site preparation:**
  - sessions cleared;
  - caches purged;
  - search reindexed (32 s, with 39,944 documents in the index);
  - the encryption canary decrypts.
- **The owner's checks at CP2:** the owner signed in as the reviewer admin, with a temporary password set only for CP2.
  The original password hash was put back afterwards (an exact match), and that account's sessions were deleted.
  - The first try showed the fence page: the browser had cached it at `/` from the morning's S15 check (see *Found*). A
    hard reload fixed it.
- **CP2: go (15:54).**
- **`review` (run 48425386756):**
  - the HTTPS policy is present, and the app's SMTP policy is absent;
  - the new cron is at 0;
  - wwwroot is `https://learning.gww.gov.bc.ca`.
- `restrict-routes.sh` restricted both Routes, then **E3 at 15:59:33** pointed both at `psa-moodle-web`, with the
  timeout at 900 s. Both certificates were byte-identical before and after.

**CP3 checks (16:00 to 16:06).**
- A phone on a cellular network was refused.
- **SSO** completed its round trip on `learning.gww.gov.bc.ca`. It ended at Moodle's maintenance page, because the
  owner's SSO account isn't a reviewer admin while the guard is on.
- `reviewer-write-check.sql` found 2 events outside the reviewers, both from those SSO sign-ins (the known profile
  refresh, as in test).
- The guard check (`--expect=on`) passed.
- **CP3: go (16:06).**

**D. The commit point (16:06 to 16:30).**
1. **Named pgBackRest full backup** `20261209-230651F`: 43 s and 237 MiB, annotated as the window's.
2. **The moodledata backup by hand** (16:07 to 16:10):
   - published set `rp-set-20261209T230752Z-1`, paired with the restore point at 16:08:01;
   - **paused writers for 122 s** (drain 9 s, capture 113 s);
   - copied 8,775 files (the first, full set);
   - passed the database gate against `20261209-230651F`, leaving 29% of the backup volume used.

   While it paused, both hostnames showed the backup's own pause page instead of the maintenance page (see *Found*).
3. **The off-site copy** to the owner's encrypted disk (16:11 to 16:26), verified against the sources' manifests:
   - **the set:** 68 chunks, 8,779 files, every filedir SHA-1 right. Chunk 5's first stream arrived truncated, and the
     script fetched it again, as designed;
   - **the pgBackRest repository:** 2 chunks, 328 files, including the named full.

   The reader pod was created only after the backup Job finished, and deleted afterwards.
4. **The commit point recorded** at 16:26:47, with the exact command and the ELM baseline (the newest
   `local_psaelmsync` log entry and course completion).
5. **`commit` (run 48430525876)**, finished at 16:29:06, after the owner's gate:
   - outbound on, and new cron on;
   - the guard shows real values: the real site admins, web services on, email not suppressed, ELM sync and both of
     its tasks enabled, githubsync not installed.
6. **Opened:**
   - `unrestrict-routes.sh` on both Routes put back their original state, no allowlist;
   - `maintenance.php --disable` at 16:29:36.
7. **Verified:**
   - **access:** both hostnames serve the new stack to anyone, and a phone on 5G reached the site;
   - **cron:** 77 tasks since the commit point, 0 failed, and no pod restarts;
   - **ELM:** the first real sync ran on the new stack at 16:28 and wrote 4 log entries;
   - **email:** a test email reached the owner's own account (see *Found*);
   - **backups:** the nightly backups are scheduled and unsuspended, the first at 02:30 on 10 December.

## Durations
- **Learners:** the maintenance page from 15:00:37 to 16:29:36, which is **1 h 29 min**. Test took 3 h 33 min, mostly
  waiting.
- **Legacy frozen** (E1) at 15:13:17, so 1 h 16 min from the freeze to the open site.
- **From the freeze to CP3,** 53 minutes, which includes the owner's own checks.
- **Block A** (dump, files and E7, before the freeze): 11 minutes.
- **The commit point's machine steps:** 23 minutes. The off-site copy (14.5 minutes for 3.0 GiB and 0.6 GiB) is the
  longest.
- **The three gates in the window** each took under 2 minutes, and nothing in the window needed a fix and a rebuild.

## Found, and what changed
| Found | Fix | Where |
|---|---|---|
| **The pre-copy's list was two days old.** 59 files on Set C's list of 7 December had been deleted from prod since (no row referenced them), so the pre-copy's rsync exited 23 after copying everything else. The Job ended Failed and the platform's `KubeJobFailed` alert fired | The window's copy Job, from the final dump's list, resumed onto the pre-copy and verified all 8,775. The failed Job was deleted after its log was saved. Next time, build the pre-copy's list on the day, or expect exit 23 | S7 |
| **The page checks stopped on a redirect.** `learning.gww.gov.bc.ca` forces login, so an anonymous request for `/` gets a 303 to `/login/index.php`. A2's check saw the 303, not the maintenance page one redirect later | Checked by hand, then the window's page checks (A2 and E1) follow redirects | The operator's window scripts |
| **E7's verify flagged legacy cron's own timestamps.** Prod's cron keeps running between E7's save and its verify, and `tool_task` `lastcronstart` and `lastcroninterval` change on every run | Both added to the live E7 allowlist; the rerun passed. `local-pipeline.sh`'s check needs no change: no cron runs locally | E7 (live) |
| **The browser had cached the fence page.** The fence page sends `Last-Modified` and no `Cache-Control`, so after the morning's S15 check the browser kept serving it at `/` during CP2 | A hard reload fixed it. **To do:** serve the fence page with `Cache-Control: no-store` | The fence page (`maintenance-message`) |
| **The CP3 SSO check ends at a maintenance page.** While the guard is on, only reviewer admins can use the site, so a non-reviewer's SSO sign-in ends at Moodle's 503 maintenance page | Expected: the round trip is the evidence. **To do:** find where the page's wording ("Page unavailable") comes from | §13.2 |
| **The hand-run backup shows the pause page.** During the commit point's backup, both hostnames showed "Nightly backup in progress" for about 2 minutes instead of the maintenance page | Expected: the pause covers every request. Tell the owner before running it; the wording could drop "Nightly" | §13.3 |
| **Prod doesn't divert mail.** Test has `divertallemailsto`; prod doesn't, so the window's test email reaches the recipient account's real address. The first one went to the reviewer admin's address | The second went to the owner's own account and arrived. Send the test email to the operator's own account, after checking its address read-only | §13.3 |
| **CP2's password generator exited 141.** `tr` from `/dev/urandom` into `head` gets SIGPIPE under `pipefail`. It stopped before any change | Generate the temporary password with `openssl rand` | CP2's temporary password |

## The bail-out window (planned to the end of Wednesday 16 December; closed Tuesday 15 December, 10:13 PT)
- **Every morning, weekends included,** the §13.5 checks:
  - the 02:30 pause stayed within its limits and published a usable set;
  - the backup space and the newest set's age;
  - new errors in the PHP and cron logs;
  - `reverse-precheck.sh`.
- **Site-level administration is frozen** (Q20).
- **Legacy prod stays frozen and running:**
  - web 3, php 3, Galera 5 and redis 5;
  - cron and the health monitor at 0;
  - CLI maintenance on;
  - the fence page up, and no Route to legacy.
- **The deferred drills** run on prod's copy in dev during this window: backup-pause edge cases and Valkey faults. Then
  the copy is deleted (S16). Abandonment and Pass B-HA still wait.
- **The course flow (§10):** E7 has removed `local_githubsync` from both test and prod. Their Moodle builds still differ,
  as they did in legacy, because each runs its own pinned code: test is on `2024100711.03` (Build 20260519) and prod on
  `2024100711.04` (Build 20260525). `.mbz` courses still move test → prod, because prod isn't the older one. Bringing
  test to prod's build, as `CLAUDE.md` asks, is a separate change for test, with its own window.
