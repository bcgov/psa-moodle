# Moodle security update: 4.5.11+ → 4.5.17 (950003 test and prod)

**Status: DRAFT plan, Tuesday 15 December 2026.** Nothing is built or deployed. Each cluster step, push and workflow run
needs the owner's go. Times are Pacific.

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
| PHP 8.3.37, nginx, Valkey, Postgres 15 | | unchanged |

- **Test comes back into line.** It moves from `.03` to 4.5.17 with prod, so `.mbz` course moves keep working.
- **The database upgrade is light.**
  - Core has one step after prod's version (`2024100711.05`: H5P content dependencies rebuilt lazily).
  - `enrol_database` and `mod_hvp` have their own small steps; hvp's adds an index.
- **psaelmsync is a separate release (next week).**
  - Upstream is 24 commits and about 1,250 lines past prod's pin, including its own August security fixes (stored
    XSS in the dashboard, signed manual-intake payloads, stray webroot files).
  - H1 doesn't apply cleanly on top of upstream (`lib.php` and `manual-intake.php`), so it needs a port.
  - The release will be tested in dev against the ELM mock, and it retires H1.
  - Keeping it out of this window leaves the urgent core update small.

## 3. Tooling changes (in this repository; local tests and lint first, pushed on the owner's go)

Done locally on 15 Dec, not committed:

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
     them admins, and `upgrade.php` ends with `get_admin()`), a running php pod shows CLI maintenance, and the version
     check pod reports the database at `upgrade_from` with newer code and an upgrade pending. `upgrade_from` is refused
     with any other profile.
   - Helm's timeout is 75 minutes for this profile (the job's 90); the Job's log is printed whatever the outcome (the Job
     carries the run's ID, so another run's Job is never shown as this one's); the verify step requires this run's Job
     to have succeeded and cron at 0, then runs the usual guard and cache checks.
   - actionlint, shellcheck (0.11) and yamllint pass locally.
5. **Found on the way (for the NetworkPolicy review, §12 step 6):** the deploy workflow's version-check pod (`oc run`)
   carries no psa-moodle labels, so it reaches Postgres only through legacy's namespace-wide `allow-all-internal`
   policy. Removing that policy would break every deploy's version check; label the pod or add a rule first.

## 4. The window (test, then prod; each with its own go)

**Before:**
- A recovery set taken on demand: a Job from the nightly `moodledata-backup` CronJob (restore point plus files,
  verified).
- It has to run before maintenance is on, because the backup skips while `climaintenance.html` exists.
- The fence page (`maintenance-message`) is scaled back to 1. The rollback's `fenced` deploy points the Routes at it.

| Step | Action | Check |
|---|---|---|
| W1 | `admin/cli/maintenance.php --enable` (CLI maintenance: writes `climaintenance.html`, which the upgrade Job requires), then wait for running tasks to finish | Public pages show the maintenance page; no cron or ad hoc PHP processes |
| W2 | `pg_dump -Fc` of the database (prod about 90 MB) into the private run folder, with a SHA-256 taken in the pod | Checksums match locally; `pg_restore --list` reads it |
| W3 | `deploy-950003` profile `upgrade`, new digests, `upgrade_from` = the version recorded before W1 (test `2024100711.03`, prod `2024100711.04`) | The Job's log ends `OK: database at 2024100717.00`; nothing pending |
| W4 | `review` profile, same digests (HTTPS out for SSO; outbound still off, so only the reviewer admins are admins). Then `maintenance.php --enableold` and delete `climaintenance.html` (in that order, so the site is never open) | Only admins get in |
| W5 | Checks, below | All pass |
| W6 | `commit` profile, same digests (outbound and cron on, nightly set scheduled), still in web maintenance. Test email to the owner (id 69); run the psaelmsync task once | Email arrives; the task's log is clean |
| **GNG** | **Go/no-go: reopen?** | |
| W7 | `maintenance.php --disable` | Both hostnames 200 for users; the next cron run is clean |

**W5 checks:**
- Admin notifications: no plugin missing from disk, nothing to upgrade.
- SSO sign-in.
- Open a course with H5P content (both `mod_hvp` and core H5P), a quiz and an assignment.
- Back up one course to `.mbz` and restore it.
- (W6, once outbound is on: the psaelmsync task and the test email.)

**Rollback:** written now, rehearsed in dev.
- **Before reopening:**
  1. `deploy-950003` `fenced` with the old digests (prod php `eee36da0`, cron `c2022e59`).
  2. Drop and recreate the `moodle` database.
  3. `pg_restore` W2's dump, then `scripts/ops/backup-role-grants.sql`, as in the cutover's §13.2.
  4. Purge caches; the `precommit` or `commit` profile with the old digests.
- moodledata needs nothing: a point upgrade changes only caches there.
- No data is lost, because W2 was taken in maintenance.
- pgBackRest (the on-demand set's restore point) is the second line.
- **After reopening:** fix forward. Rolling back would lose what users have written since.

**Expected outage:** 30 to 45 minutes per environment; the dev rehearsal gives the real figure. Prod's window runs
after hours, before the nightly backup at about 01:30.

## 5. Rehearsal in dev first (prod's copy)

- Dev's psa-moodle holds prod's data at prod's version (`2024100711.04`) on prod's pre-H1 images. That is as close
  to prod as it gets.
- Run the whole window there, then **the rollback** (old digests plus `pg_restore`), then the upgrade again.
- This proves the rollback and times every step.
- Afterwards, S16: delete prod's copy in dev.
- Dev has no fence page since legacy dev's deletion. Its rehearsal fences with the chart's Route only, or with a
  fence page restored for the rehearsal.

## 6. Timeline

| Day | Work |
|---|---|
| Tue 15 Dec | This plan; tooling changes (§3) locally |
| Wed 16 Dec | Push; build and scan the release images; dev rehearsal including the rollback. Legacy test and prod deletion (its own go) |
| Thu 17 Dec | Test window (morning); prod window (evening, after hours) |
| Fri 18 Dec | Buffer; S16 (delete prod's copy in dev) |
| Mon 21 to Wed 23 Dec | psaelmsync release (upstream plus H1 port, version bump): dev, test, prod; H1 retired |

## 7. January: Moodle 5.3 needs PostgreSQL 17

From moodledev.io's release pages:
- **Moodle 5.3** (released 5 Oct 2026) needs:
  - **PHP 8.3 or later**: psa-moodle runs 8.3.37.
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

## 8. Decisions for the owner

1. Ship `mod_hvp` 1.28.5 with core (recommended), or core alone.
2. Keep psaelmsync for its own release next week (recommended).
3. Window times: test Thursday morning, prod Thursday evening.
