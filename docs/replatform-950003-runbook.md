# Runbook: replatform 950003 from moodle-nginx to psa-moodle

> **Status, 2026-12-23: the replatform is done. What remains is the close-out (§12, steps 5 to 10).**
> - **Test** moved to psa-moodle on 2026-12-03 ([test-window-2026-12-03.md](test-window-2026-12-03.md)), and **prod** on
>   2026-12-09 at 16:29 PT, after learners saw the maintenance page for 1 h 29 min
>   ([prod-window-2026-12-09.md](prod-window-2026-12-09.md)). Both bail-out windows are closed: test's after 8 December,
>   prod's on 15 December at 10:13 PT, a day early (§11.3). The return to legacy (§14) is no longer available.
> - **Legacy is decommissioned** (§12, steps 1 to 4). Its unreferenced files were archived privately, then its objects
>   were deleted by name: dev's on 2026-12-15, test's and prod's on 2026-12-16.
> - **Test and prod run one build:** Moodle 4.5.17 with `mod_hvp` 1.28.5 (2026-12-17) on PHP 8.3.38 (2026-12-21)
>   ([moodle-security-update-4.5.17.md](moodle-security-update-4.5.17.md)). H1 is psaelmsync commit `071eb19` on prod's
>   own 1.7.4 (2026-12-22), and the next build's target is `release-4.5.17-h1`.
> - **Dev is empty.** Prod's copy was deleted on 2026-12-23 (S16). Only the ELM mock, the fence page and the deploy
>   account remain.
> - **Prod's temporary quota is returned** (D1, 2026-12-23): 4 cores, 32 GiB and 96 GiB again (§12 step 7).
> - **ad4087 (Gold) is released** by the owner. **a58ce1 is kept for now** for experiments expected shortly (owner,
>   2026-12-23), so its retirement waits (§12 step 8).
> - **Open, each with its own approval:**
>   - the NetworkPolicy review;
>   - adopt the public Routes into the chart;
>   - archive moodle-nginx;
>   - the recovery proof before `ops/replatform/` is deleted;
>   - test's third Postgres instance (G3);
>   - `README.md` and `CLAUDE.md` (all §12).
> - **From §9, still open:** Pass B-HA (failover and evictions). The load test was waived (2026-12-06). The
>   abandoned-return drills no longer apply, because legacy is gone.
> - **January:** psaelmsync's upstream changes, then PostgreSQL 17 and Moodle 5.3. They are rehearsed on a fresh copy of
>   prod together with the deferred backup-pause and Valkey drills (moodle-security-update-4.5.17.md §7; §16,
>   2026-12-21 and 22).
>
> **History.** Pass C for prod was done on 2026-12-07 (§0.14). Prod's window ran without the formal load test
> (2026-12-06) and with the four remaining drills deferred (§9).
>
> **DRAFT v1.6 in progress, 2026-12-01.** v1.6 answers the review of v1.5
> ([replatform-950003-v15-review.md](replatform-950003-v15-review.md), V1501–V1508, §0.14). Every finding is changed and
> tested locally, and the cluster parts are checked read-only in dev. **Set A's drills all passed** in 950003-dev
> (2026-11-30 to 12-01; §9 evidence matrix). Next: Pass C for test. Earlier:
> **Pass B run 2 passed what it ran in 950003-dev:** the cutover through its commit point, live use, and a full return to
> legacy, with no data lost. v1.5 fixes what it found (§0.13, [passb-run-2.md](passb-run-2.md)).
> **Pass A is complete in 950003-dev** and every exercise passed (§0.10). v1.3
> answered the ninth review ([replatform-950003-v12-review.md](replatform-950003-v12-review.md), V1201–V1209, §0.11)
> and built **sessions in Postgres with Valkey as Moodle's cache**. v1.4 fixes what a **self-review** of v1.3 found
> ([replatform-950003-v13-review.md](replatform-950003-v13-review.md), V1301–V1316, §0.12; *not independent*), each
> fix tested locally against the exact prod build. Next: a fresh `build-exact`, then Pass B. Phase 0 (read-only, 2026-11-18) and Phase 1's local work are done. v1.1 answered
> the eighth review ([replatform-950003-v10-review.md](replatform-950003-v10-review.md), V1001–V1014, §0.9): every
> finding is fixed in code and tested locally; the parts only a cluster can prove are listed for Pass A and Pass B.
> **Phase 2 has started in 950003-dev: Pass A's empty install is running beside legacy** (2026-11-26, §9). Every
> cluster change so far was owner-approved, and all of it is in **950003-dev**: legacy's missing `redis-proxy` Service
> restored and the recovery-package restart proof (§8.3); two unmounted 2021 PVCs deleted; the `psa-moodle-deployer`
> account; and the Pass A release, installed on the fifth attempt: two earlier attempts stopped before touching the
> cluster, and two partial installs were undone, with legacy dev matching its capture each time (§9). Until test's window
> on 2026-12-03, no step of this runbook's cutover had changed test or prod; prod is still unchanged by it.
> v0.2 answered the first review ([replatform-950003-review.md](replatform-950003-review.md), R1–R12, §0).
> v0.3 added facts from the 2026-11-18 prod mojibake window (§0.1).
> v0.4 answered the second review ([replatform-950003-rollback-review.md](replatform-950003-rollback-review.md),
> RB01–RB14), added the Phase 0 findings ([replatform-950003-phase0-findings.md](replatform-950003-phase0-findings.md)) and
> recorded the owner's decisions D1–D3 and O1–O4 (§0.2).
> v0.5 answered the third review ([replatform-950003-v04-review.md](replatform-950003-v04-review.md), DR01–DR09, §0.3).
> v0.6 answered the fourth review ([replatform-950003-v05-review.md](replatform-950003-v05-review.md), V501–V508, §0.4).
> v0.7 answered the fifth review ([replatform-950003-v06-review.md](replatform-950003-v06-review.md), V601–V605, §0.5),
> which cleared **Phase 1 preparation to start**.
> v0.8 answered the sixth review ([replatform-950003-v07-review.md](replatform-950003-v07-review.md), V701–V705, §0.6).
> v0.9 answered the seventh review ([replatform-950003-v08-review.md](replatform-950003-v08-review.md), V801–V806, §0.7).
> v1.0 reported Phase 1's implementation (§0.8).
> **v1.1 answers the eighth review** (V1001–V1014 and a backup-alert correction, §0.9), with five more defects found
> while fixing them.
> **v1.2 reports Pass A** (§0.10): its results, the defects it found, the follow-ups done, the owner's session and cache
> decision, the performance bar and how it will be tested.
> **v1.3 answers the ninth review** (§0.11): the session and cache change built, the backup lock moved out of Moodle's
> key space, session clearing on every restore and cutover, a CP3 profile that can complete SSO, the rehearsal states
> rendered with their storage and compute, and the load test specified with its platform gate.
> **v1.4 answers a self-review of v1.3** (§0.12): session caches moved to Valkey so they can't go stale, a real Valkey
> health check, PHP memory to legacy's 2048M, moodledata out of PHP's code cache, the load test's path and comparison
> made workable, and three overstated claims corrected.
> It supersedes the "request a new project set" direction in `README.md` (Current direction) and
> `docs/quota-request.md`. The plan is to replatform **inside** the existing 950003 namespaces on Silver, using their existing
> quota plus one temporary increase for prod, then release ad4087 (Gold) and retire a58ce1.

---

## How to review this document (reviewers start here)

This is a plan to replace the live Moodle stack in OpenShift project set **950003** (BC Gov Silver).
The service owner is cautious and wants a plan that cannot strand them.

**The core promise (v0.4).**
- **Before the commit point, every step is reversible with zero data loss.** Rolling back never depends on the new stack
  still working (S13).
- **The commit point (S11) is the first action that can produce an external effect.** Until then, no copy of real data has
  been able to email anyone or send anything to ELM.
- **After the commit point, going back is not a switch.** It is a planned reverse migration (§14), with its own window,
  checks, commit point and ELM reconciliation. It is available for a short, fixed window: 3 business days for test, 5 for
  prod. The frozen legacy database is never written, so a failed return cannot strand us.

**Please try to break this promise.**

**If you reviewed v1.4,** start at §0.13 (Pass B run 2's fixes). **If you reviewed v1.3,** start at §0.12. v1.4 answers a **self-review** (no independent reviewer was available), so
please re-check its findings as well as their fixes. The questions are at the end of §0.12.

**If you reviewed v1.2,** start at §0.11: check that each of V1201–V1209 is resolved by the code and tests listed
there, then review the session and cache implementation itself (the review asked for one), the rehearsal states and
the load-test specification. The questions for this round are at the end of §0.11.

**If you reviewed v1.1,** start at §0.10: Pass A's results and what it found, then the owner's decision on sessions
and caches (proposed, not built) and the performance plan. The questions for this round are at the end of §0.10.

**If you reviewed v1.0,** check first that each of V1001–V1014 is resolved by the code and tests listed in §0.9, and
that the five further defects found while fixing them (§0.9) are really fixed. Then re-check the disposition: is a
narrowly scoped empty Pass A now safe to start?

**If you reviewed v0.9,** this round is different: the plan now has working code behind it. Check first that the code
does what §8 says it does (the paths are in §0.8), then whether Phase 1 is complete enough to start Phase 2's first dev
step (Pass A, an empty install). Then, as before, try to break the promise. (Earlier findings: V801–V806 in §0.7,
V701–V705 in §0.6, V601–V605 in §0.5, V501–V508 in §0.4, DR01–DR09 in §0.3, RB01–RB14 in §0.2.)

Look especially for:

1. **Writes to the legacy data.** Any step that writes to the 950003-test or 950003-prod legacy database or moodledata,
   other than the exceptions allowed in §3.
2. **Shared-namespace interference.** Any way the new stack, running beside legacy in the same namespace, could change,
   delete, select or take traffic from a legacy object, or the reverse. Consider name collisions, label selectors,
   NetworkPolicies (including the union with existing namespace-wide policies), Services, Routes, quota exhaustion, and
   legacy automation.
3. **Outbound leaks.** Any way a copy of real data could reach the outside world before the commit point: email, the ELM
   completion POST, ELM/CData reads, the GitHub sync, web services or SSO.
4. **Rollback gaps.** A step without an undo; an undo that is never rehearsed; an undo that depends on the legacy deploy
   pipeline (no deploy has completed since May 2026); an undo that needs the new stack to be healthy; or an undo that does
   not fit in quota.
5. **Quota.** Arithmetic that doesn't add up. Include operator-generated sidecars, rollout surge and backup Jobs, and
   remember that time-bound pods have their own quota (§5.4).
6. **Platform conflicts.** Anything that contradicts the BC Gov platform docs (`../platform-developer-docs/src/docs/`).
7. **Moodle migration pitfalls.** For example `tool_dbtransfer` behaviour, the table-prefix change, MUC configuration, file
   paths stored in the database, plugin versions, wwwroot handling, collation differences, or maintenance-mode semantics.
8. **Stale facts.** Anything in §5 that you think is wrong or out of date.

**How to report.** Use one line per finding:
`ID | severity (blocker / major / minor) | section and step | concrete failure scenario | suggested change`.

**Desk review by default.** Ground truth is this repository, `../moodle-nginx` and `../platform-developer-docs`. Read-only
cluster inspection only with the owner's permission for that review; never change anything. Facts taken from live cluster
inspection are dated in §5.

---

## 0. Changes from v0.1 (first review)

v0.4 replaced two of these v0.2 designs: R4's `RENAME TABLE` swap (now D3) and R6's scaling of legacy Redis (now D1).
§0.2 explains both.

| Finding | What changed | Where |
|---|---|---|
| R1 outbound and cron enabled before CP2 | Cron, email and integrations stay off through CP3. Turning them on **is** the commit point. Every rollback stops the new stack's processing first. | S4, S11, §13.3, §14 |
| R2 ELM observer POSTs directly | Fail-closed guard in `config.openshift.php`: `forced_plugin_settings` replaces every ELM URL and token, plus `noemailever` and web services off. Local copies run on a Podman network with no internet. Rehearsal proves it with a deliberate course completion. GitHub sync is removed from acceptance (unused). | S4, C5, §8.2, §8.4 |
| R3 web maintenance doesn't stop all writers | Freeze uses CLI maintenance (`maintenance.php --enable`), drains running tasks, then proves quiescence before the final dump and file copy. The legacy wrapper (`--wait`) is never used. | §5.10, §13.1 |
| R4 reverse import destroyed the frozen baseline | Reverse import goes into a **separate** database (`moodle_bailout`); the frozen `moodle` database is never written. *(v0.4: the swap is replaced by a configuration switch, D3.)* | S1, §14 |
| R5 build alignment | Each environment's new image is pinned to the exact code its legacy side runs (test `.03`, prod `.04`). Plugins are pinned to identical code. The pipeline never upgrades a copy; it stops on any mismatch. Test is aligned to prod only after both bail-out windows close. | S7, C10, §8.2, §10 |
| R6 reverse scaling and quota | Quota is sized from admitted pod resources, including Crunchy sidecars, rollout surge and backup Jobs. *(v0.4: legacy dependencies are no longer scaled down, D1.)* | §5.4, §11.2, §13.4 |
| R7 wwwroot redirect | CP2 checks run with wwwroot on the temporary host. wwwroot and the Routes switch together afterwards. Every check confirms which stack answered (a response header). | C12, §13.2 |
| R8 two prod Routes | Both prod Routes are switched and undone together. Certificates are preserved; the 900 s timeout is set explicitly; exact undo patches are saved. | §5.7, §13.2 |
| R9 legacy automation touches all Routes | Pausing legacy automation is mandatory before coexistence in any namespace. Restoration conditions are written down. | E4, §5.5, §9 |
| R10 backups before reopening | Working backups and a demonstrated combined restore are required **before** reopening. *(v0.4 tightens this, RB10.)* | S12, §13.3, §15 |
| R11 SMTP egress for backup Jobs only | Chart change C9: SMTP egress for php and cron, present only when outbound is on. | C9, §8.1 |
| R12 row counts are not proof | Per-table content hashes from frozen baselines, with documented expected differences. Files are checked by SHA-1 against their content-hash names. The reverse direction is checked the same way. | §8.3, §8.4, §15 |

## 0.1 Changes in v0.3 (facts from the 2026-11-18 prod mojibake window)

| Fact | What changed | Where |
|---|---|---|
| The weekly legacy deploy comes from `scheduled-rebuild.yml`, not `build.yml`. It was **disabled** on 2026-11-18. | E4 names both workflows | §3 E4, §5.5, §9 |
| **26 columns in prod are binary-typed** where Moodle defines text. Every census and comparison must cover binary types. | Schema check expects them; `compare-content.sh` normalises them | §5.2, §8.3, §8.4, §15 |
| **Prod mojibake is fixed** (80,726 values). There's a new post-fix baseline dump, and three explained exceptions remain. | Phase 1 uses the new baseline | §5.12, §15 |
| Test's mojibake count (51) re-checked over all column types: unchanged | | §5.12 |
| Maintenance behaviour verified live in prod | | §5.10, §13.1 |
| `search_simpledb_index` is derived data | Rebuilt after a copy, never compared | §8.3, §15 |

## 0.2 Changes in v0.4

### Owner decisions (2026-11-23)
| ID | Decision | Where |
|---|---|---|
| **D1** | **One temporary quota request for prod, covering CPU and storage** (platform docs Example 3). Legacy Redis, Sentinel, redis-proxy, php and web **stay running** through the bail-out window, in maintenance with cron at 0. There is no Redis cold start in any rollback or return. Test and dev fit their current quota. | S1 E2, §1, §5.4, §11 |
| **D2** | **Before the commit point: a firm, lossless rollback. After it: going back is a second migration** with its own window, checks, commit point and ELM reconciliation. The bail-out windows are **3 business days for test and 5 for prod**. | Promise, §4, §14, Q9 |
| **D3** | **Return data by loading `moodle_bailout`, then switching legacy `config.php` to it** (legacy php and cron restart). The frozen `moodle` database is never written. No `RENAME TABLE`. | S1 E5, S8, §8.3, §14 |
| **O1** | **Copy only files referenced by the `files` table** (prod 2.93 GiB of 8.4 GiB on disk). Legacy keeps every file until decommission; the unreferenced set is archived privately before decommission and investigated only if someone reports missing content. | §5.3, §8.3, §12 |
| **O2** | ~~GitHub sync's nightly task: leave it in legacy.~~ *Superseded on 2026-11-23 by G1: uninstall the plugin (§0.4).* | §5.9, §8.2 |
| **O3** | **Test's automated course backups: checked read-only on 2026-11-23.** They have failed since 2026-05-20 because the destination directory doesn't exist. Leave the fix to the replatform; the course developers are told (Q21). | §5.12, §10 |
| **O4** | **Drop the prod trigger `trg_log_completion_criteria_delete` on the new stack.** It is not recreated; its log history stays in the archived dumps. | §5.2, §8.3 |

### Second review (RB01–RB14)
| Finding | What changed | Where |
|---|---|---|
| RB01 the prod trigger blocks the `RENAME TABLE` swap | Swap removed. The return switches legacy's database name (D3). The trigger is dropped on the new stack (O4). The prod schema, trigger included, is in the rehearsal fixture. | E5, §8.3, §8.4, §14 |
| RB02 caches purged before Redis restored; legacy reopened before validation | Legacy Redis never stops (D1). The return validates legacy with learners and cron fenced out. Reopening legacy is a separate, final approval, and the undo boundary before it is defined. | §13.4, §14 |
| RB03 rollback needs the failing new application | New rule S13: fence the new stack with infrastructure only (Routes, scale-to-0, `PostgresCluster.spec.shutdown`, a deny NetworkPolicy). There is a recovery decision table. Rehearsals cover new PHP down, Postgres down, a failed rollout, and resuming the new site after an abandoned return. | S13, §13.4, §14, §9 |
| RB04 Redis/Sentinel topology; no probes; "scale to 0" isn't a procedure | Legacy dependencies keep running (D1). The new stack is reduced controller by controller (Deployments, Crunchy shutdown, HPA min = max), with quota measured in each state. | §5.5, §11.2, §13.4 |
| RB05 `xact_commit` is not a write fence | Fence writers first, drain, then inspect `pg_stat_activity` against an explicit allowlist. Counters are supporting evidence only. | §14.1 |
| RB06 unconditional `--disable` changes test's state | New rule S14: record each environment's starting state and restore exactly that. Test goes back to web maintenance behind a Route fence, with no interval open to everyone. | S14, §13.1, §13.4 |
| RB07 legacy moodledata capacity; durable dataroot state | Budget and monitor file growth (prod has 3.68 GiB free on its moodledata volume) with a reserve. `lang/`, `secret/` and other durable dataroot items are inventoried and handled explicitly. | §5.3, §8.3, §14.4 |
| RB08 collation and unique-key incompatibility | The reverse conversion stops on any unique-key conflict, and the owner decides how to reconcile it. Accent-distinct tags are a rehearsal case. The zero-loss claim is qualified. | §4, §8.4, §14.2 |
| RB09 legacy pods may not restart without the pipeline | S8 adds a legacy recovery package (images by digest, code PVC, configuration, manifests), and dev proves that fresh legacy pods start from it. D3 depends on this. | S8, §8.3, §9 |
| RB10 a green Job is not a recovery set | S12 now requires named recovery sets, artifacts verified by reading them, off-site availability evidence and a measured restore. File backups use supported tooling, not snapshots. The snapshot script must fail loudly. | S12, C8, C16, §15 |
| RB11 ELM side effects; where the commit boundary is | The commit point is the first outbound-capable action, recorded before it runs. Acceptance uses synthetic records with a cleanup plan. ELM reconciliation is part of §14 and of the last resort (Q19). | S11, §13.3, §14, §15 |
| RB12 the new deploy workflow runs `upgrade.php` automatically | C13: migration mode has no automatic upgrade and no automatic deploy to 950003; images are pinned. The workflow is part of the E4 freeze. | E4, C13 |
| RB13 the import could escape `moodle_bailout` | Single-database dump with no `USE` or `CREATE DATABASE`, validated before use. Import account with privileges on `moodle_bailout` only. Rehearsal proves out-of-scope SQL is denied. | §8.3, §14.2–14.3 |
| RB14 `externalEgress=off` also cuts ops API access | C15 separates application internet egress from ops jobs' Kubernetes API access. | C15, §8.1 |
| Also: no conversion runtime; `ops/replatform/` doesn't exist | C14: a conversion image with both MariaDB and Postgres drivers. All recovery artifacts exist before any window. | C14, §8.3 |

### Phase 0 facts (2026-11-18, read-only)
The only name collision is `Service php`. The aggregate storage quota is the binding limit, and time-bound pods have
separate quota. There are no legacy HPAs. All web-service tokens belong to the mobile app. The custom webroot scripts are
unused. Legacy alerts go only to Rocket.Chat, which is discontinued. GitHub sync's task runs nightly. Moodle needs `unoconv`
and Ghostscript. There are 19 site admins in prod. Prod's files are 2.93 GiB referenced out of 8.4 GiB on disk. Images go to
the Artifactory repository `m950-learning`. Details are in §5, §6 and the findings document.
Two later facts (2026-11-20): psa-moodle's CI has never deployed or pushed (its secrets aren't set), and a58ce1-dev's Helm
release records are gone.

## 0.3 Changes in v0.5 (third review, 2026-11-23)

The owner accepted all nine findings and both procedure points on 2026-11-23.

| Finding | What changed | Where |
|---|---|---|
| DR01 the application account has no rights on `moodle_bailout` | The handover grants `moodle@%` privileges on `moodle_bailout.*` and proves php can connect with them before anything switches. The undo revokes them. | E5, §8.3, §14.6 |
| DR02 php and cron use separate config files | Both choose their database from the `DB_NAME` environment variable. The handover sets it on **both** Deployments, and on every other consumer in a reviewed inventory, then checks each pod's effective database. | §5.5, §8.3, §14.6 |
| DR03 GitHub sync's manual sync page and file editor bypass the guard | The stored GitHub credential had long since expired (owner, 2026-11-23). Every copy also blanks it. Acceptance proves both paths fail before the commit point. | S4, §5.9, §8.2, §8.3, §8.4, §15 |
| DR04 a deny-all policy can't override existing allows; the fence shut Postgres before the dump | S13 now defines two procedures: a **writer fence**, which keeps the database up for extraction, and a **full shutdown**. Nothing relies on a deny-all policy. | S13, §8.1, §8.3, §13.4, §14.1 |
| DR05 legacy backups keep targeting `moodle` after a return | The handover retargets legacy's database backup to `moodle_bailout`. A verified recovery set of the returned data is required before legacy reopens. | E5, §14.6, §14.8, §15 |
| DR06 the ELM plugin sends before it logs | Reconciliation compares ELM's records with Moodle's completion records as well as the local log, and handles interrupted requests. | §5.9, §8.3, §14.1, §14.9 |
| DR07 backup Jobs count against long-running quota | §5.4 corrected; Pass A measures each pod in the quota class it is actually charged to; the quota draft budgets backup Jobs | §5.4, §9, §11.1 |
| DR08 web maintenance admits all 19 site admins | New rule S15: before the commit point, every Route that reaches a copy is IP-restricted to named reviewers. Acceptance uses synthetic data, and a log check proves nobody else wrote. | S15, §13.2, §15 |
| DR09 SSO can't work through a temporary admin Route | Validation uses the **public** hostnames, IP-restricted (S15), so SSO callbacks stay valid. The admin-check Route is removed. | S15, §8.3, §13.4, §14.7 |
| Distinct state captures | Two immutable named captures, `precutover` and `prereturn`; every restore names the one it uses | S14, §13, §14 |
| Off-site timing | The off-site copy for S12 is the owner's copy on the encrypted laptop disk, made and checksum-verified inside the window (owner decision) | S12, §13.3, §14.8, Q11 |
| Stale facts | Test's health monitor is manual (2026-11-23); legacy test and prod web run `web-security-patch` images by digest; test may stay in web maintenance with no deadline | §5.5, §5.10, §6, §16 |

## 0.4 Changes in v0.6 (fourth review, 2026-11-23)

### Owner decisions on the fourth review
| ID | Decision | Where |
|---|---|---|
| G1 | **Uninstall `local_githubsync`** from legacy test and prod, with Moodle's own CLI, in the same week, before any coexistence starts (new exception E7). The new image is built without it, so the code stays identical on both sides (S7). Until E7 is done in an environment, copies of its data delete the plugin's configuration rows. | S1 E7, S4, §5.9, §8.2, §8.3, §9 |
| G2 | Reviewer boundary: Routes restricted from creation, and in the pre-commit profile `$CFG->siteadmins` is forced to the named reviewers (default: the owner). The owner considers a shared-address bypass very unlikely; this inexpensive control closes it anyway. | S15, §8.1, §8.2 |
| G3 | **Three Postgres instances in prod** (platform guidance). Test runs **two** during its parallel run so that it needs no quota request, and moves to three after legacy test is decommissioned. **No restore drill in prod or test** during the parallel run; restore rehearsals run in dev (C7). Quota draft: **4 → 7 cores, 96 → 144 GiB**. | §5.4, §8.1, §11.1 |
| G4 | **Moodledata backups:** daily `rsync --link-dest` snapshots on `netapp-file-backup`, 7 retained, 10 GiB, alert at 80% | C8, §8.1 |

### Findings
| Finding | What changed | Where |
|---|---|---|
| V501 Helm can undo an imperative scale-down | The writer fence is a **values profile** (`migration.state=fenced`): web, php and cron at 0 replicas, HPAs off, application CronJobs suspended, outbound off. Every upgrade during a fence uses it, and every upgrade is followed by the same verification. The imperative scale-down is only the fallback when Helm or the cluster API misbehaves. | S13, §8.1, §8.3, §13.4, §14.1 |
| V502 the fence's SQL check makes a database-down rollback impossible | Fence verification is **infrastructure-only**, with no SQL. The `pg_stat_activity` check is required **only** before a return's extraction, and failing it stops the return. | S13, §8.3, §13.4, §14.1 |
| V503 a blank token still sends HTTP requests to GitHub | The plugin is removed (G1, E7). Until then, copies delete its configuration rows. Acceptance checks the plugin is absent and that no request reaches GitHub. | S4, §8.2, §8.4, §15 |
| V504 abandoning a return could expose the frozen database | The abandon sequence **re-fences legacy first** (Routes to the static page, CLI maintenance, drain) and only then switches the database back. It verifies that the frozen `moodle` is unchanged. | §8.3, §14 |
| V505 restriction applied late; an IP is not an identity | The chart renders the Route restriction **at creation**, verified before any data is loaded, and site-admin rights are limited to reviewers (G2). A non-reviewer admin from an allowed address must be denied in rehearsal. | S15, §8.1, §13.1, §13.2 |
| V506 no cron pod exists to check | The cron check is a template check plus a **probe pod** built from cron's pod template with its command overridden (`oc debug deploy/cron`); the real cron stays at 0. A consumer with no evidence fails the handover. | §8.3, §14.6 |
| V507 144 GiB was short with the restore drill; 2 vs 3 Postgres instances | G3: three instances, no prod restore drill, and a corrected budget of 133.1 GiB of 144 | §5.4, §11.1 |
| V508 backup destination too small | G4: snapshots store each file once; sized from the real file set with an alert | C8, §8.1 |
| Also | After a successful return, restoring the `precutover` Routes, mode and cron keeps `DB_NAME=moodle_bailout` | §14.8 |

## 0.5 Changes in v0.7 (fifth review, 2026-11-24)

The fifth review's disposition: **start Phase 1 preparation**; cutover approval waits for the V601–V605 demonstrations and
the existing exit gates. The owner accepted all five findings and the decisions below on 2026-11-24. The owner also
accepted the remaining reviewer-access risk (V505); the reviewer agreed it is not a cutover blocker.

### Owner decisions on the fifth review
| ID | Decision | Where |
|---|---|---|
| H1 | **Complete-site recovery point:** if the new stack's moodledata volume is lost, up to **24 hours** of work can be lost (the last nightly paired recovery set). If only the database is lost, recovery is to within minutes (WAL), using the live files. | S12, C8 |
| H2 | **Test's moodledata snapshot destination is 5 GiB** (was 3). Test's new PVCs total 16 GiB, so test runs at about 93.1 of 96 GiB during its parallel run. Prod stays at 10 GiB; the prod quota request is unchanged. | §5.4, C8 |
| H3 | **An abandoned return may leave legacy cleanup pending.** The new site resumes behind an infrastructure-only legacy fence. Until the cleanup and the frozen-database checksums complete, legacy is **not** reopened and is **not** a fallback, including the last resort. | §8.3, §14 |

### Findings
| Finding | What changed | Where |
|---|---|---|
| V601 abandoning a return needs the failed legacy PHP and Galera | Abandonment has two tiers. **Required, infrastructure only:** `legacy-fence-infra.sh` points every legacy Route at the static fence page and confirms legacy cron is at 0; `verify-legacy-fenced.sh` checks it **without PHP or SQL**. The new stack then resumes. **Best effort:** CLI maintenance, the database switch-back, checksums and `DROP DATABASE moodle_bailout`, each recorded as pending if legacy PHP or Galera is unavailable. Rehearsed with legacy PHP down and with Galera unreachable for the whole procedure. | §4, §8.3, §9, §14 |
| V602 the file backup omits `secret/` and `lang/` | Every snapshot and every recovery set includes the durable dataroot items (`secret/`, `lang/`), listed in a recovery-set manifest. Moodle creates a new key silently if `secret/key` is missing, so this is checked by decrypting a canary after a restore onto an empty volume. | S12, C8, §8.3, §9 |
| V603 database and file recovery points aren't paired | *(The T − 60 s pairing below was withdrawn in v0.8; see V701 in §0.6.)* The snapshot's **start time T** is the pairing key. Restores bring the database to **T − 60 s** by point-in-time recovery. Moodle writes a file's content before its database row, and moves deleted content to `trashdir` (restoring it from there on access), so the snapshot copies all of `filedir` and then `trashdir`. pgBackRest retention becomes time-based (at least 8 days), so every retained snapshot has its WAL. The restore script takes an explicit target. | S12, C7, C8, §8.3, §9 |
| V604 retention space isn't bounded | Sizes come from a stated churn allowance (prod about 0.6 GiB a day of replaced content, test about 0.3). The job is space-aware: it builds into `incoming/`, checks free space for the incoming delta before starting, prunes to a floor of 3 verified sets when short, and fails loudly (alerting) rather than starting a set it can't finish. Alert at 70%; the response is to grow the PVC within quota. | §5.4, C8, §9 |
| V605 an abandoned return skips ELM reconciliation | Reconciliation follows **every** return attempt that fenced the new stack after the commit point, successful or abandoned. After an abandonment the window is the fence interval plus a margin. The mock-endpoint rehearsal abandons after an interrupted request. | §8.3, §9, §14.9 |
| Stale facts | Legacy dev Galera reports 5/5 (2026-11-24); its Routes still point at `maintenance-message` | §5.5, Q17 |

## 0.6 Changes in v0.8 (sixth review, 2026-11-24)

The sixth review's disposition: **continue Phase 1**. The owner accepted all five findings on 2026-11-24. They needed no new
owner decisions; H1–H3 stand, and the prod quota draft is unchanged.

| Finding | What changed | Where |
|---|---|---|
| V701 a file deleted and purged just before the copy is in neither directory | *(Superseded in v0.9 by the backup pause; see V801 and V802 in §0.7.)* v0.7's "T − 60 s" pairing is **withdrawn**: Moodle's purge empties the whole trash, whatever its age. The backup job now **owns the trash**. The new stack never purges it (`$CFG->fileslastcleanup`); the job purges only hashes captured in a verified set and unreferenced live. Each run reads the reference **inventory**, then records the WAL position **L** as the database target; copies `trashdir`, `filedir`, then `trashdir` again; and **verifies every inventory hash is in the copy before publishing**. Restores use `--type=lsn`. Dev tests the review's timeline and a purge during the copy. | §5.3, S12, C7, C8, §8.2, §8.3, §9 |
| V702 cleanup steps could run in any order, and Route changes don't drain accepted work | Resumption still doesn't wait for legacy. Cleanup is **strictly ordered**, and each step needs the one before: CLI maintenance and drain; switch every consumer back and prove it; frozen checksums; then revoke the grant and drop `moodle_bailout`. If a step can't run, every later step waits, and **legacy's database configuration is left untouched** meanwhile. | §8.3, §14 |
| V703 a hash moved to `trashdir` is stored again | *(No longer needed in v0.9: sets don't copy `trashdir`.)* Each tree is copied with `--link-dest` to **both** of the previous set's trees (and the incoming set's), which works because Moodle uses the same `ab/cd/<hash>` layout in both. Copies use `-rt`, so only size and modification time decide sharing. Phase 1 proves this with the job image's own rsync, and Pass B measures it. If sharing can't be proven, the daily allowances are **halved** and the volume sizes stay. | C8, §8.4, §9 |
| V704 the fence invariant became false once the public Routes returned to the new stack | The invariant is now by backend: **no Route reaches legacy**. The public Routes point at the fence page during the abandonment, and at the new stack after resumption. | §8.3, §14 |
| V705 contradictory rotation rules | One rule: before a run, prune the oldest verified sets **only down to the floor of 3**, never below; if space is still short, don't start. A set is published only after verification. Alert when fewer than 7 are retained. | C8 |

## 0.7 Changes in v0.9 (seventh review, 2026-11-25)

The seventh review's disposition: **continue Phase 1**. v0.8's live backup protocol could still publish an incomplete set
(V801), and its trash purge could break a live file (V802). The owner accepted all six findings on 2026-11-25, with four
decisions. The prod quota draft's figures are unchanged; its wording was updated.

### Owner decisions on the seventh review
| ID | Decision | Where |
|---|---|---|
| J1 | **Nightly backup pause.** The moodledata backup runs with Moodle's CLI maintenance page up and every writer drained: typically about a minute at 02:30 Pacific, never more than 10 minutes (15 if the job's pod dies; C3). If a limit is reached the site reopens, that night's set is skipped, an alert goes out, and the previous set is kept. Test and prod. | C8 |
| J2 | **The backup job never deletes live files.** Moodle's stock trash cleanup stays on; v0.8's `$CFG->fileslastcleanup` override is withdrawn. | §5.3, C8, §8.2 |
| J3 | **Rehearsal matrix.** Pass B runs on legacy dev's own 4.5.15 code and data with an exact dev build. Pass C runs once per target (test, then prod) on an isolated legacy fixture in dev, built from that environment's recovery package and dump, and returns into it. | §8.2, §9 |
| J4 | **Pair retention.** A nightly set's database half is guaranteed only within pgBackRest's 8-day retention. Alert at 3 days without a new usable set, escalate to the owner at 5; no unbounded database retention. | C8 |

### Findings
| Finding | What changed | Where |
|---|---|---|
| V801 the checked inventory isn't the recovery target's inventory | The live-copy protocol is withdrawn. During the J1 pause no Moodle code runs (verified in `lib/setup.php` and `lib/classes/cron.php`), so the restore point, the inventory and the files describe one state. The job creates a **named restore point**, reads the inventory and copies every new referenced hash before reopening; nothing moves while it copies. The §8.4 negative test now makes the missing hash required at the target. | C8, S12, §8.3, §8.4, §9 |
| V802 a reference query doesn't make purging live trash safe | The job never deletes live files (J2); Moodle's own cleanup owns the trash, with its upstream behaviour. §5.3 now records that `create_file_from_storedfile()` adds a reference without writing content. Sets hold referenced content only, so v0.8's cross-tree storage question (V703) no longer arises and the full daily allowances stand. | §5.3, C8, §8.2 |
| V803 `Forbid` isn't a global lock | One owner per run: a Postgres advisory lock on the job's own session, held throughout and checked before every change. Per-run staging folders, removed by another run only after the Job's deadline has passed. The manifest is staged with the files and published by one rename. Dev tests two runs together and a killed owner. | C8, §8.4, §9 |
| V804 the database half isn't verified before publishing | Publication waits until the repository shows archived WAL through the restore point on the recorded timeline, and a base backup that finished before it. The manifest records the database system identifier, timeline, base backup label, and restore-point name and LSN; `restore-paired.sh` enforces them. Dev rehearses delayed archiving, Postgres down, and a failover between sets. | C6, C8, §8.3, §9 |
| V805 legacy dev runs 4.5.15; test and prod run 4.5.11+ | J3: an explicit matrix of legacy code, source database, conversion runtime and image for every rehearsal. No step returns a database to other code, and legacy dev's database is never downgraded. | §8.2, §9 |
| V806 enduring tooling sat in a directory deleted after Phase 5 | Backup and restore tooling lives in `scripts/ops/`, which stays. `ops/replatform/` is deleted only after a restore using the retained tooling alone. | §8.3, §12 |

Also in v0.9:
- live facts the reviewer read on 2026-11-25: dev's free CPU (§5.4), Galera in all three environments, legacy dev's 4.5.15
  (§5.5), and the static fence page's state in each environment (§5.5, §10, §11);
- cron's one-minute cadence is explicit (C3) and checked (§15);
- the fenced profile suspends the backup CronJob (§8.1).

## 0.8 Changes in v1.0 (Phase 1 implementation, 2026-11-25 and 26)

No review findings to answer: v1.0 reports what Phase 1 built, so the eighth review can check the plan against working
code. Detail and evidence are in the sections listed. Everything ran locally in Podman unless it says otherwise; private
evidence (dumps, logs, packages) is under `~/Moodle/private-backups/` (S9).

### Owner decisions since v0.9
| ID | Decision | Where |
|---|---|---|
| K1 | **Two-night dev soak,** run alongside Pass B and Pass C, with weekly and rare events forced by hand; test's bail-out window serves as prod's soak with real use. Replaces the one-week soak: **for review in v1.0.** | §9 |
| K2 | **Windows start at 17:00 Pacific** and may run overnight; the site must be back by business hours. Evidence: 8 weeks of hourly traffic (§5.13). | §5.13, §10, §11 |
| n/a | **psa-moodle on PHP 8.3.37 and nginx 1.30.8** (security releases); legacy dev, test and prod were already patched by hand. | §5.1, §8.2 |
| n/a | **Near-daily patching by the owner:** every base image pinned by tag and digest, Dependabot PRs, a daily image scan. | §8.2 |

### Built and tested
| Item | Result | Code | Where |
|---|---|---|---|
| Forward conversion, MariaDB to Postgres (S1) | Prod 607 s, test 59 s; every value identical after a round trip except `log_display`, which `tool_dbtransfer` rebuilds | `ops/replatform/local-pipeline.sh`, `migrate-config.php`, `compare-content.php` | §5.2, §8.4 |
| Reverse conversion (D2, §14) | Prod 425 s, test 76 s; ICU level-1 collation pre-check (RB08) | `local-pipeline.sh reverse`, `reverse-precheck.sh` | §5.2, §14.0 |
| Exact code (S7, C10, C13) | Each environment's code rebuilt from public commits and checked against a tree hash of legacy's pods; CI `build-exact` passes for prod | `ops/replatform/exact-code.json`, `build-exact-tree.sh`, `.github/workflows/build-exact.yml` | §5.1, §8.2 |
| Outbound guard (C5) and install switch (C2) | Guard on: no email, no web services, ELM URLs dead, reviewer-only admins; verified both ways end to end | `config/moodle/config.openshift.php`, `check-outbound-guard.php`, `guard-test.php` | §8.1, §8.4 |
| Chart C1-C6, fenced profile, Route allowlist, digests | Renders and lints for every values file | `chart/psa-moodle/` | §8.1 |
| Writer fence and state capture (S13, S14) | Capture is read-only (dev self-test, 2026-11-25); restore is scoped | `state-capture.sh`, `state-restore.sh`, `writer-fence.sh`, `verify-fenced.sh` | §8.3 |
| Nightly moodledata backup (C8, J1-J4) | First run, nightly run, lock, operator skip, drain limit, gate failure, rotation, damage detection, self-heal and file-half restore all passed | `scripts/ops/moodledata-backup.sh`, `restore-set-files.sh` | §8.4 item 8 |
| Return tooling (D3) | Dump allowlist check, restricted import account, frozen checksums, switch and unswitch, legacy fence and clean-up | `bailout-*.sh`, `frozen-checksums.sh`, `legacy-*.sh` | §8.3, §8.4 step 6 |
| The only deploy path into 950003 (C13) | Manual, per GitHub environment with required reviewers; digests only; refuses unless `upgrade.php --is-pending` says no upgrade is needed; never runs `upgrade.php`; checks the guard or the fence afterwards. **Not yet run:** no environments configured | `.github/workflows/deploy-950003.yml` | §8.1 C13 |
| Patching | Dependabot (daily base images, weekly Actions), daily Trivy scan failing on fixable CRITICAL, one PHP version across Containerfiles; first scan clean | `.github/dependabot.yml`, `.github/workflows/image-scan.yml` | §8.2 |
| Shared-namespace collision check (§8.1, review focus 2) | Every collision category triggered by a deliberately colliding chart; legacy dev with Pass A's values passes | `check-collisions.sh` | §8.1 |
| Legacy recovery package and restart proof (S8, RB09) | **Dev, on the cluster, owner-approved:** package taken (598 MB, checksummed); php, web and cron pods replaced; same digests and code, site and cron working | `recovery-package.sh`, `restart-proof.sh` | §8.3 |

### Found during implementation
- **E7 stops cron unless it ends with an upgrade.** Uninstalling `local_githubsync` blanks `allversionshash`, so Moodle
  reports an upgrade pending and cron refuses to run. E7 now ends with `admin/cli/upgrade.php --non-interactive`, verified
  to change only the version hashes and cache revisions (§5.3).
- **Hidden NULLs.** Legacy holds NULLs in columns Moodle declares NOT NULL (`user.timezone` 4,036 rows, `course.format`
  1), which stopped the first conversion. The new `normalise-nulls` step writes Moodle's own defaults, on the local copy
  only (§5.2).
- **Prod and test differ in three core files,** not 71: the earlier count included git metadata (§5.1).
- **The backup job's coverage check could pass when it shouldn't.** Busybox `grep -vxF -f <empty file>` matches every
  line. Found by the owner's damage test, replaced with an awk set difference, and the job now heals a damaged previous set
  from the live volume (§8.4 item 8). Also: the job must run as the php UID to read `secret/`, and the writer drain
  counts only client backends.
- **Red Hat's `oc` client carried CRITICAL vulnerabilities** (4.15: 6; even 4.18.56: 2). The ops image uses upstream
  `kubectl` 1.32, and `oc` links to it (§8.2).
- **Legacy dev had been broken since 2026-11-02:** no `redis-proxy` Service, and a proxy stuck since Redis restarted.
  Every page returned HTTP 500, unseen behind the maintenance Route. Restored with the owner's approval (§8.3).
- **Legacy web runs nginx 1.31.9** (mainline) in all three environments, from the owner's patch. psa-moodle stays on the
  1.30.x stable line.

### Still open before Phase 2
- **Tools this runbook specified but hadn't written** (found 2026-11-26 by checking every file it names against the
  repository; an earlier draft of v1.0 called Phase 1's local work done): **all written and tested locally the same day**
  (§8.3). `expected-differences.md`, `referenced-files.sql`, `moodledata-copy-job.yaml` (with `moodledata-copy.sh`),
  `dataroot-inventory.md`, `check-filedir.sh`, `restrict-routes.sh` / `unrestrict-routes.sh`, `reviewer-write-check.sql`,
  `full-shutdown.sh` / `full-start.sh`, `quiescence-pg.sql` and `elm-reconcile.md`. The cluster-changing ones
  (`moodledata-copy-job.yaml`, the Route scripts with `--apply`, the shutdown pair) run first in Pass A or Pass B. Two
  names differ from earlier text: `frozen-checksums.sql` is `frozen-checksums.sh`, and `compare-content.sh` is
  `compare-content.php` with `compare-local.sh`. Lasting tools live in `scripts/ops/` (the runbook had said `ops/backup/`).
- **Owner question:** test's `cdata_tools/` (8 hand-run PHP scripts in moodledata, 2024): does anyone still use them?
  They stay on legacy either way; copy them out before decommission if so.
- **Owner setup:** GitHub environments `950003-dev`, `950003-test` and `950003-prod` with required reviewers, and their
  secrets and variables (§8.1 C13); the 950003 image registry (`EXACT_REGISTRY_REPO`) and its push credentials.
- **Backup checks that need a cluster:** the V801 sequence with live file activity, a killed run's clean-up, and the
  real pgBackRest gate (§8.4 item 8). They run in dev.
- **Prod quota:** the temporary request was submitted 2026-11-25 and is waiting on Platform Services. Dev and test don't
  need it.

### Asked of this review
1. Does the code do what §8 says? Above all: the backup job's pause, gate and publish order; the outbound guard; the
   deploy workflow's version check; and the return tooling's allowlist.
2. Is K1's two-night soak, with rare events forced by hand, enough?
3. Is Phase 1 complete enough to start Phase 2 with Pass A (§9)?

## 0.9 Changes in v1.1 (eighth review, 2026-11-26)

The eighth review's disposition: **do not execute v1.0 as written; correct isolation, deployment bootstrap and the
rehearsal capacity plan, then a narrowly scoped empty dev Pass A; test and prod remain no-go.** The owner accepted all
fourteen findings and the backup-alert correction on 2026-11-26. Every fix was tested locally, **as the restricted
`moodle-backup` role where a database role matters** (the review's point that superuser-backed tests prove nothing).

### Findings
| Finding | What changed | Tested | Where |
|---|---|---|---|
| V1001 the drain can't see Moodle's sessions | Counts the application role's sessions on the moodle database (`usename`, `datname`), which the restricted role can see; `backend_type` is NULL to it | Reproduced as `moodle-backup`: old count 0, new 1 with a Moodle session open; a held session now hits the drain limit and skips | `scripts/ops/moodledata-backup.sh` |
| V1002 the gate doesn't prove the restore point is recoverable | New `pgbackrest-gate.sh`: live system identifier matched to the repository's database; base backup on the restore point's timeline chain (per `.history`) and before its switch point; every WAL segment from the base to the restore point's segment, closed with `pg_switch_wal()`; `fail` stops at once, `wait` until the gate limit | 12 synthetic repositories, including the review's timeline-2-versus-3 case (never passes), a failover (passes), a missing segment, another database, an unrelated or post-switch base. **Real pgBackRest: Pass A** | `scripts/ops/pgbackrest-gate.sh` |
| V1003 `externalEgress=off` isn't implemented | Egress by component: php and cron get HTTPS only with `externalEgress=on`, SMTP only with outbound on too; web and install never get anything external; ops jobs always get the Kubernetes API (6443, and 443 until Pass A shows which) and SMTP for alerts; `moodledata-backup` reaches Postgres. A bad value fails the render | `scripts/chart-egress-matrix.sh`: precommit and commit pass their own expectations and fail each other's; v1.0's chart fails 6 checks (it also never allowed 6443, so ops jobs couldn't have reached the API). **Live: Pass A** | `templates/networkpolicy.yaml`, `scripts/chart-egress-matrix.sh` |
| V1004 precommit removes the backup role, volume and grant | The role, volume, grants and CronJob exist from the first install; precommit only suspends the schedule (`backup.moodledata.suspended`). The `mdl_files` grant is `scripts/ops/backup-role-grants.sql`, which also proves the role has nothing broader | Renders: role, grant and volume in every state; schedule suspended before S11, running after, suspended when fenced. The grant script passes, and fails (exit 3) on an over-broad grant | chart, `scripts/ops/backup-role-grants.sql`, §13.2 |
| V1005 state restore reopens before maintenance; scope by default | Order: env and ConfigMaps, replicas except cron, wait for php, maintenance (CLI to web via `--enableold` then removing the file: never unprotected), cron and CronJobs, Routes last. `RESTORE_SCOPE` is required (`all` or a list) | The review's scenario with a mocked `oc`: maintenance, maintenance, cron, Route, in that order; no scope refuses; `routes` touches only the Route | `ops/replatform/state-restore.sh`, §13.4, §14 |
| V1006 clean-up's drain misses sleeping connections | Counts every connection of the application account, idle ones included (legacy runs with `dbpersist => 0`), **on every Galera node** (a further defect: the Service spreads connections over 5 nodes, and one node's processlist saw only its own); rechecks maintenance and drain on resume | An idle connection: old query 0, new 1, 0 after it ends. **All nodes: Pass B** | `ops/replatform/legacy-cleanup.sh`, `rp-mariadb-target.sh` |
| V1007 the rehearsals don't fit dev's storage | A storage budget per pass (§9) and size overlays chosen by `deploy-950003`'s `overlay` input: Pass A 9 GiB, Pass B 18, Pass C 24 (plus a 4 GiB fixture), against 28.66 GiB free (34.66 if the two unmounted 2021 PVCs are deleted, owner decision pending) | Renders and totals per overlay | `values-950003-dev-pass-*.yaml`, §9 |
| V1008 no bootstrap path; commit undoes CP3's host | `deploy-950003` profiles `bootstrap` (fenced: Postgres, volumes, Secrets and the backup role, no app) and `empty-install` (dev only, Pass A); every run states `site_host` (temporary or `PUBLIC_WWWROOT`) and is fully specified (no `--reuse-values`); a run that would move a deployed public wwwroot back stops unless `allow_host_change` | actionlint; renders | `.github/workflows/deploy-950003.yml` |
| V1009 the pause limit is checked only between files | Every operation in the pause is bounded by the time left (`timeout`), database calls by `statement_timeout`; the maintenance file is checked before each step and before reopening; losing it voids the run | The file removed mid-drain: run void, nothing published | `moodledata-backup.sh` |
| V1010 inherited files aren't checked | SHA-1 of every file in the set, inherited ones included, before certifying; a damaged one is unlinked, fetched again and every set sharing it is marked `DAMAGED` | A same-size corruption under its original name: detected, re-fetched, published correct, marked | `moodledata-backup.sh` |
| V1011 3- and 5-day alerts unused; unhandled failures silent | An `EXIT` trap alerts on any exit no `die()` reported (with the failing line); `moodledata-pair-age.sh` runs daily at 09:00 as its own CronJob and alerts at 3 days, escalates to the owner at 5 or when no usable pair exists | A read-only `sets/` made `mv` fail: alerted with the line; the watch's five cases | `moodledata-backup.sh`, `moodledata-pair-age.sh` |
| V1012 the canary proves nothing; gaps compared by count | `encryption-canary.php create` once at load (§13.2); after a restore the stored value must decrypt with the restored key. Missing files must equal the set's `source-gaps.txt` by hash | A regenerated key fails, the live key and a restored set's key pass; the 62 gap hashes reach the check | `scripts/ops/encryption-canary.php`, `restore-paired.sh` |
| V1013 E7's upgrade runs before the version check | `version-compare.php` compares core and all 454-455 plugin versions with the code before any write; E7's `upgrade.php` may change only the documented settings (`allcomponenthash`, `allversionshash`, `jsrev`, `langrev`, `localcachedirpurged`, `registrationpending`, `scheduledtaskreset`, `templaterev`, `themerev`, a theme's `themerev`) | Prod copy passes; injected core, plugin and missing-code differences stop it; test's untouched dump runs through E7 within the allowlist | `local-pipeline.sh`, `version-compare.php` |
| V1014 the dump allowlist accepts appended statements | `dump-statements.py` parses every INSERT line as one complete statement of literal values | Accepts a valid dump (with `; INSERT ...` inside a string) and the real 89 MB prod return dump (9 s); rejects an appended INSERT, an appended `DROP DATABASE`, an unterminated string | `bailout-dump-check.sh`, `dump-statements.py` |
| Alert correction: 30 h full-backup limit with weekly fulls | 950003: full 192 h; plus newest full-or-differential 30 h and any backup 6 h | Renders | `backup-integrity.sh`, values |

### Found while fixing them
- **The chart's backup role name would have failed Pass A's first install:** Crunchy user names allow only lowercase
  letters, digits and hyphens (`oc explain postgrescluster.spec.users.name`). Renamed `moodle-backup`; SQL quotes it.
- **`backup-integrity.sh` found the repo host by the `pgbackrest` label,** which also matches the operator's backup Job
  pods; it now uses `<cluster>-repo-host-0`, like the backup job.
- **v1.0's egress policies never allowed port 6443,** so the ops jobs couldn't have reached the API at all (V1003).
- **One Galera node's processlist is not the cluster's** (V1006, above).
- **E7 on a reused scratch dataroot reported "Unknown plugin" and the pipeline carried on;** it now clears the scratch
  caches first and stops unless every `local_githubsync` row is gone.

### Image home and third-party images (2026-11-26)
- **Image home: Artifactory project `m950-learning`** (recommended and set as the default; owner may change it with the
  repository variable `EXACT_REGISTRY_REPO`). Legacy already pushes there (`moodle-nginx`'s workflows, as
  `artifacts.developer.gov.bc.ca/m950-learning/<image>`), and its pull secret `artifactory-m950-learning` exists in all
  three namespaces (checked read-only). v1.0's 950003 values had silently inherited the PoC's `a58ce1-tools/psa-moodle`
  and a pull secret, `artifactory-pull`, that exists in none of them: Pass A would have failed to pull anything.
- **Everything by digest** (C13): `build-exact` now also builds and pushes the ops image (the backup jobs), and
  `deploy-950003` takes its digest with the other three. Valkey comes through the same Artifactory project, pinned to
  `7.2.16-alpine` by digest, and the daily image scan covers it (Dependabot can't see images named in Helm values). CI's
  lint fails if a 950003 render has any image not from `m950-learning` by digest.
- **The php-fpm metrics sidecar is off in 950003** (`monitoring.phpFpmExporter.enabled: false`): its only image,
  `hipages/php-fpm_exporter:2.2.0`, is the newest release of an unmaintained project and carries 5 CRITICAL and 68 HIGH
  fixable vulnerabilities. PHP-FPM metrics are not used by any alert or runbook check *(wrong: two alert rules used
  them and were still deployed; v1.3 renders them only with the exporter, V1209)*. Its Service port, scrape
  configuration and policy port go with it. Turn it back on only with a maintained exporter pinned by digest.
- **First pull through `m950-learning` is checked in Pass A** (Valkey's path through the project's Docker Hub proxy
  mirrors legacy's own `m950-learning/bitnamilegacy/...` images).

### Pass A setup, done 2026-11-26 (owner-approved)
- **Artifactory push credentials:** this repository's `ARTIFACTORY_USERNAME` and `ARTIFACTORY_PASSWORD` come from the
  platform-managed account `default-950003-gtjsbf` (Archeobot; Secret `950003-tools/artifacts-default-grisnb`), piped
  from the cluster into GitHub without being displayed. **If Archeobot rotates the account** (a new `artifacts-default-*`
  "plate"), copy it again the same way; `build-exact`'s push fails loudly until then.
- **Deploy account for dev:** ServiceAccount `psa-moodle-deployer` in `950003-dev` with RoleBinding
  `psa-moodle-deployer-admin` (ClusterRole `admin`, this namespace only; legacy's deploy accounts have `edit`, which
  can't create the chart's Roles and RoleBindings) and token Secret `psa-moodle-deployer-token`. Checked: it can create
  every kind the chart renders in dev, and nothing in test. Undo: delete those three objects.
- **GitHub environment `950003-dev`:** required reviewer the owner; deploys only from `main`; secrets `OPENSHIFT_SERVER`
  and `OPENSHIFT_TOKEN` (the deployer's token, piped); variables `NAMESPACE`, `ALERT_TO`, `ROUTE_ALLOWED_SOURCES` (the
  owner's current address; the BC Gov VPN range to be added once read from a VPN connection), `PUBLIC_WWWROOT` and
  `FENCE_SERVICE=maintenance-message`. `REVIEWER_ADMINS` is unset for Pass A (an empty install).
- **Kubernetes API address for the ops rule: corrected 2026-11-26.** `142.34.194.119` is `api.silver.devops.gov.bc.ca`,
  the cluster's *external* API address (legacy's pods dial it because they log in with that URL). The ops jobs use
  their service account through the `kubernetes` Service (`172.30.0.1:443`), which OVN translates to the
  control-plane nodes on 6443 before policy applies, so narrowing to `142.34.194.119` would have cut them off. The
  control-plane addresses can't be read with namespace access (`endpoints` in `default` and `nodes` are forbidden); the
  cluster's nodes (`142.34.151.144`–`155`) and `api-int` (`142.34.151.251`) are in `142.34.151.0/24`. **Proved in dev
  2026-11-26:** with the rule narrowed to `142.34.151.0/24` on 6443 only, the integrity check (finds the repo host by
  name, runs `pgbackrest` in it) and a moodledata backup (`oc exec` into the repo host for the gate) both passed. The
  950003 values for dev, test and prod now carry the narrowed rule; the chart default stays wide for other clusters.

### Still open in Pass A (2026-11-26)
- *Every Pass A exercise in §9 has run and passed* (install, egress, both backups, integrity check, paired restore
  drill, pod kills, alerts, writer fence, full shutdown and their reverses). Four follow-ups remain before the review
  that clears Pass B:
  1. **The ops jobs' API rule** (above). *Done 2026-11-26:* proved in dev on `142.34.151.0/24`, port 6443 only.
  2. **Next images (C12 and version headers), fixed in code 2026-11-26:** nginx sends `X-PSA-Stack: psa-moodle` and
     `X-PSA-Release: <release>` on every response, errors included; `server_tokens off` (`Server: nginx`); PHP's
     `X-Powered-By` is dropped by nginx and `expose_php = Off` in our php.ini (`php.ini-production` leaves it on).
     Tested locally against the pinned nginx and PHP images: the headers on 200, 404 and 502 responses, no versions.
     *Done 2026-11-26:* `build-exact` (prod, run 45783721531, commit `8be01b5`) and `deploy-950003` (run 45784565597,
     owner-approved; empty-install profile, Pass A overlay, no reinstall). Through the temporary Route, 200 and 404
     responses carry `server: nginx`, `x-psa-stack: psa-moodle` and `x-psa-release: psa-moodle`, and no
     `x-powered-by`.
  3. **The backup's 162-second drain, fixed in the chart 2026-11-26:** cron runs `cron.php --keep-alive=0`
     (`cron.keepAliveSeconds`). Moodle 4.5 otherwise keeps each `cron.php` connected for 3 minutes polling for ad hoc
     tasks (`\core\cron::DEFAULT_MAIN_PROCESS_KEEPALIVE`), and the drain waits for it. The loop already sleeps
     `intervalSeconds` (60) between passes and skips passes while the backup page is up, so ad hoc tasks now wait up
     to a minute instead of a second. *Done 2026-11-26:* a moodledata backup run by hand after the redeploy
     (`psa-moodle-moodledata-backup-manual-2`) **drained in 10 s** (Pass A's first run: 162 s) and published
     `rp-set-20261126T084511Z-1`; the gate passed on timeline 3 (the cluster had restarted in the pod-kill and shutdown
     tests). Afterwards the site served 200, every CronJob was active, and legacy dev matched its `prepassa` capture.
  4. **Valkey in prod** is a single replica with no PDB (the pod-kill test: 20 s of HTTP 500s). Owner's decision,
     carried to the next review.
- **Test and prod** get the same setup later, each by its own approval (their environments, deployer accounts and
  tokens). Owner setup items from §0.8 not covered above: GitHub environments with required reviewers, their secrets and variables
  (now including `PUBLIC_WWWROOT`); and in this repository the secrets `ARTIFACTORY_USERNAME` and
  `ARTIFACTORY_PASSWORD` for an Artifactory account that can push to `m950-learning` (`moodle-nginx`'s
  `ARTIFACTORY_USER` and `ARTIFACTORY_PASSWORD` are one). Then run `build-exact` for prod (Pass A uses the prod build).
- *Done 2026-11-26 (owner-approved):* legacy dev's two unmounted PVCs were inspected with a temporary read-only pod
  (`db-backup-data`: 12 old dev dumps from 2023-11, the last two empty; `db-backup-verification`: empty since 2022) and
  deleted. Dev's storage requests went from 68,958 to 62,814 MiB: **34.66 GiB free**. The other three backup PVCs are
  in use (legacy dev's own nightly backups) and stay.
- **Pass A proves on the cluster:** which API port the ops jobs use (then narrow the rule), the gate against the real
  pgBackRest (including a failover), the restricted role's drain with a live request, and the egress matrix live.
  *Proved, the narrowed API rule included (follow-up 1 above), except the gate across a failover: dev runs one Postgres
  instance in Pass A, so the failover between two sets stays in Pass B's backup matrix.*

## 0.10 Changes in v1.2: Pass A's results and the next decisions (2026-11-26)

### Pass A: complete, every exercise passed
Every exercise in §9's Pass A list ran in 950003-dev against the empty install, each by the owner's approval; the
detailed record, with timings and run numbers, is under §9 "Pass A". In short:
- **Install** (fifth attempt, `deploy-950003` run 45757308604) with the outbound guard on, beside legacy dev, which
  matched its `prepassa` capture after every step. Cost against the baseline: +951m CPU, +3,072 MiB memory, +9 GiB
  storage in requests; Crunchy's sidecars take the namespace's 50m / 256 MiB default each.
- **Egress, live:** from php, the internet, SSO, SMTP, Galera and the Kubernetes API time out; Postgres, Valkey and DNS
  work. The ops jobs reach the API and SMTP through their own rules.
- **Backups:** pgBackRest full and hourly incrementals; the moodledata backup as the restricted role, with the real
  pgBackRest gate; the integrity check; **a paired restore drill** whose canary, stored before the backup, decrypted
  with the restored key.
- **Pod kills:** every component recovered by itself (Valkey: about 20 s of HTTP 500 for every request).
- **Alerts** reached the owner by email; **writer fence** (58 s), **full shutdown and start** (86 s), with quota measured
  in each state: normal 2,331m / 6,760 MiB, fenced 1,981m / 5,928 MiB, shut down 1,480m / 4,072 MiB.

**Defects Pass A found, each fixed and re-run:** `oc` missing on the runner; values pasted into scripts breaking the
render; an empty AlertmanagerConfig recipient; Valkey not available through `m950-learning` (now `docker-remote` by
digest); the empty install needing `REVIEWER_ADMINS=2`; Crunchy's first backup's start-up race (expected, retries);
`restore-paired.sh`'s empty-gap list, its rejected `--target-action`, and its check racing Crunchy's password reset;
`full-shutdown.sh` counting finished backup pods as running.

**Follow-ups done after the exercises (§0.9 "Still open in Pass A"):**
- **The ops jobs' API rule** is narrowed to `142.34.151.0/24` on 6443 only, and proved in dev. v1.1 would have narrowed
  it to `142.34.194.119`, the cluster's *external* API address, which in-cluster clients never use: the ops jobs would
  have lost the API.
- **Response headers:** `X-PSA-Stack` and `X-PSA-Release` on every response (C12); no nginx or PHP version numbers.
- **The backup's pause:** cron's 3-minute keep-alive is off; the drain fell from 162 s to 10 s by hand and 9 s in the
  first scheduled night.
- **Deliberately failed Jobs are deleted after alert tests:** the two left in place set off repeated `KubeJobFailed`
  warnings overnight.

**Not proved by Pass A:** the gate across a Postgres failover (dev runs one instance; Pass B's backup matrix), and
anything that needs real data or load (below).

### Owner decision: sessions move to Postgres; Valkey becomes Moodle's cache (proposed, not built)
Facts behind it, found 2026-11-26:
- **Our Valkey holds sessions only,** and a Valkey restart means errors for every request (Pass A: about 20 s). Its
  configuration adds two quieter risks: `allkeys-lru` under a 256 MB cap evicts the most idle sessions when full (users
  logged out, no alert), and `appendonly no` with `save 60 1000` loses recent sessions if Valkey is killed rather than
  stopped (out of memory, a node failure).
- **Legacy also keeps sessions in Redis,** on 5 `redis-node` pods with Sentinel behind 5 `redis-proxy` pods. Moodle 4.5's
  session handler takes one host or a Redis Cluster list, not Sentinel, so something must follow the master; legacy's
  proxy does, and its Service was missing in legacy dev until §8.3 restored it.
- **Moodle's caches are not in Valkey at all.** The live site's `muc/config.php` has only the default `file`,
  `session` and `static` stores, so the application cache is files on the moodledata volume (NetApp file storage).
  §8.2's line "a migrated site gets its own Valkey cache configuration" was never implemented. Legacy's application
  cache is in Redis.
- **No connection pooler** sits in front of Postgres, so Moodle's database session handler (Postgres advisory locks)
  works as it is.

**Proposed design:**
- **Sessions:** `\core\session\database`. Postgres is already the highly available component (3 instances in prod),
  and a Postgres failover interrupts the site anyway, so sessions there add no new way to fail. *(Too strong; withdrawn
  in v1.3: locking, the extra database work and restored sessions are new behaviour, V1201–V1203, §0.11.)*
- **Valkey: Moodle's application cache only** (`cachestore_redis`, set by an idempotent script at deploy), with no
  persistence and no volume. Losing a cache should cost speed, not availability; **to verify in dev** with a Valkey
  pod kill under traffic, including requests in flight when it dies.
- **Single Valkey replica:** accepted, if that test shows a restart costs a cold cache and no errors.

### Performance: the owner's bar, and how it will be tested
**The bar.** Legacy is fast for a Moodle site, about 200 ms for a whole page load, and losing much of that is a deal
breaker. Legacy was load-tested (BlazeMeter) past **1,500 concurrent users** without losing speed; that is the target.
The real peak is about 50 concurrent users. 5,000 is no longer a goal, because the move to Moodle Workplace is
expected within the year.

**Baseline, measured 2026-11-26** with headless Chromium from the owner's network (Navigation Timing, median of 5
loads; anonymous pages only; 22 page loads on legacy prod, with the owner's approval):

| Page | Legacy prod, warm cache | psa-moodle dev, warm cache | Legacy prod, cold | psa-moodle dev, cold |
|---|---|---|---|---|
| Login page, full load | 115 ms | 121 ms | 516 ms | 638 ms |
| Login page, first byte | 77 ms | 87 ms | 137 ms | 134 ms |
| Front page, full load | 154 ms | 153 ms | 671 ms | 682 ms |

Not yet a like-for-like comparison:
- psa-moodle dev is an empty site on one replica, with the stock theme and file caches.
- Legacy prod's own hostname gets HTTP/2 (its Route has its own certificate), where dev's temporary Route gets
  HTTP/1.1. That probably explains most of the cold-load gap; at cutover psa-moodle takes over prod's Route and keeps
  its certificate.
- Anonymous pages say little about logged-in pages, which is where the cache store matters.

**Plan:**
1. **A page probe** (a test account logs in, then times the dashboard, a course, a forum, a quiz and a file
   download): legacy dev and psa-moodle dev on the same data in Pass B, before and after the session and cache change.
2. **A load test in dev only** (never test or prod), so psa-moodle's release scales to prod's replica counts for it.
   - **Tool:** k6 (open source) as a time-limited Job, so it counts against dev's separate time-bound quota (4 cores).
   - **Scenario:** a ramp to 1,500 virtual users with think time, held for 20–30 minutes; login, dashboard, course,
     forum post and quiz.
   - **Run** against legacy dev and psa-moodle dev, through their Services, with the same data and the same scenario.
   - **Quota:** dev's long-running quota (4 cores, 2.3 used) can't hold prod's sizing beside legacy dev, so legacy dev
     is scaled down for psa-moodle's run, or a temporary increase is requested.
3. **Proposed pass criteria:**
   - no errors at 1,500 virtual users;
   - the 95th-percentile page time within 20% of legacy dev's on the same scenario;
   - single-user logged-in pages within 20% of legacy's.
   If psa-moodle misses, it is tuned and re-tested before Pass C; the cutover doesn't proceed on a miss.
4. **The original BlazeMeter plans** aren't in `moodle-nginx`; only a cleanup script for a plan that posts forum replies
   is. They would make "1,500 users" exactly comparable but aren't required, since both stacks run the same k6 scenario.

### Asked of this review
1. Do Pass A's results support starting **Pass B**, the dress rehearsal on legacy dev's data (§9)?
2. **Sessions in Postgres and Valkey as the cache:**
   - Is it the right call?
   - What could go wrong: session locking under load, WAL and backup volume, the nightly drain, sessions inside a
     paired restore, the cutover?
   - Is a single cache-only Valkey acceptable?
3. **The performance plan:** is it enough to protect the owner's speed bar, and are the pass criteria right?
4. Anything in Pass A's evidence (§9) that doesn't support what this section claims.

## 0.11 Changes in v1.3 (ninth review, 2026-11-26)

The ninth review's disposition: **continue in dev; Pass A supports preparing Pass B, but resolve the session and cache
design gates, the missing CP3 profile and the rehearsal capacity plan before the exercises that depend on them; test
and prod remain no-go.** The owner accepted all nine findings on 2026-11-26.

### Owner decisions (2026-11-26)
- **Valkey stays a single instance, as Moodle's application cache only.** No Sentinel and no cluster: the owner won't
  take on running them. The owner accepts a **bounded interruption** when Valkey goes away (requests in flight at that
  moment may fail), on condition that the dev tests below show that is all it costs, with platform drains becoming more
  frequent.
- **A friendly error page** replaces Moodle's technical error for PHP failures, so a learner who hits one sees what to
  do (refresh) and that their saved work is safe.

### Findings
| Finding | What changed | Tested | Where |
|---|---|---|---|
| V1201 a single Valkey can still fail requests | Accepted as a bounded interruption (owner). Only the application cache maps to Valkey, with no store behind it, so an unreachable Valkey means uncached requests, never stale ones *(not true as built: session caches could go stale; v1.4 maps them to Valkey and fixes the probe, V1301, V1302, §0.12)*. Moodle's connection timeout is 1 s (was 3). Cache-only Valkey runs as a **Deployment** with no volume (`Recreate`, so two never serve at once), which Kubernetes replaces when its node fails, where a StatefulSet's pod waits until the node is confirmed gone. The friendly page covers what does fail | Locally, the exact prod build with this configuration, 4 logged-in users and 1 visitor in a loop (below): Valkey **stopped** for 60 s, 3 of 1,121 requests failed, all in the second it stopped, all shown the friendly page *(these three were; not every failure will be, V1304, §0.12)*; Valkey **frozen** for 30 s (a crashed node), 0 of 115 failed, each about 1 s slower; every user stayed logged in. **Dev: in-flight kill, a 10-minute outage and recovery under traffic, on real data** | `scripts/ops/configure-cache.php`, `templates/valkey-workload.yaml`, `config/nginx/` |
| V1202 the backup's lock collides with Moodle's session locks | The backup locks `pg_try_advisory_lock(1347633474, 1)`, the two-integer form, and checks ownership with `classid`, `objid` and `objsubid=2`. Moodle's session locks are single bigint keys (a separate key space); its lock factory's namespace is `crc32("moodle:mdl_")` = 1289808297 | Local Postgres 15.15: with a session lock on `727368` and a lock-factory lock held, the backup's lock is granted and detected; the old form would have been blocked; a second contender gets `f` | `scripts/ops/moodledata-backup.sh` |
| V1203 restored sessions | `restore-paired.sh`'s check clears `mdl_sessions` on the restored database and fails unless none remain. The cutover clears them after the load (§13.2) and the return before legacy reopens (§14.7). Legacy's Redis is never flushed | Script render; **dev (Pass B): a cookie saved before logout is refused after a restore, after the cutover and after the return** | `scripts/ops/restore-paired.sh`, §13.2, §14.7 |
| V1204 CP3 can't complete SSO | New `deploy-950003` profile **`review`**: as precommit (guard on, cron off, backup suspended), but php may reach HTTPS outside the cluster for Moodle's server-side token exchange with the SSO server. SMTP stays blocked by policy. The workflow checks the HTTPS policy exists, the app SMTP policy doesn't and cron is at 0 | `chart-egress-matrix.sh --expect review` passes for dev (every overlay), test and prod, and fails against precommit (no HTTPS) and commit (SMTP) renders; CI runs it | `.github/workflows/deploy-950003.yml`, `scripts/chart-egress-matrix.sh`, `lint.yml`, §13.2 |
| V1205 rehearsal states don't fit or don't exist | Every state rendered with its storage, including Crunchy's volumes and a restore's own repository: `scripts/chart-storage-budget.sh`. New overlay **`dev-pass-b-ha`** (Pass B's sizes at prod's replica counts): the failover, eviction and load tests run there, beside legacy dev, without scaling anything down. Pass C stays at one Postgres instance | Renders (§9 "Rehearsal states"): Pass C at three instances with its fixture is 35 GiB, which doesn't fit, so it isn't planned; Pass B-HA is 23 GiB, 31 with a paired restore | `values-950003-dev-pass-b-ha.yaml`, `scripts/chart-storage-budget.sh`, §9 |
| V1206 load tests need Platform Services' approval | The load test is scheduled with Platform Services first: a weekday after 17:30 or a weekend, the owner present as namespace administrator, the generator a time-limited Job | Platform docs read (`prepare-to-load-test-application-on-openshift.md`) | §9 "Performance acceptance" |
| V1207 "1,500 users" is undefined | The scenario is Moodle's own generator plan (`admin/tool/generator`), the one legacy's BlazeMeter runs used. Its pacing is a *shared* throughput cap, 120 requests a minute unless raised, so the rate is now explicit, with a minimum achieved rate, synthetic users in their own sessions, persisted forum replies counted, data reset between runs, and normal-load and burst phases | Plan template read; no run yet | §9 "Performance acceptance" |
| V1208 the speed bar isn't measurable | Per-page absolute budgets, set from legacy measurements and approved by the owner, alongside the 20% relative limit; browser probes through the Routes before and during load; per-page warm and cold results; each Pass C target checked with its own image and data | n/a | §9 "Performance acceptance" |
| V1209 dead PHP-FPM alerts | The two PHP-FPM alert rules render only with the exporter. Load tests read PHP-FPM's own status page from each php pod (`php-fpm-healthcheck -v`) | 950003 renders have no PHP-FPM rules; `values-dev` (exporter on) still has both | `templates/monitoring.yaml`, §9 |

### Built: sessions in Postgres, Valkey as the cache, the friendly page
- **Sessions:** `\core\session\database` (`config.openshift.php`, and `config.local.php` to match), lock timeout 120 s.
- **Cache:** `scripts/ops/configure-cache.php`, in the php image (and the cron image, for the installer), runs at every
  php start and at the end of the installer. It adds the `psa-valkey` store from `CACHE_HOST`, `CACHE_PORT` and
  `CACHE_PASSWORD` and maps only the application mode to it, writing `muc/config.php` only when it would change.
  `--check` exits 1 unless the mapping is in place, and `deploy-950003` runs it after every rollout. Legacy's
  `muc/config.php` is still never copied, so a fresh dataroot, a restore and a cutover all get this configuration.
  The Valkey password ends up in `muc/config.php`, as it would through Moodle's own form.
- **Valkey:** `persistence.enabled: false` in the 950003 values: a Deployment, `save ""`, no volume. A deployed
  StatefulSet release can't change in place, so dev's Pass A release is uninstalled before Pass B, which installs
  fresh anyway.
- **Friendly page:** nginx shows `/psa-error.html` for a PHP failure (500), an unreachable PHP (502) and a timeout
  (504), keeping the status code. Moodle's own 503 maintenance page (the nightly pause), its 404s, and every AJAX and
  web-service response (`/lib/ajax/`, `/webservice/`, `*ajax.php`) pass through untouched *(v1.4: upstream PHP
  responses do; nginx's own 502 and 504 are the friendly page everywhere, and Moodle's own errors are 404s the page
  never sees, V1304, V1312, §0.12)*. The page shows the time and
  nginx's request id, and the access log records the request id. Tested locally against the pinned images, light and
  dark, desktop and phone.

**Local evidence** (2026-11-26, Podman): the exact prod build (`psa-moodle-php:exact-prod-2024100711.04`) freshly
installed into Postgres 15.15 with this configuration; Valkey 7.2.16 by the pinned digest; this nginx configuration.
`configure-cache.php` reported "not installed yet" before the install, "applied" after it, "unchanged" when run
again, and `--check` passed. Four users logged in, each with its own session, loaded the dashboard and one visitor
loaded the login page, every 0.2 s:

| Run | Phase | Requests | Failed | Median | p95 |
|---|---|---|---|---|---|
| Valkey **stopped** (SIGTERM, as a drain) | before | 370 | 0 | 47 ms | 57 ms |
| | down 60 s | 1,121 | 3 (500, friendly page; all in the first second) | 45 ms | 53 ms |
| | after | 547 | 0 | 47 ms | 57 ms |
| Valkey **frozen** (as a crashed node) | before | 373 | 0 | 47 ms | 56 ms |
| | down 30 s | 115 | 0 | 1,057 ms | 1,075 ms |
| | after | 538 | 0 | 49 ms | 60 ms |

All four users were still logged in after each run. **An empty site understates the cost of running uncached**: on
real data, pages without the cache will be slower. Dev measures that.

### Also in v1.3: data handling (S16, owner decision 2026-11-26)
Prompted by a question from the business side, and checked with the reviewer: the rehearsals use real test and prod
data, not anonymized copies, because Pass C must prove that the real records, files and encryption survive. The
safeguard is that a copy is no wider than its source. New rule **S16** (§3): an access check before loading
(`ops/replatform/access-diff.sh`) and deletion when each pass ends. The first check, on 2026-11-26, found one user and
one group with access to dev but not to prod; the owner is confirming them. **Cleared 2026-11-26:** the owner's director
is satisfied that the existing protections are sufficient and rated the data handling **low risk** to proceed (per the
owner). That clearance, not the technical reviews, is the approval.

### Still to prove in dev (each by the owner's approval)
- **Pass B starts with this configuration:** a fresh install with the new images (the Pass A release uninstalled).
- **Valkey under traffic on real data:** a kill with requests in flight, a 10-minute outage, recovery, eviction pressure
  and concurrent cache rebuilds; web and cron both.
- **Sessions:** many sessions and several requests sharing one (a quiz page with autosave); a long request; a php pod
  killed mid-request; a Postgres failover; lock waits and connections measured against `max_connections` (100, with
  3 reserved: prod's 60 php workers, 80 during a rollout, plus cron, the backup and management).
- **WAL and storage:** session-table growth and vacuum, WAL rate, replica lag and repository growth during a realistic
  day of logins; the test and prod repository budgets recalculated from it.
- **The nightly pause with database sessions:** idle logged-in users don't hold it open (they hold no connection);
  in-flight requests and lock waiters do, within the drain limit, with the skipped-night alert when they don't.
- **Session lifecycle (V1203):** a cookie saved before logout is refused after a paired restore, the cutover and a
  return.
- **SSO under `review`** (CP3) with email, ELM, web services and GitHub still fenced.
- **Load (Pass B-HA):** as specified in §9, after Platform Services has scheduled it.

### Asked of this review
1. Review the session and cache implementation (`configure-cache.php`, the chart's start command, the installer step,
   the Valkey workload, the configuration files). Does it do what this section says?
2. Is the bounded interruption, as measured locally and still to be measured in dev, an acceptable basis for a single
   Valkey?
3. Are the rehearsal states and the load-test specification (§9) complete enough to run, once Platform Services agree?
4. Is anything else needed before Pass B starts?

## 0.12 Changes in v1.4 (self-review of v1.3, 2026-11-26)

No independent reviewer was available, so v1.3 was reviewed by its own author, adversarially, at the owner's request
([replatform-950003-v13-review.md](replatform-950003-v13-review.md), V1301–V1315). **That review is not independent;
the next independent review should cover v1.3 and v1.4 together.** The owner accepted the findings. V1307 (data
handling) was closed instead by the director's low-risk clearance (S16).

### Findings
| Finding | What changed | Tested locally (exact prod build) | Where |
|---|---|---|---|
| V1301 session caches go stale when Valkey restarts | Session-mode caches map to Valkey too. Their invalidation records (`core/eventinvalidation`) were already in Valkey, so the two are now lost or kept together. Without TTLs, `grade_categories`, `courseeditorstate` and the content bank caches stayed stale until logout; the others for 10–30 minutes | A browser session fills `core/grade_categories`, its event fires, Valkey restarts, the session reads again. **v1.3's mapping: `v1` (stale). v1.4's: empty (fresh).** The control (no restart) is fresh under both. An admin's session row after five pages: **2,832 bytes, against 6,196** with caches in the session | `scripts/ops/configure-cache.php` |
| V1302 a hung Valkey is never restarted | Liveness is `valkey-cli ping` (timeout 2 s, every 5 s, 3 failures): a Valkey that stops answering restarts empty, so nothing invalidated while it was away can be served stale *(narrowed in v1.6, V1506: true when Valkey itself stops answering. Not when php loses Valkey while Valkey keeps its data, a partition, DNS or NetworkPolicy fault, because changes made meanwhile invalidate nothing in it. That case needs a purge, §13.5)* | Render | `templates/valkey-workload.yaml` |
| V1303 PHP memory below legacy | `memory_limit = 2048M`, as legacy: Moodle's backup and restore raise only to 512M (`MEMORY_EXTRA`). php pods request 1 GiB with a 3 GiB limit, and cron 512 MiB with 3 GiB (was 1 GiB and 512 MiB; legacy has no limits). Pass B-HA's load test sets the final figures and `pm.max_children`; Pass C restores the target's largest `.mbz` | PHP-FPM reports 2048M through the web; renders. Memory quota: prod uses 5.6 of 32 GiB of requests | `config/php/php.ini`, `values-950003-*.yaml`, §9 |
| V1304 the friendly page covers fewer failures than claimed | Claim corrected (§0.11, notes below). Moodle sends 404 for its own error pages; only PHP fatals, start-up errors and nginx's 502/504 reach the friendly page. Pass B counts how the failures in a Valkey kill show | Source read (`core_renderer::fatal_error`, `bootstrap_renderer::early_error`) | §0.11, §9 Pass B |
| V1305 the load generator can't reach Moodle as specified | A TLS-terminating sidecar in the generator pod (HTTPS to localhost, HTTP to the web Service with the wwwroot's Host header). The Route allowlist is never widened | n/a (Pass B-HA proves the path before Platform Services schedule the test) | §9 |
| V1306 the comparison isn't like for like | The relative check runs at equal shape (one php replica with legacy dev's 1.5-core limit); the legacy side runs against a disposable fixture database, never legacy dev's own `moodle` | n/a | §9 |
| V1307 deletion can't be complete | Closed by the director's low-risk clearance: the residues are recorded in S16 as accepted | n/a | S16 |
| V1308 database-only recovery revives sessions | The H1 database-only recovery clears `mdl_sessions` | n/a | S12 |
| V1309 a cache-setup failure fails the installer hook | Non-fatal: logged; the php pods apply it at their next start, and `--check` reports it | Render | `templates/job-install.yaml` |
| V1310 `review` reaches any HTTPS host | Not changed: the guard blocks the integrations, and reviewers trigger the rest. **Option, the owner's call:** narrow `externalHttpsCidr` to SSO's address (`loginproxy.gov.bc.ca`, 142.34.229.4) for the review window | n/a | §0.12 |
| V1311 the cache setup runs during the nightly pause | Skipped while the backup's pause page (`rp-backup-fence`) is up; an operator's own maintenance page doesn't stop it | Both cases in the php container | `templates/php-deployment.yaml` |
| V1312 the AJAX rule reaches non-PHP files | The rule matches `.php` only. Claim corrected: upstream PHP responses on AJAX and web-service paths pass untouched; nginx's own 502 and 504 are the friendly page everywhere | `/webservice/upgrade.txt` served by nginx (200, `text/plain`); autosave's JSON 500 and `service.php`'s JSON pass; a page's 500 shows the friendly page | `config/nginx/default.conf.template` |
| V1313 eviction and blocking purges | `lazyfree-lazy-user-del yes`, so Moodle's `DEL` frees in the background. Evictions are counted in every load and soak check; legacy prod's Redis peaks at 37 MB with `noeviction` and has never evicted, against our 256 MB | Valkey 7.2.16 accepts and reports the setting | `templates/valkey-configmap.yaml`, §9 |
| V1314 load-test prerequisites | `loadTest.generatorPasswordSecret` sets `$CFG->tool_generator_users_password` (dev only); site-policy acceptance, theme assertions and maintenance listed; the generator's deadline is pod-level | Renders: the variable appears only when the Secret is named | `config.openshift.php`, `_helpers.tpl`, `values.yaml`, §9 |
| V1315 tokens held outside the cluster | Checked by hand: legacy's repository holds dev and prod tokens alike, so S16 isn't widened. Outside this plan, the owner knows legacy's repository lets every writer reach prod | GitHub API (read-only) | S16 |

### Found while fixing them
- **V1316: PHP's code cache hid every moodledata change from PHP-FPM.** With `opcache.validate_timestamps = 0`, the
  first test of V1301's fix still read stale. PHP-FPM had compiled `muc/config.php` and never read it again, and
  Moodle's `invalidate_opcode_php_cache` after a write clears only the writing process's cache (here the CLI, whose
  cache is off). The same applies to **language customisations** (`lang/*_local/`): a change saved on one pod would
  not reach the others until they restarted, where legacy re-reads files on every request. Fix: moodledata is excluded
  from the code cache (`opcache.blacklist_filename`); the code itself, immutable in the image, stays cached without
  file checks. **Tested:** with PHP-FPM running, a mapping change made from the CLI takes effect on the next request,
  in both directions, with no restart. `config/php/php.ini`, `config/php/opcache-blacklist.txt`, both Containerfiles.
- **The drain-style Valkey outage, rerun under v1.4:** Valkey stopped for 60 s under the same traffic; **0 of 1,105
  requests failed**; every user stayed logged in. v1.3's run lost 3, all in the second Valkey stopped, so a few
  in-flight failures remain possible.

### Asked of the next independent review
1. Check V1301–V1316 against the code and the tests above, and re-check the session and cache implementation as a whole.
2. Is the bounded interruption, with V1301, V1302 and V1316 fixed, a sound basis for a single Valkey?
3. Is the load-test specification (§9) now complete enough to schedule?

## 0.13 Changes in v1.5: Pass B run 2's findings (2026-11-27)

Pass B run 2 took 950003-dev through the commit point and live use, then all the way back to legacy (§14), with no data
lost ([passb-run-2.md](passb-run-2.md) has the results). Everything it found was in the tooling, and each item is fixed
and tested:

| Finding | What changed | Tested | Where |
|---|---|---|---|
| The return left `local_githubsync` uninstalled while legacy dev's code still had it (E7 isn't done on dev's legacy): legacy reported an upgrade pending | **`reverse-version-check`** compares legacy's actual code with the returned data before anything touches legacy; the two ways through are written down (finish E7 first, or reinstate after the switch, as run 2 did) | Stops on run 2's returned copy, naming `local_githubsync`; passes on the untouched freeze (455 plugins) | `local-pipeline.sh`, §14.2 |
| The handover's proofs were broken: a still-terminating php pod was checked, and the cron probe never got its script (`oc debug -- <command>` passes no stdin) | Shared proofs in `which-db.sh` | In dev: the undo and the second switch both proven | `which-db.sh`, §14.6 |
| `bailout-unswitch.sh` would have reset the fenced new stack's env (no release name), and failed on bash 3.2 | It names the release; empty-array safe | Dry runs in dev touch legacy's 3 consumers only | `bailout-unswitch.sh` |
| The switch scripts hard-coded the capture name | `CAPTURE` (default `prereturn`), also exported by `legacy-cleanup.sh` | Dry runs in dev with run 2's capture; an unknown name is refused | §14.6 |
| The `fenced` deploy failed its check while cron was still in its 30 s shutdown | The workflow waits for the app pods to go, as `writer-fence.sh` does | actionlint | `deploy-950003.yml` |
| The local counts mistook Crunchy's `pg_stat_statements` views for tables; a Crunchy dump needed hand edits to restore locally | `mdl_` base tables only; a `load-pg` step | Run 2's fenced dump: 511 tables, 1,058,676 rows, identical | `local-pipeline.sh`, §14.2 |
| The hourly incremental and the 01:00 differential share a minute, so one fails on pgBackRest's lock every night | Incrementals at minute 15 in every profile and the default; a lint guard | The guard passes, and fails on the old schedule | values, `lint.yml` |
| Two single `oc exec` streams of about 130 MiB arrived short with exit status 0 | `offsite-copy.sh`: chunks checked against their size and file count in the pod, retried; local `oc` updated to 4.18.56 | Dev, read-only: 4 chunks, every SHA-1 right; locally: a deliberately truncated stream retried | §13.3, §14.8 |
| The new stack's moodledata backup alerted on every legacy gap (1,399 in dev) | A known-gaps ConfigMap at §13.2, named by the profiles; mounted optional, with an explicit alert if it's missing | Render | chart, §13.2 |
| `state-restore.sh` reported a phantom ConfigMap difference when a read failed | Retry once; only NotFound counts as missing | Dry run in dev | `state-restore.sh` |
| No tool returned files add-only | `return-files-job.yaml` | Used in run 2: 2 files added, 6,122 intact | §14.4 |

**Not yet applied in dev:** the scripts in the images need a fresh `build-exact`; the chart changes take effect at the
next deploy (the stack is fenced, so the `fenced` profile); dev's `psa-moodle-known-gaps` ConfigMap is a cluster change
for the owner to approve.

## 0.14 Changes in v1.6 (in progress): the review of v1.5 (2026-11-30)

The independent review is in [replatform-950003-v15-review.md](replatform-950003-v15-review.md). Every finding is
answered below. Its disposition still holds: test's window also needs the pre-test evidence in §9's matrix, and Pass C
for test above all.

| Finding | What changed | Tested | Where |
|---|---|---|---|
| **V1501 (blocker)** <ul><li>`--abort` and the clean-up dropped `moodle_bailout` without proving it was theirs or unused.</li><li>A retry could reuse an old record.</li><li>Clean-up progress was keyed by namespace.</li><li>A committed return's database looked disposable.</li></ul> | `return-guard.sh`: <ul><li>a `RETURN_ID` bound to the cluster, namespace, Galera, capture, checksum record and dump;</li><li>state kept on the database itself (`COMMENT`), tagged `handover` before anything is granted and `live` by `commit`;</li><li>a fresh proof before every import and drop, and the drop re-checks the tag in the same session.</li></ul> Also: `legacy-cleanup.sh` keeps progress per return and refuses an unfenced legacy; `unrestrict-routes.sh` won't open legacy on `moodle_bailout` before the commit. No force flag. `RETURN_ID` replaces `CAPTURE` for the switch and the clean-up | **Locally, 118 checks:** <ul><li>a paused live `moodle_bailout`;</li><li>stale progress and marks;</li><li>failed reads: pods, a Secret, the backup's mount, the database;</li><li>partially restored consumers: a template, a running pod, the backup's mounted file, a leftover grant;</li><li>ownership, bindings, the commit gate.</li></ul> **Read-only against dev:** nothing names it; all 5 Galera nodes Primary and Synced. **Galera's drop path: Set A drill 4** | §14.0, §14.3, §14.6, §14.8, §14 Abandon; `return-guard.sh`, `bailout-import.sh`, `bailout-switch.sh`, `legacy-cleanup.sh`, `unrestrict-routes.sh`, `test-return-guard.sh` |
| **V1503 (major)** <ul><li>The switch back ignored every restore error, proved only php and cron, and then revoked the grant.</li><li>The switch's backup retarget could match nothing and still succeed.</li><li>The php proof stopped waiting without failing.</li><li>A restore could skip maintenance yet still reopen cron and Routes.</li></ul> | <ul><li>`state-restore.sh` stops on read or apply errors and before cron and Routes when php or maintenance is unresolved, and compares again after applying.</li><li>`bailout-unswitch.sh` accepts only "matches" or "differences" from a dry run, rolls out, and proves every consumer before revoking: php in every pod, the cron probe, nothing naming `moodle_bailout`, the running backup's target.</li><li>The switch needs exactly one target line, reads it back and sees it in the restarted pod; a re-run carries on.</li><li>`prove_php` fails if a pod is still terminating.</li></ul> | **Locally, 48 more checks**, against a fake cluster whose pods follow their Deployments: <ul><li>failed reads and patches;</li><li>a patch that doesn't take;</li><li>a stale backup mount;</li><li>a consumer outside the capture;</li><li>a pod stuck terminating;</li><li>maintenance unresolvable or not reading back (Routes untouched);</li><li>the happy paths, with the grant kept until the end.</li></ul> **Read-only against dev:** the dry runs match `passb3-precutover` | `state-restore.sh`, `bailout-unswitch.sh`, `bailout-switch.sh`, `which-db.sh`, `test-fake-oc.sh`; §8.3, §14.6 |
| **V1502 (major)** <ul><li>The off-site copy's pipelines in the pod hid `tar` errors, so one existing and one missing artifact returned 0.</li><li>The download ignored `oc exec` failing.</li><li>The chunk was checked against its own possibly incomplete stream.</li><li>One test stood apart from the others and could reuse an earlier attempt's count.</li></ul> | `offsite-copy.sh`: <ul><li>for each chunk, a source manifest read in the pod separately from the copy: every selected path must exist, every file's SHA-256, with a count and checksum trailer;</li><li>the stream's own status counts;</li><li>a chunk counts only when its extracted files equal the manifest exactly;</li><li>every attempt starts clean;</li><li>`REQUIRED` names the artifacts the set must contain;</li><li>a missing or unreadable path isn't retried.</li></ul> | `test-offsite-copy.sh`, 28 checks: <ul><li>Codex's repro;</li><li>a listed file missing; a regex selecting nothing;</li><li>a REQUIRED artifact uncovered; an unreadable file;</li><li>streams short with status 0, corrupted, or failing;</li><li>a short manifest; a stream that never arrives;</li><li>a filedir name mismatch.</li></ul> Also run with the pod's commands in Debian's dash and Alpine's busybox. **Read-only against dev:** a real php pod (dash), where `lang` copies and verifies and `lang` plus a missing artifact fails with exit 1 | `offsite-copy.sh`, `test-offsite-copy.sh`; §13.3, §14.8 |
| **V1504 (major)** <ul><li>Pass C returns into a fixture beside legacy dev, but every return tool named legacy dev's own objects: `reverse-version-check` read `deploy/php`, the switch, proofs and maintenance used legacy's php and cron, and the return Job wrote `moodle-data`.</li><li>`LEGACY_NS` or `ENV_CONSUMERS` alone couldn't select the fixture.</li><li>§14.7 named `mdl_sessions`; legacy's tables have no prefix.</li></ul> | <ul><li>**Legacy targets** (`legacy-target.sh`, `targets/*.env`): one bundle per legacy names its php, web, cron, consumers, backup, volumes, paths, database, accounts and return database, and the label that scopes it. `legacy` is legacy's own names, unchanged; `fixture-test` and `fixture-prod` are the names each fixture must be built with.</li><li>Where a fixture exists, `LEGACY_TARGET` is required. A return binds its target and the bundle's SHA-256; a capture records its target and is restored only with it; Routes are opened only under their own target's gate.</li><li>Every return tool and proof takes its names from the target. `legacy-unchanged.sh` proves legacy dev untouched.</li><li>Also: `bailout-unswitch.sh` now loads the return (it used to fall back to a capture named `prereturn`); an interrupted import is journaled; a failed capture leaves nothing behind; the fence checks fail closed on unreadable lists.</li></ul> | **Locally, 53 more checks** (219): an open legacy dev beside a fenced fixture on one server; a full return into the fixture (import, handover, abandoned clean-up) with legacy's objects, maintenance, grants, return database and frozen `moodle` byte-identical afterwards; every refusal (no target, the wrong capture, the wrong target, a fixture Route under legacy's gate, a bundle with an unknown key, a bad value, code in a value, or changed mid-return). **Read-only against dev:** resolves to `legacy`; captures identical to tonight's; the fence check, fence dry run and restore dry run as before; `legacy-unchanged.sh` passes; a return record opened, checked and closed | `legacy-target.sh`, `targets/`, `legacy-unchanged.sh`, `state-capture.sh`, `state-restore.sh`, `which-db.sh`, `legacy-services.sh`, `verify-legacy-fenced.sh`, `legacy-fence-infra.sh`, `frozen-checksums.sh`, `return-guard.sh`, `bailout-*.sh`, `legacy-cleanup.sh`, `unrestrict-routes.sh`, `local-pipeline.sh`, `return-files-job.yaml`; §8.3, §9, §14 |
| **V1505 (major)** A successful return leaned on legacy's retargeted backup job, whose checks miss a failed dump and whose weekend runs were incomplete; and the frozen pre-cutover dump can't protect work written after legacy reopens | <ul><li>S6 defines "verified": our own set, checked by its content (pipeline status, archive, footer, table list, a local load matching the source; files by hash; the off-site copy against source checksums). Legacy's job, and its incomplete weekly tier, never count.</li><li>§14.8: our own checked set of `moodle_bailout` before legacy reopens.</li><li>While legacy runs on it: one every day, weekends included, until the replatform is retried or a repaired job is proven.</li><li>§15 and E7 follow.</li></ul> | Procedure; its first use is Pass C's full return | S6, E7, §10, §14.8, §15 |
| **V1506 (major)** A single Valkey that php loses while it keeps its data (a partition, DNS, a NetworkPolicy) can serve entries that weren't invalidated meanwhile; the runbook had no recovery for that and claimed too much | <ul><li>§13.5: how an operator recognises that case (Valkey not restarted, plus slow pages, the friendly page or a network incident) and the recovery: `purge_caches.php` (or `FLUSHALL`), recorded.</li><li>When unsure, purge: it costs a cold cache, never data.</li><li>V1302's claim narrowed.</li><li>The connectivity-loss drill added to the pre-prod cache drills.</li></ul> | Moodle's store read: it reports the failure only through `debugging()`, which production doesn't log; the drill is pre-prod | §0.12, §9, §13.5 |
| **V1507 (minor)** The drill split wasn't recorded; §9 still asked for two clean runs of the whole matrix; run 2's "Pass B passed" said more than it showed; the soak used a night before its load | <ul><li>§9's exit gate states the split, with an evidence matrix: done, passed, not run, and before test or before prod.</li><li>Patched paths are listed with how they were re-proved; nothing unrun is called passed.</li><li>The decision log records the split.</li><li>Run 2's record is narrowed.</li><li>The soak's nights are the first two after Pass C's load.</li><li>Set A's notes, tonight's included.</li></ul> | n/a (records) | §9, §16, `passb-run-2.md`, the weekly plan |
| **V1508 (minor)** The daily scan builds from moving branches, so it doesn't certify the exact images a window deploys | <ul><li>`build-exact` scans what it pushed, by digest from the registry, and the environment's pinned Valkey.</li><li>It saves the counts with the digests and commit, and fails on a fixable CRITICAL after saving the digests.</li><li>The window's checklist names the build, the deploy and their commits.</li></ul> | yamllint, shellcheck of the step; its first real run is the next `build-exact` | `build-exact.yml`; §8.2, §9 |
| S16's check flagged dev's own default image-pull group as an outsider: its name contains the namespace, so it never matched test's | The namespace's own service-account group counts as its automation | Read-only: test → dev clear; prod → dev one user, for the owner before prod's Pass C | `access-diff.sh` |
| Set B (2026-12-01): one 62 MiB file's stream arrived 0.4 to 1.3 MiB short three times with status 0; test's `lang/` is empty, which `fixture.sh check` refused; the first build's code extraction failed on the archive's `./` entry (GNU tar 1.35, not the volume root's owner) | <ul><li>`offsite-copy.sh`: the pod's commands pause 2 s (`OFFSITE_PAUSE`) before they exit, since whatever is still in transit at exit is lost (the exit race);</li><li>`fixture.sh check` requires `filedir/` and `secret/`, and counts `lang/`.</li><li>`fixture.sh` extracts the code with `--strip-components=1`; `check` confirms every member is under `./`.</li></ul> | <ul><li>Read-only on test: short twice without the pause, whole twice with it.</li><li>`test-offsite-copy.sh` 34 checks, 6 new: the race reproduced, failing without the pause and whole with it; dash and busybox, 32 checks each.</li><li>`test-fixture.sh` 183 checks, its volumes' stand-in now Debian trixie as a non-root user: the old extraction fails there as in dev.</li><li>Test's copy: 133 chunks, 7,233 files, no retries.</li></ul> | `offsite-copy.sh`, `fixture.sh`; §0.14 |


**Also in v1.6: the Pass C fixture builder (2026-12-01).** `fixture.sh` builds, checks and deletes a target's isolated
legacy fixture (§8.3, §9). It renders the fixture from the target's recovery package through one reviewed
transform, `fixture.jq`, and `restart-proof.sh` now proves a fixture against that same render. **Locally, 181 checks**
(`test-fixture.sh`):
- the render of a package shaped like test's, and 16 refusals;
- a read-only check and 15 refusals;
- a full build on a stand-in database and registry;
- a dump whose trigger names other databases, refused by the fixture's own account;
- a second build that changes nothing;
- an interrupted code load extracted again, and a volume holding foreign files refused;
- the restart proof catching drift;
- the deletion and its refusals;
- legacy dev's objects, data and grants unchanged throughout.

**Read-only against dev,** with test's real package (2026-12-01):
- the selectors, the egress policies, Galera (5 nodes Synced) and every quota pass;
- free space fails on nodes 0, 1 and 3 for a 400 MiB dump (§9 "Isolated legacy fixture").

The run also found a fault in the restart proof that predates the fixture: a template difference ended the script
before it printed what differed.

**Set B step 1: test's data (2026-12-01, read-only on test; owner's go without waiting for 17:00).** Test was in
maintenance, with no log events since 09:05.

**The dump** (`mariadb-dump --single-transaction` on `mariadb-galera-4`, the 2026-11-17 method) took 3 s: 10 MB
compressed, 72 MiB uncompressed.
- It has the footer and the same 713 tables as live, with no views or triggers.
- Its rows equal live's in 712 tables. The exception is `task_log`, where cron wrote 19 rows after the snapshot, as on
  17 November.
- It loads into a local MariaDB 10.6.20, where every table's rows equal the dump's.
- It references 7,241 files (1,708 MiB), none with two sizes. Nine are missing from test's own filedir, so the fixture
  lacks the same nine.

**The files** (`offsite-copy.sh`, 133 chunks of at most 64 named files and 32 MiB) arrived complete: 7,233 files, every
SHA-1 right, no retries, in 15 minutes. Test's `lang/` is empty, as prod's is.

The copy needed two fixes:
- **The `oc exec` exit race.** On the first attempt, one 62 MiB file arrived 0.4 to 1.3 MiB short three times, with
  status 0. Read-only on test, the same `oc exec` arrived short twice when the pod's command exited at once, and whole
  twice with a 3 s pause before it exited. Whatever is still in transit when the command exits is lost: this is also
  what cut Pass B run 2's 130 MiB streams.
  - The pod's commands now pause 2 s before they exit (`OFFSITE_PAUSE`), and a chunk still counts only against the
    source manifest.
  - `test-offsite-copy.sh` has 34 checks; the 6 new ones reproduce the race: the copy fails without the pause and
    arrives whole with it. Under dash and busybox, 32 checks each.
  - Chunks named path by path (3.5 KB each) were first copied read-only from dev: 128 files, every SHA-1 right.
- **`fixture.sh check` no longer requires files in `lang/`.** `filedir/` and `secret/` are still required.
  `test-fixture.sh` now has 183 checks.

**The first `build --apply` stopped in phase 4, safely.** Phases 1 to 3 had completed:
- the three images were in dev's registry, read back by their digests;
- all 22 objects existed, with the Deployments at 0;
- `moodle_fx_test` was loaded as its own account in 31 s, with 713 tables on all 5 nodes.

The code archive's root entry `./` has mode 777. The loader runs as the namespace's unprivileged user, which doesn't own
the volume's root. GNU tar 1.35 (the php image is Debian trixie) changes an existing directory's mode even with
`--no-overwrite-dir`, so the extraction failed with "Cannot change mode to rwxrwxrwx". The tests had extracted as root,
with tar 1.30.

Now:
- the code is extracted with `--strip-components=1`, and `check` first confirms every member is under `./`;
- the tests' volume stand-in runs Debian trixie as a non-root user on root-owned volumes;
- with the old extraction the tests fail exactly as dev did, and with the fix they pass.

**The resumed build passed (17:47Z to 17:59Z, 13 minutes).**
- Phases 1 to 3 recognised their work.
- The failed attempt had in fact extracted all the code: file for file, the volume equals the package's 30,532 files. The
  data volume equals the copy's 7,233.
- php and the cron probe are on `moodle_fx_test` (version 2024100711.03).
- The restart proof's checks passed: templates equal the package, images by digest, the code exactly, the login page
  (HTTP 200 under test's host name), and a cron run.

**Then the restart proof with `--apply`** (the owner's separate approval) replaced one php, one web and one cron pod of
the fixture's own. The fresh pods passed every check again. `legacy-unchanged.sh 950003-dev passc-test-legacy` passed
after the build and again after the pod replacement.

**Set B step 3: test's data in `dev-pass-c` on test's build (2026-12-01, 18:24Z to 19:40Z; owner's go, both gates
approved by the owner).**
- **The local conversion** (`local-pipeline.sh test all`) used test's own code, which equals the recovery package file
  for file. It took 89 s:
  - every version matches: core `2024100711.03`, and 455 plugins in both code and database;
  - the 196 reviewed extra tables and the trigger were dropped;
  - E7 on the copy changed only the documented hashes;
  - no NULL needed filling;
  - `tool_dbtransfer` took 52 s; 511 tables and 302,965 rows are identical to the source;
  - `compare-local.sh test forward`: only D6's three tables and `log_display`, as in Pass B.
- **Before the install:**
  - `chart-storage-budget.sh`: `dev-pass-c` claims 23 GiB, 29.1 GiB with the fixture, against 28.6 GiB free (which
    already counted the fixture's 6.1);
  - `check-collisions.sh`: one finding, Pass B's own M2 policy (`psa-moodle-to-elm-mock`), whose purpose is to select
    the release's php and cron. It stays inert while outbound is off;
  - no chart NetworkPolicy selects the fixture's pods.
- **`bootstrap` (run 46714365911), then the load:**
  - the moodledata copy Job read the fixture's `fx-test-data` read-only (`SOURCE_PVC`, new). 7,232 files are intact; the
    9 missing are test's own, as known; no file has a wrong size or SHA-1; `secret/` and the API-test state are
    identical;
  - `psa-moodle-known-gaps` holds those 9;
  - `pg_restore` took 4 s in one transaction, then the backup role's grants were checked;
  - 511 tables and 302,965 rows equal the local conversion's;
  - the referenced list equals the dump's but for one `local_githubsync` `assets` file, which E7 removes on the copy.
    Test's window follows E7 on test, so its dump won't have this difference.
- **`precommit` (run 46724581918):**
  - the version check passed;
  - every outbound-guard value is correct, and the cache configuration is Valkey's;
  - the site is in web maintenance (test's database came that way) and has no sessions;
  - caches were purged, and the search index rebuilt in full (24 areas, 2,943 documents);
  - the encryption canary decrypts with test's key;
  - the temporary Route admits only the reviewer addresses, and serves `X-PSA-Stack: psa-moodle`;
  - legacy dev is unchanged and the fixture still runs.

**Set B step 4: acceptance on the copy (2026-12-02, 02:09Z to 02:43Z; the owner in the browser).**
- **Sign-in:**
  - the owner used the copy's local `admin` (id 2), the only site admin under the guard (`REVIEWER_ADMINS=2`);
  - they set its password on the copy only, not its email;
  - SSO can't be checked on a copy, because it is registered only for test's hostnames.
- **Reviewer-only access (S15, G2):**
  - a real test site admin, the owner's own manual-login account, reached only the maintenance page from an allowed
    address: one `user_loggedin` and nothing after it;
  - a phone on cellular couldn't connect;
  - `reviewer-write-check.sql` since the Route opened found 90 writes: 89 by the reviewer, and 1 by "not logged in",
    which was the planned search reindex from the command line.
- **Outbound and headers (V503):** `/local/githubsync/` pages return 404, and responses carry `X-PSA-Stack:
  psa-moodle` and no software versions.
- **Courses, checked by the owner, all good:**
  - course pages, images and files;
  - H5P of both kinds (course 49 has 34 `mod_hvp` activities; course 73 has 25 core H5P);
  - a lesson, a book and a quiz preview;
  - the gradebook, search, and the reports including All backups;
  - the unoconv and Ghostscript tests.
- **Schema:** `check_database_schema` on the copy says "Database structure is ok". The MariaDB-side
  `local_psaelmsync_logs` items go away with the conversion.
- **Timings against live test** (both sites nearly idle):
  - **Login page:** 5 anonymous loads each, medians 156 ms against 179 ms.
  - **Course 49 as a site admin:** one load each in Firefox, cache disabled:
    - the page itself 0.74 s against 1.76 s, plus 0.10 s for a new connection on test;
    - DOMContentLoaded 0.84 s against 2.09 s;
    - load 1.40 s against 2.54 s.
  - **Reading the numbers:** legacy streams a page while it builds it, so its "Waiting" is small (37 ms) and its build
    time shows under "Receiving". The new stack sends the page once it is built, so compare the totals.
  - **Compression:** the page is 1.09 MB of uncompressed HTML on both stacks (§12, last item).
- **Largest `.mbz` (V1303):**
  - test's largest, 62.9 MiB, is in other users' private backup areas, so the owner's own 62.7 MiB backup was used. It
    was added on the copy to `admin`'s private backup area as a file record with the same stored content;
  - it was restored through the web as a new course (76 activities, 740 files) and finished OK, in under 30 s from
    "Perform restore" (61 s with the wizard);
  - the php container's high-water mark was 543 MiB, including page cache (224 MiB before), against its 3 GiB limit
    and PHP's 2048M. There was no OOM, no restart and no PHP error;
  - test has async backups off, so a restore runs in the page request. The copy's Route and nginx allow 900 s, and
    legacy test's Route allows 180 s.
- **An accidental backup on live test:**
  - the owner, believing they were on the copy, started a backup of course 52 on test, then went back in the browser;
  - its record stopped at "executing" and no file was written. A backup only reads the course, and Moodle's cleanup
    removes what is left;
  - the copy shows "In maintenance mode" at the top, and test doesn't.
- **Soak:**
  - the nightly moodledata backup was unsuspended by hand, with the owner's approval, so the nights are 2 and 3 December
    at 02:30 Pacific;
  - no profile combines outbound off with the nightly backup, so any deploy to dev before then suspends it again.

**Soak night 1 (2026-12-02, 09:30Z):**
- **The local time:** 02:30 in BC is 09:30Z. BC is now on UTC−7 all year, and the time-zone data in the images, the
  Kubernetes scheduler and the Mac agree.
- **The nightly moodledata backup** published its set:
  - this was the copy's first set, so it was a full one;
  - the pause was 94 s, a 9 s drain and an 84 s capture, against limits of 300 s each;
  - 7,576 files were captured; the other 9 are the known gaps;
  - the database gate passed.
- **The rest of the night:**
  - the 03:30Z integrity check passed;
  - nothing restarted, the fixture included.
- **Night 2** is 3 December at 09:30Z.

**Found: times shown an hour behind, on both stacks.**
- PHP 8.3.37's own time-zone database (2026.1) still puts America/Vancouver at −08:00 in December.
- Moodle's site time zone is America/Vancouver, and 1,205 users use the site default.
- So both stacks show BC times an hour behind, and legacy test's runtime, seen in the fixture, does the same. It isn't
  a migration difference.
- Proposed fix, for the owner to decide: the PECL `timezonedb` extension in the php and cron images, in a build after
  test's window.

**Set B step 5: the full return into the fixture (2026-12-02, 20:29Z to 23:23Z; each block approved by the owner).**
§14 ran with `LEGACY_TARGET=fixture-test`, so the fixture stood in for test's legacy:
- its frozen database `moodle_fx_test`;
- its own pods;
- the return database `moodle_fx_test_bailout`, on legacy dev's Galera.

The owner agreed five blocks and both go/no-gos beforehand. The latest abort was 06:00Z, so that the copy would be back in
its normal state before the 02:30 soak run.
- **Block A, the fixture made like test at the cutover (20:29Z to 20:40Z):**
  - **E7 on the fixture.** Its plugin code and rows were saved first.
    - `uninstall_plugins.php` and `upgrade.php` both succeeded.
    - The only settings that changed were in E7's allowlist, plus githubsync's own 3 rows, which were removed.
    - Cron ran clean afterwards.
    - The fixture's recovery package predates E7, so a rebuild is now the package plus E7's commands.
  - **Frozen like a cutover:**
    - the open state was captured (`passc-test-precutover`);
    - then maintenance was turned on, the fixture drained, and cron set to 0;
    - `verify-legacy-fenced` said FENCED;
    - none of the 5 nodes had a fixture connection;
    - `legacy-unchanged.sh` passed.
  - **§14.0:**
    - the `passc-test-prereturn` capture;
    - 710 tables unchanged for 5 minutes, then the official frozen checksums recorded;
    - every Galera node had at least 2.0 GiB free, against the 107 MiB frozen database;
    - `reverse-precheck` found no collisions in 79 unique indexes;
    - `return-guard.sh new` opened the return.
- **Block B, the copy fenced (22:14Z to 22:20Z):**
  - **The fence:** `deploy-950003` with `fenced` (run 46982908059, the gate approved by the owner) took 4 minutes, and
    `verify-fenced` passed again locally.
  - **Quiescence:** `quiescence-pg.sql` was run twice, a minute apart. It found no unexpected session, and the row
    counters didn't move.
  - **ELM end-mark (DR06):** the copy's last psaelmsync log, its last run and its latest course completion equal the
    frozen fixture's. So nothing was left for ELM to reconcile.
- **Block C, the data converted, imported and checked (22:27Z to 22:34Z, 6 minutes):**
  - **Dump:** `pg_dump` of the fenced copy took 6 s (11 MiB).
  - **Conversion:** the reverse `tool_dbtransfer` took 44 s.
    - Its 511 tables and 305,744 rows equal the copy's. That's 2,779 rows more than at the load, added by the copy's
      use since then.
    - `compare-local.sh test reverse` differs only in `log_display` (R1).
  - **The return dump** (10 MiB):
    - `bailout-dump-check` ACCEPTED it: 511 tables, 0 problems;
    - `reverse-version-check` against the fixture's code: every version matches. Core is `2024100711.03`, with 454
      plugins (E7 removed one).
  - **`bailout-import.sh`:**
    - 52 s, the load itself 29 s;
    - the per-table checksums equal the local source's for all 511 tables.
  - **Files:** 345 had arrived since test's dump (71 MiB).
    - The return-files Job added them in 72 s.
    - `check-filedir.sh` found 7,576 intact and the 9 known gaps, with nothing wrong.
  - **The frozen `moodle_fx_test`** still matched its record.
- **Go/no-go 1, then block D, the switch and its checks (22:43Z to 22:59Z):**
  - **The switch:** `bailout-switch.sh --apply` took 50 s. php and the cron probe both use `moodle_fx_test_bailout`.
  - **Cleanup:**
    - sessions were cleared (21 to 0);
    - caches were purged;
    - `upgrade.php --is-pending` found nothing pending;
    - web maintenance replaced CLI maintenance, as in §14.7.
  - **A temporary Route** to the fixture used the copy Route's reviewer allowlist.
    - The fixture's `config.php` builds `wwwroot` from the request's host, so a dev hostname works.
    - Test's real hostname must never be used in dev.
  - **The owner signed in through it as `admin`:**
    - no upgrade was pending;
    - course 98 (restored on the copy in step 4) and one of its files displayed;
    - a calendar event the owner created got id 956, above the 954 before the switch. Galera's
      `auto_increment_increment` is 5, so ids skip.
  - **SSO couldn't be checked,** as on the copy: it is registered only for test's hostnames (§14.7 checks it in
    test's window).
- **Go/no-go 2, the recovery set and the commit (23:02Z to 23:19Z):**
  - **The recovery dump** of `moodle_fx_test_bailout` took 5 s (10 MiB). It was verified by content: loaded into a
    fresh local MariaDB, its per-table checksums equal Galera's for all 511 tables.
  - **Its files,** by `offsite-copy.sh` from the fixture's php pod, took 925 s. All 7,578 files in 139 chunks were
    extracted, and every SHA-1 is right.
  - **The commit:**
    - `return-guard.sh commit` tagged `moodle_fx_test_bailout` live;
    - `state-restore.sh` from `passc-test-precutover` brought back the fixture's cron;
    - the temporary Route was deleted;
    - `legacy-unchanged.sh` passed.
- **Block E, the copy back to normal (23:20Z to 23:22Z):**
  - `precommit` (run 46993629402) ran. The owner had said to approve this gate without them, and it was approved
    through the API.
  - Then the nightly backup was unsuspended by hand again, ahead of night 2.
- **ELM after 4.5 minutes of the fixture's cron (23:23Z):**
  - psaelmsync's two tasks ran and recorded nothing;
  - nothing was queued to send;
  - the end-mark is unchanged.
- **3 of the fixture's 102 tasks failed, none because of the return:**
  - Two need outbound access, which the fixture's egress policy blocks.
  - `file_temp_cleanup_task` fails after any pod start, because legacy's `backuptempdir` is in the pod's `/tmp`. The
    fixture failed the same way on 1 December, before the return.

**Timings:**
- **68 minutes in all** from fencing the copy to its return (22:14Z to 23:22Z), including approvals and the owner's
  checks.
- **About 33 minutes of that was machine time:**
  - the fence 4, with its gate;
  - the checks 1;
  - the data return, from the dump to the verified files, 6;
  - the switch to web maintenance 2.5;
  - the recovery set 16, its files 15.5;
  - the commit and restore 0.5;
  - the copy back 2.
- **For test's window:** this was test's own data, so these machine times stand for a return during test's bail-out
  window. The recovery set's file copy is the longest step.

**Storage:**
- **`moodle_fx_test_bailout`** is 96 MiB, beside the frozen 107 MiB.
- **Galera:** with their binlogs, the nodes each used about 300 MiB.
  - Nodes 0, 1 and 3 went from 2.0 to 1.7 GiB free.
  - Nodes 2 and 4 now have 4.2 and 4.1 GiB.
- **The fixture's data volume** gained 71 MiB and has 2.2 GiB free.
- **Before prod's Pass C:** prod's fixture and return land on the same nodes. `fixture.sh check` measures the room, and
  the wider binlog purge is the owner's option.

**Found in step 5:**
- **A failed record left an empty file.** `frozen-checksums.sh record` against a local MariaDB needs
  `RP_LOCAL_PASS_FILE`.
  - Without it, the record stopped with an error but left an empty file.
  - The compare then reported all 511 tables as different. That failed closed.
  - Re-run with the variable, it matched (§14.3 now says so).
  - Since 2026-12-07 a failed or short record writes nothing and exits 2 ("SHORT READ"); see prod's Pass C return.
  - Follow-up: write the record atomically, and have `compare` refuse an empty one.
- **`return-guard.sh status`** needs `TARGET`, like its other commands.

**Dev's binlogs:** the purge and the corrected expiry are in §9 "Isolated legacy fixture". The S16 gate, run again
before the build, is clear for test → dev.

**Set B, soak night 2 (2026-12-03, 09:30Z): passed, so both soak nights (K1) passed.**
- The set published, linked to night 1's.
- No new files, so the capture took 0 s and the pause 9 s.
- The restore point and the database gate passed, with 2 of 7 sets kept and the volume at 35%.
- The integrity check, the differential and the hourly incrementals were all OK.
- No pod restarted: not the copy's, not the fixture's, and not legacy dev's.

**Set B step 6 (2026-12-03): passed.**
- **The fixture deleted** (`fixture.sh delete`), with legacy dev unchanged before and after.
  - *Lesson, again:* a Job that mounts another volume must be deleted before that volume, because `fixture.sh delete`
    doesn't know about unlabelled consumers.
- **The S12 combined restore at scale** (`restore-paired.sh`), from a named recovery set onto empty storage, in 4 min 17 s:
  - the files: 7,579 restored, 0 SHA-1 mismatches, nothing missing beyond the 9 source gaps; `secret/` and `lang/` match
    the manifest;
  - the database: the point-in-time restore to the set's restore point, and the check passed on its second attempt (the
    first hit Crunchy's role-password race, as in Pass A);
  - the extra check passed: each marker is present or absent as the restore point requires, a synthetic user
    authenticates, and a wrong password is refused.
- The restore's objects were deleted afterwards.

**Set B step 7, the soak's extras (2026-12-03):**
- **An alert fired on purpose:** the integrity check with a 1-hour threshold failed, and the owner received its email.
- **A pgBackRest full backup by hand** took 9 s. The differentials and incrementals had already run on schedule through
  both nights.
- **Every enabled scheduled task once, by hand, with the guard on:**
  - 95 runs, and only 1 failed: the H5P content-type fetch, which needs outbound access, as expected;
  - 30 tasks skipped, either disabled or their plugin disabled.
- **Finding:** a failed backup Job alerts twice, our email and the platform's `KubeJobFailed`, and the platform's keeps
  firing until the Job is deleted.
- **Not done:**
  - the 48 hours of metrics: the cluster's metrics API refuses our account, so the owner reads them in the console;
  - rotation to 8 sets, deferred with the backup-pause drills to before prod (§9).

**Test's window (2026-12-03): committed at 22:35Z.**
- The record is [test-window-2026-12-03.md](test-window-2026-12-03.md).
- E7 on test ran at the window's start, and prod's E7 moved into prod's window (§16).
- **Found in the window and fixed:**
  - **`9f80c6f`:** the moodledata backup's space check misread its volume through busybox `df` (two NFS volumes share a
    device number in the pod), so test's and prod's nightly runs would have failed. It now uses `stat -f` on the
    destination.
  - **`fac126e`:** `offsite-copy.sh` now handles a published set's read-only folders and pods without `find` (Crunchy's
    pgBackRest containers), with 34 of 34 local checks.
- **Procedure notes:**
  - the off-site reader goes on the ReadWriteOnce backup volume only after the backup Job (§13.3);
  - the CP3 SSO login shows in the write check (§13.2);
  - a dump taken after E1 carries `maintenance_enabled = 'cli mode'` (§13.2);
  - after E7 the frozen checksums cover 710 tables, not 713.

**Test's bail-out night 1 (2026-12-04): every §13.5 check passed; one finding.**
- **The checks:**
  - the files backup paused for 9 s and published its set;
  - the database backups, the integrity check and the pair-age check all OK;
  - the return precheck found no collisions in 79 unique indexes;
  - no PHP fatal errors;
  - legacy still frozen.
- **Finding: the cron liveness probe killed long cron runs.** The loop wrote its heartbeat only when a run ended, and
  the probe allows 10 minutes, so a run past about 12 minutes was killed.
  - A restarted container inherited the stale heartbeat from the pod's `emptyDir`, so it got only about 4 minutes.
  - **What triggered it:** test's automated course backups at midnight. Each builds the whole backup, up to 98 s, and
    then fails on the unwritable destination, the known May issue. Cron was killed twice.
  - The two course-backup tasks it was running were left marked as running. Moodle's daily lock clean-up marks them
    failed.
  - **For prod**, with more courses, this could become a kill loop.
- **Fix:**
  - the loop writes the heartbeat when it starts, and every 5 s while `cron.php` runs, for up to
    `cron.maxTickSeconds` (2 hours; Moodle stops starting ad hoc tasks after 30 minutes of a run);
  - only a stuck loop, or a run past that limit, is restarted.
- **Tested locally** in the cron image, with a stand-in for `cron.php`:
  - the old loop reproduces the stale heartbeat;
  - the new loop stays under 5 s old through a long run and passes on the exit code;
  - past the cap it stops beating;
  - the backup-pause path is unchanged.
- **Proven and deployed, 2026-12-04:**
  - **Dev:** `deploy-950003` run 47440452955 turned cron on in dev's copy, with the guard on. One cron run lasted
    16 min 51 s and did all 50 course backups, which were queued by hand. It had 0 restarts, the heartbeat was 0 to 4 s
    old every minute, and it ended with rc 0.
  - **Test:** `commit` run 47445708719, with the same images. Only cron restarted, and its first runs ended normally.

**Test's bail-out nights 2 and 3 (2026-12-05 and 12-06): every §13.5 check passed.**
- The files backup paused for 9 s and 10 s and published both sets. Saturday evening's weekly full, the integrity
  checks and the pair-age checks were all OK.
- No scheduled task failed over the two days. The return precheck found no collisions. Legacy is still frozen.

**Found over the weekend: test's backup repository grew about 235 MiB a day on an idle site.** At that rate its 3 GiB
volume would have filled around 18 or 19 December. Time-based retention of 8 days holds up to 15 days.
- **Hourly incrementals, about 6 MB each on disk.** Each one copied `mdl_task_log` whole: cron writes to it every
  minute, and it's 16 MB raw and 1.7 MB stored. Its indexes and `pg_statistic` were copied whole too. On top of that
  comes the backup's 1 MB manifest, which pgBackRest stores twice.
- **WAL, about 3 MiB an hour:** one segment a minute (`archive_timeout`), mostly page images.
- **Fix (`542e48a`):**
  - pgBackRest's block incremental with bundling (`repo1-block`, `repo1-bundle`), so an incremental stores only the
    changed blocks of a changed file;
  - `wal_compression: lz4` through Patroni.
- **Proven in dev, 2026-12-06 evening.** Both settings apply by reload, with no Postgres restart.
  - **Block incremental starts only with the next full backup.** A file the same size as in the previous backup keeps
    that backup's block setting, and the setting can't change within a backup set (pgBackRest 2.56,
    `src/info/manifest.c`). So take a full by hand right after the deploy, or the saving waits for the weekly full.
  - After a full by hand, an hourly incremental stored 706 KiB instead of 3.2 MiB, about 3 MB on disk instead of 5.7.
  - A paired restore (S12) from the new format passed the first time, in 3 min 33 s, with every check clean.
  - **WAL compression didn't shrink the archive.** pgBackRest's own compression was already taking out the page
    images: about 3 MiB an hour before and after. It stays on, because Postgres writes 32% less WAL.
- **Live in test, 2026-12-06 19:42 PT:**
  - `commit` run 47736850253 (Helm revision 7), with no restarts, then a full backup by hand;
  - the first hourly incremental stored 512 KiB, where it was about 3.7 MiB;
  - the 20:30 PT integrity check passed, `pgbackrest verify` included.
- **Expected growth is now about 150 MiB a day,** about 75% of the volume at its peak. A day's measurements decide
  whether test's repository still needs to grow. (It did: the peak reached 80% on 19 December, and the repository
  went to 6 GiB on 21 December; see that entry below.)
- **`backup-integrity.sh` checks the repository's space:** it fails above 80% used (`MAX_REPO_USED_PERCENT`), and
  doesn't depend on metrics. The chart's `PostgresStorageFilling` alert matches the repository's PVC too. Whether the
  platform reports that volume's usage wasn't checked: we have no access to the metrics API.

**Set B step 8: test's copy deleted from dev (S16), 2026-12-06, 20:18 to 20:22 PT.**
- **Removed:**
  - the release, uninstalled;
  - its four PVCs (23 GiB), the backup PVC included;
  - the Secrets and ConfigMaps that Helm keeps, deleted by hand.
- **Left on purpose:** the GitHub deploy account and the ELM mock's NetworkPolicy. Neither holds data.
- Legacy dev was unchanged before and after. The deletion is dated in the window log.

**The pair-age check's false alarm, 2026-12-07.** Test's 09:00 PT check emailed "pair age unknown: the pgBackRest
repository can't be read", and the platform's `KubeJobFailed` followed. The repository was fine. The list of backups
had grown past 64 KiB (102 backups, 86 KB of JSON), and bash writes a here-string that large to a temporary file,
which the check's read-only container can't create.
- **Fixed in `27dca16`:** the script reads through pipes, and output that can't be parsed gets its own alert.
  Reproduced and tested in the ops image with a read-only root.
- **Deployed to test as helm rev 8** (owner-approved, 10:25 PT): only the ops image changed, in the integrity,
  moodledata backup and pair-age CronJobs, which also brings in the space check (`8cb536b`). No pod restarted.
  A pair-age run by hand reported the 02:30 PT pair usable. The failed Job was deleted to clear the platform's alert.
- `pgbackrest-gate.sh` uses the same pattern. It works because the backup Job's filesystem is writable.

**Prod's deploy access (step 3), 2026-12-07, owner-approved.** It matches test's and dev's:
- **In `950003-prod`:** ServiceAccount `psa-moodle-deployer`, RoleBinding `psa-moodle-deployer-admin` (ClusterRole
  `admin`, this namespace only) and token Secret `psa-moodle-deployer-token`. Checked: the token can create deployments
  in prod and can't read test or dev. A names-only inventory before and after showed only the deployer's objects added
  (its dockercfg Secret included).
- **GitHub environment `950003-prod`:** the owner as the only required reviewer, deployments from `main` only.
  - Secrets: `OPENSHIFT_SERVER` and `OPENSHIFT_TOKEN`.
  - Variables: `NAMESPACE`; `ALERT_TO` and `ROUTE_ALLOWED_SOURCES`, copied from `950003-test`; `REVIEWER_ADMINS=2`, to
    be confirmed against prod's data in Pass C; `FENCE_SERVICE=maintenance-message`, a Service that exists in prod.
  - `PUBLIC_WWWROOT` waits for Pass C, which reads which host legacy prod's Moodle uses.
  - *Both settled the same day; see the next entry.*
- **Undo:** delete the three objects, and the GitHub environment.

**Pass C for prod, the copy and the fixture, 2026-12-07, owner-approved.** Everything below was read-only on prod; the
changes were in dev only.
- **Set C step 1, the copy of prod (read-only):**
  - **Recovery package:** 30,532 code files matching the running pod, prod's images by digest, and 59 Secret names.
  - **Dump:** 15 s with `--single-transaction` on one Galera node. 719 tables, the same names as live; 1 trigger. Rows
    match live in 715 tables; the other 4 gained rows written after the snapshot (logs, a SCORM attempt, task log).
  - **Files:** the 8,775 referenced files plus `secret/`, 3 GiB, in 20 minutes. Every SHA-1 matched. Prod itself lacks
    3 referenced files (test lacked 9), which become prod's known gaps. Prod has no `psaelmsync_apitest_state.json`.
- **Settled from prod's data:**
  - `REVIEWER_ADMINS=2` is right: user 2 is prod's local `admin`, an active site admin.
  - **`PUBLIC_WWWROOT=https://learning.gww.gov.bc.ca`** (owner). Legacy prod sets `wwwroot` from each request's host,
    so either host works today. Links in course content use this host 137 times and the apps host 37, and it carries
    the custom certificate.
- **S16 access gate:** one account has access to dev but not to prod. The owner confirmed it may see prod's data, so
  the gate is cleared by the owner's confirmation. The name stays in the private run folder.
- **The fixture loads prod's trigger (`7447ecc`).** Prod's dump holds one trigger, and dev's Galera won't let the
  fixture's account create it: with `log_bin` on and `log_bin_trust_function_creators=0`, an account without SUPER gets
  error 1419. The dump also brackets the trigger with ``ALTER DATABASE `moodle` CHARACTER SET … COLLATE …`` lines,
  which in dev would change legacy dev's own database.
  - `fixture.sh` now moves each trigger block, and only the `ALTER DATABASE` lines next to one, out of the load. The
    administrator then creates the trigger, with its `DEFINER` set to the fixture's account.
  - It refuses a block that isn't exactly one trigger (a routine or event), a trigger that names anything but `OLD` and
    `NEW` (another database), and an `ALTER DATABASE` line anywhere else.
  - Tested against a MariaDB set up like dev's (binary log on, the trust setting off): 195 checks, including the
    refusals; legacy's character set unchanged; the trigger fires for the fixture's account, which itself gets 1419.
- **Dev's binary logs purged to 1 day on nodes 0, 1 and 3** (owner-approved), so prod's copy fits: 4.8 to 5.3 GiB free
  afterwards, every node Synced. The fixture check needs 2.4 GiB a node.
- **Fixture built in 24 minutes:** 719 tables and the trigger on 5 nodes; the package's 30,532 code files and the copy's
  8,776 files, each checked by SHA-256. The fixture runs prod's own images, on Moodle `2024100711.04`.
- **Restart proof passed** (one php, web and cron pod replaced): the templates equal the package, the code matches file
  for file, the login page renders, and cron runs. Legacy dev was unchanged after the build and after the proof.
- **Local conversion** (`local-pipeline.sh prod all`, 11 minutes):
  - prod's local code tree equals the package's code, file for file;
  - versions match: core `2024100711.04`, 455 plugins in code and database;
  - 202 extra tables and the trigger dropped on the copy, and E7 run on the copy;
  - Moodle's defaults filled 4,160 NULL `user.timezone` values (4,036 in November) and 1 NULL `course.format`;
  - 511 tables and 5,138,495 rows identical after the migration. The converted database is 1.5 GB, against test's
    164 MB.
- **Ready for `dev-pass-c` on prod's build (`ec9b44d`):**
  - the build has no critical findings;
  - the storage budget is 23 GiB plus the fixture's 6.1, leaving 5.6 GiB of dev's quota spare;
  - `check-collisions` found only our own ELM mock's NetworkPolicy, as in test's pass.
- **Test's automated course backups still fail in the new stack (O3).** Monday's run ended in error for 49 courses and
  unfinished for 1. Test is set to a specified directory, `/tmp/file-backups/courses`, which doesn't exist in the new
  cron pod. **Prod stores them in Moodle's course backup area** (`backup_auto_storage=0`), and they work there. Test's
  database and moodledata backups cover its courses either way. Switching test to prod's setting is a site setting, so
  it waits for the freeze to end (Q20).

**Pass C for prod, the copy on prod's build and the return, 2026-12-07, owner-approved.** All in dev; prod untouched.
- **`dev-pass-c` on prod's build (`ec9b44d`):**
  - A GitHub Actions incident orphaned the first bootstrap run: queued with no jobs, and neither cancel nor force-cancel
    would take it. An identical run replaced it (Helm revision 1).
  - pgBackRest's first backup failed 3 times with "hash does not match local hash" until the repository host's
    configuration caught up, as in test's pass (§9).
  - **moodledata:** the 8,778 referenced files are there, 8,775 intact plus prod's 3 known gaps (the
    `psa-moodle-known-gaps` ConfigMap). Sizes and SHA-1s match, and `secret/` is identical.
  - **Database:** `pg_restore` took 23 s, with the disk at most 61% full. The rows equal the local conversion: 511
    tables, 5,138,495 rows.
  - **`precommit` passed every guard check:** 2 site admins, psaelmsync off with empty tokens, githubsync absent, cron 0.
- **Acceptance (§15):**
  - caches purged and search reindexed (37 areas, 39,682 records, 31 s);
  - an encryption canary made with prod's key decrypts;
  - the Route allows 2 sources with a 900 s timeout. `X-PSA-Stack` is present, with no version headers, and
    githubsync's pages return 404;
  - **the login page** over 5 anonymous loads has a median of 154 ms on the copy, against 165 ms on live prod;
  - **the owner's browser checks passed.** Course 49 was timed as admin, warm, with the browser cache disabled. It is the
    largest visible course, with 139 activities. The document took 1.44 s on the copy against 1.61 s on prod, and the
    load event fired at 1.90 s against 2.01 s. Most of that time is the page rendering, which streams because PHP output
    buffering is off.
- **The largest `.mbz` restored through the web:** the 94.2 MiB automated backup of course 26, restored by the owner as
  a new course, 275.
  - Prod has `enableasyncbackup=1`, so the restore runs as an adhoc task, which is queued only once the role-mapping
    step is done. Cron is off on the copy, so the task was run by hand (`admin/cli/adhoc_task.php --id`).
  - The restore took 35.5 minutes and 4.77 million queries, about 0.45 ms each, so per-query round trips dominate.
  - **Course 275 matches course 26:** 6 sections, 54 activities, 743 files, 10,140 enrolments (the source has 10,141),
    122,590 grades, 406,180 grade-history rows and 268,410 log rows.
  - php peaked at 1.13 GiB of 3 GiB, page cache included, with no OOM kill and no restart. `check_database_schema`
    reports that the structure is OK.
- **Dev's binary logs purged in full on all 5 nodes** (owner-approved), leaving 4.6 GiB free a node for the return.
- **Step 5, the return into prod's fixture (§14 rehearsed).** It took 2 h 10 min from start to end, including approvals,
  2 deploy gates, the owner's validation and 2 false stops; about 60 minutes of that was machine time.
  - **A:** E7 on the fixture, which removed githubsync and changed only the expected settings. Then the freeze and the
    precheck: no collisions in 79 unique indexes. Then frozen checksums of 716 tables, and `return-guard new`.
  - **B:** the copy fenced and quiet over 60 s. The ELM end-mark is identical on copy and fixture; completions differ
    only by course 275's 235 restored ones.
  - **C** (18 min):
    - dump in 29 s;
    - the local reverse, counts and compare in 10 min: 511 tables and 6,259,278 rows identical, and only `log_display`
      differs (R1);
    - the return dump accepted, and every version matches;
    - the import in 5 min, with checksums equal;
    - no files to add.
  - **D:** the switch in 56 s. The owner validated: admin sign-in, no pending upgrade, course 275 and a file, and a probe
    event with a fresh ID.
  - **GNG2** (23 min):
    - the recovery dump, verified by a local load and checksums;
    - 8,776 files plus `secret/` copied off-site with 0 SHA-1 mismatches (19 min);
    - committed, with the precutover state restored and legacy dev unchanged.
  - **E:** the copy is back on `precommit`. The fixture ran 872 tasks in 40 minutes with only the 2 expected failures:
    registration, which needs outbound access, and temp clean-up, which hits legacy's missing `/tmp/backuptemp`.
    psaelmsync ran 17 times and recorded nothing.
- **Found by the return, and fixed:**
  - **`frozen-checksums.sh` took a short read for a change.** Over `oc exec`, a `CHECKSUM TABLE` result came back cut
    short (529 of 716 lines) with no error. The compare reported "differs: 0 table(s)" and stopped block A. A short
    *record* would have been worse: a partial baseline.
    - The script now requires one line per base table from a successful query, and retries 3 times.
    - Otherwise it exits 2, "SHORT READ", which is never a pass and never a difference, and `record` writes nothing.
    - This was proven on the frozen fixture (a match, a tampered record and a simulated truncation) and by
      `test-return-guard.sh` (219 passed).
  - **Web maintenance is `--enableold`, then removing the file (§5.10, §14.7).** `--enable` does nothing while
    `climaintenance.html` exists. So the rehearsal's `--enable`-then-remove left the fixture out of maintenance for
    under a minute. Only the owner's 2 sources could reach it, cron was off, and nobody signed in. A real return would
    hit the same case.
  - **A return takes about 3 GiB on each Galera node:** 1.1 GiB of database and 1.65 GiB of the import's binary logs.
    Prod has 6.8 GiB free on each node.
  - **Validation creates files:** an H5P activity makes an export on its first view. So the recovery file list is taken
    after validation, as GNG2 does.

**Pass C for prod, step 6: the fixture deleted and the S12 restore, 2026-12-07, 20:24 to 20:53 PT, owner-approved.**
All in dev.
- **The fixture deleted (S16):** `fixture.sh delete prod` removed 31 objects, both databases (the frozen one and the
  committed return) and both accounts, and left nothing on the 5 nodes. Legacy dev was unchanged.
  - Test's lesson held: step 3's Job `rp-moodledata-copy` still held `fx-prod-data`, so it was deleted first.
  - Galera is back to about 4.2 GiB free a node.
- **The S12 combined restore at scale passed** (`restore-paired.sh`), from a named recovery set onto empty storage.
  - **The set** was made on demand, as a Job from the suspended CronJob. As the copy's first set it captured everything:
    8,778 files in a 112 s pause (10 s draining, 102 s capturing; the limits are 300 s each). A first set with no
    previous one pauses about this long for prod's 3 GiB.
  - **The restore** took 476 s (test's took 257 s):
    - files in 70 s: 8,778 restored, 0 SHA-1 mismatches, and nothing missing but the 3 recorded gaps;
    - `secret/` and `lang/` from the set;
    - no upgrade pending, and the encryption canary decrypts.
  - **The extra checks passed:** the markers made before the pause are present, and the deleted one and those made
    after the pause are absent. The language customisation is there. A synthetic user signs in, and a wrong password
    is refused.
  - It restored correctly across a timeline switch (the replaced pod below).
- **Found:**
  - **The restore's check passed on its last allowed attempt.** Crunchy's new-cluster race ("no pg_hba.conf entry … no
    encryption") failed 4 of the check Job's 5 attempts (`backoffLimit: 4`); test's run failed 1.
    - One more failure would have left `restore-paired.sh` waiting 30 minutes on a Job that can't complete.
    - It also prints the first pod's log, here a failed one.
    - **To fix before the next drill:** wait until the restored database accepts Moodle's connection before the check,
      and print the succeeded pod's log.
  - **Prod's password policy** (8 or more characters, with a digit, a lowercase and an uppercase letter and a special
    character) refused the synthetic user's random password. The generator now guarantees one of each.
  - **The copy's database pod was replaced during the return's block A** (17:23:59 PT).
    - Postgres shut down cleanly, and the new pod found no leader and promoted itself to timeline 2. The copy was
      without its database for about 17 s.
    - It wasn't the operator (one StatefulSet revision, spec unchanged), and it wasn't a crash. A platform eviction or
      a node drain is most likely, but the events had expired by the time it was noticed.
    - It coincided with a 113 MiB dump into the pod's `/tmp`; the same dump 20 minutes later caused nothing.
    - Everything after it passed. Consider streaming the return's dump (§14.1) straight to the operator's machine.
- The copy keeps the S12 markers (a synthetic user, marker files, a custom string) until it is deleted.

**Test's nightly set not published, 2026-12-08: the backup gate's argument size.** The 02:30 PT run paused for 9 s,
reopened and copied, then waited 30 minutes for the database gate and stopped: "database gate not met within 1800s
(gate error): set not published; previous set kept". The platform's `KubeJobFailed` followed.
- **Cause:** `pgbackrest-gate.sh` passed the list of archived WAL files (6,958 segments, 173,950 bytes) and the
  `pgbackrest info` JSON (109,408 bytes, 127 backups) to jq as single arguments. Linux refuses one over 128 KiB, so jq
  exited 126 on every try; the caller discarded the message as "gate error".
  - Crunchy's `archive_timeout` of one minute archives up to 1,440 segments a day on an idle site, so a new repository
    reaches the limit in about 4 days.
  - Neither the drills nor dev would have found it: their repositories never grow that long.
- **Behaved as designed:** the site reopened at once, nothing was published, the previous set was kept, WAL archiving
  stayed healthy, and the alert fired.
- **Fixed in `efc52fc`:** the gate reads through pipes (and no here-strings), and the alert carries the gate's own error.
  Tested in the ops image on generated repositories: the same verdicts as before for every case, and a pass where the
  old gate exits 126, also with a read-only root.
- **Deployed to test as helm rev 9** (owner-approved, 11:23 PT): only the ops image, on the three backup CronJobs; no
  pod restarted. The failed Job was deleted after its log was saved. Prod takes the same ops digest.

**Prod's window (2026-12-09): committed at 16:29 PT.**
- The record is [prod-window-2026-12-09.md](prod-window-2026-12-09.md).
- Learners saw the maintenance page from 15:00:37 to 16:29:36 (1 h 29 min); legacy prod was frozen at 15:13:17.
- E7 on prod ran at the window's start, before the freeze, so test and prod no longer differ by `local_githubsync`.
- **Nothing needed a fix and a rebuild.** Found in the window, all handled in it:
  - the pre-copy's list from Set C (7 December) named 59 files deleted since, so the pre-copy Job failed (rsync 23)
    and alerted; the window's copy Job resumed onto it and verified everything;
  - the window's page checks must follow `learning.gww.gov.bc.ca`'s 303 to the login page;
  - live E7's allowlist needs legacy cron's `tool_task` `lastcronstart` and `lastcroninterval`;
  - prod doesn't divert mail: send the commit point's test email to the operator's own account (§13.3).
- **To do after the window:**
  - serve the fence page with `Cache-Control: no-store` (a browser kept it cached at `/` into CP2);
  - find where the "Page unavailable" maintenance wording shown to non-reviewers comes from;
  - test is on Moodle `2024100711.03` and prod on `2024100711.04`, as in legacy. `.mbz` courses still move test →
    prod; bringing test to prod's build is a separate change for test. *Done 2026-12-17: both run 4.5.17.*

**Test's backup repository hit 80% at its weekly peak (2026-12-19); grown to 6 GiB on 2026-12-21.**
- **What alerted:**
  - the chart's `PostgresStorageFilling` alert (above 80% for 10 minutes) fired on test's `psa-moodle-pg-repo1` from
    Saturday 19 December. So the platform does report this volume's usage, which the 6 December entry couldn't check;
  - dev's 20:30 PT integrity check that evening failed at 81%, and the platform's `KubeJobFailed` followed it;
  - test's check read exactly 80% and passed, because it fails only above 80%.
- **Cause: the weekly peak of time-based retention.**
  - With 8 days of recovery and a weekly full, the repository holds three full backup sets and about 15 days of WAL
    just before Sunday's expiry.
  - The schedules are in UTC, so the weekly full runs Saturday at 18:00 PT, and the expiry follows Sunday's 18:00 PT
    differential (test's expire log: 18:15 PT).
  - Test's 20:30 PT integrity readings: 73% on Friday 18, 80% on Saturday 19, then 52% on Sunday 20, after the expiry.
  - Test's WAL is about 90 MiB a day: one segment a minute (`archive_timeout`). Its fulls are about 31 MiB, its
    differentials 3 to 7.5 MiB, and a day's incrementals 17 to 23 MiB.
- **What didn't cause it:**
  - the 4.5.17 upgrade: 17 December's incrementals came to 22.6 MiB;
  - the window dumps, which sit on the database volume, not the repository.
- **Dev peaked higher than test.** Something rewrote dev's 1.7 GB copy of prod on 15 December, so each daily
  differential until the next full copied about 284 MiB.
- **Prod is fine:** its 8 GiB repository peaked at 42%.
- **Fix (`326529e`): test's repository from 3 to 6 GiB, proven first in dev (8 to 9 GiB).** Both runs used the same
  images as before, so only the repository's size changed.
  - **Dev, 12:45 PT:** `deploy-950003` run 50883649096 (`review`, `dev-pass-c`; Helm revision 19). The operator grew
    the volume about 3 minutes after Helm finished. No pod restarted.
  - **Test, 13:29 to 13:31 PT:** `commit` run 50892045372 (Helm revision 15), without maintenance mode. That was the
    owner's decision, because only the size changed and dev showed no restarts.
    - The newest backup before the run was the 13:15 PT incremental.
    - The volume grew during the run.
    - Every pod stayed the same, with 0 restarts. WAL archiving continued, and pgBackRest's status stayed ok.
    - Afterwards: 28% used.
  - Kubernetes logs a `Warning ExternalExpanding` event while the storage driver grows a volume. It's expected.
  - **Check the volume, not the run:** in dev, the run reported success before the volume grew.
  - Volumes can't shrink, so the rollback is to leave the repository at 6 GiB.
- **Next peak:** at last week's sizes, about 40% of the new volume.
- **Alert cleared:** the failed dev Job was deleted after its log was saved (owner-approved, 21 December), which
  clears the platform's alert.

**Legacy decommissioned (§12 steps 1 to 4): dev on 2026-12-15, test and prod on 2026-12-16 (owner's go each day).**
- **The record:** the owner's private folder `decommission-950003-20261215/`. It holds the lists, logs, saved manifests
  (Secret values removed), the archives and their checksums, and the scripts (`scale-legacy.sh` and `delete-legacy.sh`).
- **Step 1 (15 Dec):**
  - the pre-cutover dumps (test 2, prod 2) match their checksums, pass `gzip -t` and end with the dump footer;
  - the window file copies match their checksums;
  - both recovery packages read back 102 of 102.
- **Step 2, the unreferenced files (O1):** legacy's `filedir` minus psa-moodle's, compared by content hash.
  - Test has 115 files (1.56 GiB) and prod 617 (5.84 GiB). psa-moodle's `files` table references none of them.
  - The files psa-moodle lacks (test 9, prod 3) are missing on legacy too.
  - Archived with the top-level files, quarantine, `trashdir/` and test's `cdata_tools/` and `persistent/` folders:
    - test: 3 batches, 129 files, 1,673,962,907 bytes;
    - prod: 13 batches, 620 files, 6,270,153,128 bytes.
  - Each archive matches the pod's listing, and every `filedir` member's SHA-1 equals its name.
  - Dev's files weren't archived; they are nobody's data.
  - **Found:** `oc exec` drops the last few MB of a stream when the remote command exits, so the first attempts were
    truncated. The padding after each tar absorbs that, and the per-file check proves it.
- **Step 3, scale to 0 (15 Dec, Galera last, after 0 client connections on all 5 nodes):** dev 12:10 to 12:12 PT, test
  12:12 to 12:15, prod 12:35 to 12:37. psa-moodle's pods were unchanged.
- **The night at 0 (checked 16 Dec, 10:10 to 10:20 PT):** test and prod passed.
  - The pgBackRest backups and the moodledata set ran, and the integrity checks were OK.
  - No restarts, no failed Jobs and no 5xx responses (prod 3,318 requests in 20 hours, test 353).
  - The ELM sync ran, and prod had 0 task failures.
- **Step 4, delete by name from the reviewed lists:** each list has phase 1 (workloads), phase 2 (configuration and
  networking) and phase 3 (PVCs). The script refuses psa-moodle's objects, Routes to psa-moodle and mounted PVCs.
  - dev, 15 Dec 12:17 to 12:18 PT: 19, 118 and 12 PVCs;
  - test, 16 Dec 10:16 to 10:18: 14, 104 and 13 PVCs;
  - prod, 16 Dec 10:18 to 10:20: 16, 90 and 11 PVCs.
  - Each time, 0 listed objects remained, psa-moodle's pods were unchanged and the public hostnames served psa-moodle.
- **Kept on purpose** (`<ns>-not-deleted.txt`):
  - platform objects;
  - the namespace-wide NetworkPolicies (step 6);
  - people's and old CI RoleBindings, and old pull secrets, for the owner to decide on;
  - psa-moodle's Helm history;
  - dev's ELM mock.
- **The fence page stays.** `maintenance-message` was taken off test's and prod's delete lists on 15 Dec. It is
  psa-moodle's own fence page (`FENCE_SERVICE` in the GitHub environments, the `fenced` profile).
  - The dependency check had read cluster references and the repository, not GitHub environment variables, and missed
    it.
  - Dev's was deleted with legacy dev, then recreated from its saved manifest the same day for the 4.5.17 rehearsal.
- **Quota use afterwards (16 Dec):** prod used 2,253m of 7 cores, 8.5 of 32 GiB of memory and 39 of 144 GiB of storage.
  Test used 1,602m of 4 cores, 6.1 of 32 GiB and 15 of 96 GiB.
- **Still open:** steps 5 to 10. §12 marks each step.

**After the decommission (2026-12-17 to 23).** Each change has its own record:
- **Moodle 4.5.17 with `mod_hvp` 1.28.5, 17 Dec:** test 10:00 to 10:40 PT, prod 16:08 to 16:31 PT, each a window
  with maintenance mode, rehearsed in dev on prod's copy
  ([moodle-security-update-4.5.17.md](moodle-security-update-4.5.17.md)). It is one build for both, so test is on
  prod's build again (§10).
- **PHP 8.3.38, 21 Dec:** test at 14:54 PT, prod at 15:24 PT. It ran without maintenance mode, a day early, after the
  dev check: a rolling restart with no database change (same record, §4).
- **psaelmsync, 22 Dec:** H1 became commit `071eb19` on prod's own 1.7.4, with no version change and the same code
  that runs. The release of upstream `main` was dropped, because its `d089da0` holds the sync's high-water mark at a
  failed record (same record, §2).
- **S16, 23 Dec:** prod's copy was deleted from dev (§16).
- **The redis extension pinned to 6.3.0, 23 Dec (`db47fd4`):** PECL's 6.4.0 doesn't build, so no image could be built
  until it was pinned.
- **Health on 23 Dec (read-only):**
  - test and prod: every pod running, with 0 restarts;
  - prod ran 12,463 scheduled tasks in 24 hours with 0 failed; test ran 17,436 with 1 failed (a course backup:
    `mod_pathcurator` declares backup support but ships no backup code);
  - the 20:30 PT integrity checks passed in all three namespaces;
  - backup repositories: prod 42% of 8 GiB, test 34% of 6 GiB.

## 1. Summary

| | |
|---|---|
| **What** | Replace moodle-nginx with the psa-moodle Helm chart. **moodle-nginx** is MariaDB Galera ×5, Redis with Sentinel, a Go redis-proxy, a pod-health-monitor, and template/DeploymentConfig deploys driven by GitHub Actions. **psa-moodle** is nginx, PHP-FPM and a cron Deployment, with Valkey and Crunchy Postgres 15 plus pgBackRest. |
| **Where** | The existing namespaces `950003-dev`, `950003-test` and `950003-prod` on Silver. |
| **Why there** | 950003 already has 4 CPU / 32 GiB / 96 GiB per namespace; dev and test fit without any request. The new project set (ad4087 on Gold) cannot run anything without a quota increase. |
| **How** | Install the new stack beside the old one under different names. Data is **copied, never moved**. At cutover, legacy is frozen and both public Routes are repointed. Legacy stays intact, frozen and **running** (in maintenance, cron at 0) for a short bail-out window, and is removed only after sign-off. |
| **Order** | Local → dev → test → prod → decommission. |
| **Platform requests** | **Prod: one temporary request for CPU and storage** (D1), until decommission. Drafted in [quota-request-950003-prod-temporary.md](quota-request-950003-prod-temporary.md): **4 → 7 cores and 96 → 144 GiB**. Test and dev fit today. |
| **Commit point** | The first action that can produce an external effect (S11). Before it, rollback loses nothing. After it, going back is a second migration (§14). |

## 2. Environment roles (`CLAUDE.md` is authoritative)

| Namespace | Users | Treat as |
|---|---|---|
| `950003-prod` | Learners | Production |
| `950003-test` | Course developers and instructional designers, who build courses here | **Production** |
| `950003-dev` | Nobody; ephemeral | The only cluster target for experiments |

## 3. Safety rules

- **S1. Legacy is not modified** until Phase 5, except through these exceptions. Each one is its own approved step with a
  written undo:
  - **E1** Maintenance mode on or off, using the exact commands in §5.10, and always back to the recorded starting state (S14).
  - **E2** Scaling **legacy cron** to 0 at the freeze, and back to its recorded count at a rollback or return. Legacy web,
    php, Redis, Sentinel and redis-proxy **keep running** (D1); scaling them is not part of this plan.
  - **E3** Repointing the public Routes' backend, timeout annotation and target port (§13.2), including pointing them at a
    maintenance page as a fence (S13, S14). Certificates are never changed.
  - **E4** Pausing automation before coexistence in each namespace, with restoration conditions (§9):
    - legacy `build.yml`, plus `scheduled-rebuild.yml` (already disabled on 2026-11-18);
    - the legacy pod-health-monitor, scaled to 0;
    - **psa-moodle's own deploy workflow** (RB12): no automatic deploy or upgrade reaches 950003 during a migration or
      bail-out window.
  - **E5** Return writes, during a return only (§14):
    - create the database `moodle_bailout` and an import account limited to it;
    - load a validated single-database dump into it;
    - add files to legacy moodledata (add-only);
    - restore durable dataroot items per the reviewed inventory;
    - grant the application account `moodle@%` privileges on `moodle_bailout.*` (DR01);
    - set `DB_NAME=moodle_bailout` on legacy php **and** cron (cron stays at 0), and on every other consumer in the
      reviewed inventory; they restart (DR02);
    - retarget legacy's database backup to `moodle_bailout` (DR05);
    - purge legacy caches.

    Undo, from the `prereturn` capture (S14): `DB_NAME=moodle` everywhere it changed, the original backup target, revoke the
    grant, then drop `moodle_bailout`.
  - **E6** Decommissioning (Phase 5).
  - **E7** Uninstalling `local_githubsync` from legacy test and prod (G1, V503). **Each runs at the start of its own
    environment's cutover window** (owner, 2026-12-03): test's ran first in test's window on 2026-12-03, and prod's runs
    first in prod's. Between the two windows, test (new stack, no githubsync) and prod (legacy, with it) differ by that one
    plugin. That doesn't affect courses moving test → prod: githubsync has no backup or restore code, so an `.mbz` doesn't
    mention it. Each environment is its own approved change with the `CLAUDE.md`
    prerequisites: a fresh verified backup (S6: our own, by content; V1505), a window, maintenance mode, a go/no-go and the
    rollback below.
    1. Save the plugin's code directory and its tables and `config_plugins` rows to the private folder.
    2. `php admin/cli/uninstall_plugins.php --plugins=local_githubsync --run` in a legacy php pod. Phase 1 confirms the
       exact 4.5 syntax.
    3. Remove `local/githubsync` from the legacy code volume (`moodle-app-data`), so Moodle doesn't offer to reinstall it.
    4. `php admin/cli/upgrade.php --non-interactive`. **Required:** `uninstall_plugin()` blanks `allversionshash`
       (`lib/adminlib.php`), so until this runs Moodle reports an upgrade pending and **`cron.php` refuses to run**. With
       every version unchanged, it only recomputes the two version hashes, bumps the cache revision counters and sets
       `registrationpending`; no schema, version or `upgrade_log` change (proven on the local prod copy, 2026-11-25).
    5. Verify: `admin/cli/upgrade.php --is-pending` reports nothing pending; cron runs; the plugin is gone from the plugin
       list; the site works.

    Rollback: restore the code directory, then run Moodle's install of that one plugin, and reload its saved rows if wanted.
    Once both are done, prod and test run identical plugin sets again (454). After E7, legacy has 710 tables, not 713, so
    every table count recorded later (frozen checksums, dumps) expects 710.

  **Galera is never restarted, scaled or reconfigured before Phase 5.** A full Galera cold start is the failure mode behind
  the May 2026 eight-hour outage.
- **S2. Legacy data is only read,** except through E5. Database dumps use `mariadb-dump --single-transaction`, and moodledata
  is read through a read-only mount.
- **S3. The new stack is additive and identifiable by name.** Everything it creates is named `psa-moodle-*`: the Helm release
  is `psa-moodle`, and Crunchy objects are `psa-moodle-pg-*`. No literal names, and no selector that can match a legacy pod.
- **S4. Real-data copies stay quiet.** Until the commit point (S11), every copy of real data (local, dev, test or prod) runs
  with:
  - the outbound guard on (§8.2): no email, ELM URLs and tokens replaced with a dead local address, web services off;
  - cron off;
  - for local and dev copies that don't need SSO, no route to the internet at all;
  - **no GitHub sync plugin.** It is uninstalled from legacy (E7) and absent from the new image. Until E7 is done in an
    environment, copies of its data delete the plugin's `local_githubsync_config` rows. Its manual sync page and file editor
    send HTTP requests to GitHub even with a blank or expired token, so blanking the token is not enough (DR03, V503).

  The guard is fail-closed: it is on unless `MOODLE_OUTBOUND=on` is set explicitly.
- **S5. One approved change at a time.** Every cluster change is a numbered step with the exact command, expected result,
  verification and undo, approved by the owner individually. Read-only inspection never needs approval.
- **S6. Test and prod need full preparation:** a fresh verified backup (database **and** moodledata), an agreed window,
  maintenance mode, a go/no-go and a written rollback.
  - **"Verified" means our own set, verified by its content (V1505).** Legacy's backup job is never that evidence. It
    checks the gzip stream, not the dump, and on 2026-11-30 its weekend runs were found incomplete. Retargeting it
    changes the database name, not those defects. Its incomplete weekly tier counts as recovery evidence nowhere in this
    runbook.
  - **A database set counts** when all of these hold:
    - the dump ran with `--single-transaction`, and every stage of its pipeline succeeded: dump, compression, transfer;
    - the archive tests whole and the dump's completion footer is present;
    - its table list equals the source's;
    - it loads into a local MariaDB 10.6.20, and the per-table checksums or counts there equal the frozen source's.
  - **Its files** count when every referenced hash is present with the right SHA-1, alongside `secret/` and `lang/`.
  - **The off-site copy** counts when it is checked against checksums read in the source (`offsite-copy.sh` with
    `REQUIRED`).
- **S7. Exact code, both directions.** Each environment's new image runs exactly the Moodle core and plugin code its legacy
  side runs (§8.2). No step upgrades a copy, the pipeline stops on any version mismatch, and nothing runs `upgrade.php`
  automatically (C13). **No Moodle upgrade on either side during a bail-out window**, because the reverse migration needs
  identical code.
  - **H1, recorded hotfixes (owner, 2026-12-14).** A reviewed patch may be applied on top of the tree that
    `build-exact-tree.sh` has just proven to be legacy's. Each one is listed under its environment in `exact-code.json`
    (`hotfixes`), applies exactly to one add-on, and gives a reviewed `hotfix_tree_sha256`, or the build stops. **A patch
    may not touch `version.php` or `db/`**, so every version and the schema stay legacy's. The return path is unaffected:
    the reverse conversion runs the legacy code copied from its pods (§14.2), and `reverse-version-check` compares
    versions only.
    - **H1 itself:** `ops/replatform/hotfix/psaelmsync-h1.patch`, for test and prod, on `local_psaelmsync` at `ce1e3b3`.
      First SSO sign-ins failed with "A user already exists on this site with this username": `auth_oauth2` matches a
      first sign-in to an account by email with an exact comparison, which MariaDB's `utf8mb4_unicode_ci` made
      case-insensitive and Postgres doesn't. The identity provider sends lower case, while the bridge stores ELM's mixed
      case. The patch links each account the bridge creates (and any unlinked account it enrols) to the sign-in service,
      as `auth_oauth2` did after its MariaDB email match. It also carries the 2026-12-10 fixes: case-insensitive email
      lookups, and the dashboard search on integer columns. Tested on a local Postgres 15 install of prod's patched tree
      (21 checks). The 3,029 accounts already unlinked were linked by `ops/replatform/link-oauth2-logins.php` on
      2026-12-14 at 11:01 PT.
    - **Retire H1** once the fix is released in psaelmsync itself (with its own version bump, after the window): pin the
      new commit, record its tree hash and remove the hotfix.
- **S8. Never rely on redeploying legacy, and prove it can restart.** Legacy CI has failed every deploy since May 2026, so
  rollback relies on legacy *staying deployed*. The return (D3) restarts legacy php and cron, so a private **legacy recovery
  package** exists before coexistence. It holds images by digest, the code PVC's contents, the configuration and Secrets,
  and exact manifests. Dev must prove that fresh legacy pods start from it without the old pipeline (RB09).
- **S9. Personal data stays in owner-only storage.** Dumps, file copies, the recovery package and saved Route YAML (which
  holds certificate keys) go on the encrypted laptop disk, in mode-700 folders with mode-600 files. Never put them in git,
  chat or shared drives.
- **S10. The stop rule.** If anything unexpected happens: stop, return to the last known-good state, write down what
  happened, and only then continue.
- **S11. The commit point is the first action that can produce an external effect.** That is whichever comes first:
  - the `helm upgrade` that sets `outbound=on` or `cron=on`, **even if that rollout fails part-way**;
  - taking the new site out of maintenance.

  It is approved as its own step after CP3 (§13.3) and recorded in the window log **before** it runs, together with the ELM
  baseline (RB11). Before any rollback, the new stack's processing is stopped first (S13).
- **S12. No reopening without a usable recovery set.** Before the new site opens, all of these hold:
  - a **named recovery set** exists, described by a manifest (V602, V603):
    - the database recovery target: a pgBackRest backup label (the window's set), or a nightly set's **named restore
      point**, created during the backup pause, with its timeline and base backup (V801, V804);
    - the file set: the content of every hash in that target's reference inventory, **verified present** (C8);
    - the durable dataroot items: `secret/` (Moodle's encryption key) and `lang/` (language customisations);
    - the configuration it depends on: the chart values file and image digest, and the names of the Secrets it needs;
    - checksums of every artifact;

    Caches, temp, locks and `muc/` are deliberately excluded. Sessions are in the database from v1.3, so they are
    inside the pgBackRest backup; every restore clears them before anyone gets in (V1203).
  - the artifacts are verified by reading them, not by a green Job (RB10);
  - the **off-site copy is the owner's copy on the encrypted laptop disk** (owner decision, 2026-11-23), made and checked
    against the checksums inside the window. `netapp-file-backup` holds a second, in-cluster copy; writing there is not
    proof that OCIO has copied that particular set off-site;
  - scheduled database and moodledata backups run with retention and failure alerts;
  - a combined database-and-files restore from such a set has been demonstrated in dev with the same tooling, **onto empty
    storage**, with the recovery target enforced, and its duration recorded (V602, V603).

  **Complete-site recovery point (H1):** if only the database is lost, it is recovered to within minutes (WAL) and used
  with the live files, and `mdl_sessions` is cleared before anyone gets back in (V1203, self-review V1308). If the moodledata volume is lost, the site goes back to the last nightly paired set, losing up to
  24 hours of work. Alternatively, the owner may keep the database current and accept the recent uploads that
  `check-filedir` lists as missing. The owner decides per incident.
- **S13. Fence without the new application.** There are two procedures, both using infrastructure only (DR04):
  - **Writer fence.** It keeps the database up, so a return can still extract from it:
    1. point every Route that reaches the new stack (public, temporary and any restricted review Route) at the fence target
       or at legacy;
    2. `helm upgrade` with the **fenced profile** (`migration.state=fenced`): web, php and cron at 0 replicas, HPAs off,
       application CronJobs suspended, outbound off. The fenced state lives in the rendered release, so a later upgrade
       can't bring writers back. **Every** upgrade while fenced uses this profile (V501).
       - If Helm or the rollout fails, scale and suspend imperatively, then retry the fenced upgrade.
    3. **Verify without SQL** (V502): every application controller desired at 0 with 0 pods; no application Job active;
       every application CronJob suspended; no Route reaches the new application. Repeat after every upgrade.

    Postgres keeps running. A precommit abort needs nothing more, and works with the new database down or unreachable.
  - **Full shutdown**, when database access isn't needed: the writer fence, then `PostgresCluster.spec.shutdown: true`
    (the Crunchy-supported shutdown). It is verified the same way, without SQL.
  - **Database quiescence is a separate check, for returns only:** before extracting data (§14.1), `pg_stat_activity`
    shows only allowlisted management sessions. If the database is unreachable or the check fails, the return stops; the
    abort path above still works.

  NetworkPolicies are additive. A deny-all policy does **not** revoke existing allows (`allow-all-internal`, router ingress,
  the chart's own egress rules), so no step relies on one. `maintenance.php` on the new site is used when it works, but is
  never required (RB03).
- **S14. Restore what was there, by name.** `state-capture.sh` records an environment's state into an immutable, **named**
  capture: maintenance mode, cron replicas, every Route's YAML, the health monitor's state, replica counts, and `DB_NAME` for
  each consumer.
  - `precutover` is taken at the cutover's T0.
  - `prereturn` is taken at the start of a return.

  Every restore step names the capture it uses. Moving legacy from CLI maintenance to web maintenance (as test may need)
  happens **behind a Route fence or restriction**, never through an interval open to everyone (RB06).
- **S15. Before the commit point, only named reviewers reach a copy** (DR08, DR09, V505). Two controls, both in place before
  any real data is exposed:
  - **Network:** every Route that reaches a copy of real data before the commit point carries
    `haproxy.router.openshift.io/ip_whitelist`, set to the named reviewers' addresses. That covers the new stack's temporary
    Route (restricted **from creation**, rendered by the chart, and verified before any data is loaded), the public Routes
    at CP3, and the public Routes while legacy is validated during a return.
  - **Identity** (G2): in the pre-commit profile, `config.php` forces `$CFG->siteadmins` to the named reviewers' accounts.
    Web maintenance therefore admits nobody else, even from an allowed address. The reviewers are named before each window;
    by default it is the owner alone.
  - Checks that need SSO use the **public hostnames**, so the registered callbacks work.
  - Rehearsal proves that a non-reviewer admin, from an allowed address, is refused.
  - Acceptance uses synthetic records only. Before the commit point, a log check shows no writes by anyone outside the
    reviewer list.
  - The restriction is lifted only as part of the commit point (§13.3) or legacy's reopening (§14.8).
  - Dev Pass B proves that the router honours the annotation. *(Proved 2026-11-26: an allowed address got the page, a
    phone on cellular was refused, §9 Pass B.)*
- **S16. A copy of real data is no wider than its source, and is deleted when its pass ends** (owner decision,
  2026-11-26). The data is not anonymized: Pass C exists to prove the real records, files and encryption survive
  conversion and recovery. The privacy question is who can reach a copy and how it is stored and removed. **The owner's
  director cleared the existing protections as low risk on 2026-11-26** (per the owner); the technical reviews of this
  runbook are not that approval. Before a pass loads test or prod data into dev:
  - **Access:** `ops/replatform/access-diff.sh <source> 950003-dev` reports nobody with access to dev who lacks access
    to the source. Each person or group it names is confirmed by the owner, or their dev access is paused for the pass.
    The script prints names to the operator's terminal only; the window log records the counts and the decision.
  - **Approval:** in place (the director's low-risk clearance, above). A material change to how copies are handled goes
    back to the owner.
  - **Deletion, verified and dated,** when the pass ends (Pass C's last step, §9): the new stack's release uninstalled
    and **all** its PVCs deleted (the backup PVC included); a restore drill's objects deleted; the fixture's database
    dropped on legacy dev's Galera and its moodledata PVC deleted. The result goes in the window log with the date, and
    storage returns to its pre-pass figure. Legacy dev's nightly dump covers only its own `moodle` database
    (`backup.conf`, read 2026-11-26), so a fixture database never enters its backup volumes.
  - **Known residues, accepted under the clearance** (self-review V1307), each inside the same platform and access:
    `netapp-file-backup` volumes (the pgBackRest repository, the moodledata backup) are also backed up daily by OCIO and
    kept for 90 days; Galera's binary logs (`log_bin`, `expire_logs_days=1`) on its 5 nodes keep the loaded rows until
    they rotate out, and its write-set cache until newer writes overwrite it; the platform's logs keep request logs for
    their own retention.

## 4. Can we always get back to moodle-nginx?

| Stage | What users reach | Roll back by | Data lost | Rehearsed in |
|---|---|---|---|---|
| Phase 0–1 (local only) | Legacy | Nothing to undo | None | n/a |
| Legacy automation paused (E4) | Legacy | Re-enable the workflow; scale the monitor to 1 | None | Dev 2.0 |
| New stack installed beside legacy | Legacy | `helm uninstall psa-moodle`, then delete its listed PVCs and kept Secrets | None | Dev Pass A |
| Legacy frozen (CP1) | Legacy, in CLI maintenance | §13.4, ending in the recorded state (S14) | None | Dev Pass B |
| New site checked on temporary host (CP2) | Legacy, in CLI maintenance | Writer fence or full shutdown of the new stack (S13); then as CP1 | None | Dev Pass B, including new PHP down and Postgres down |
| Routes switched, new site in maintenance (CP3) | New, admins only | Routes back with saved patches; then as CP2 | None | Dev Pass B |
| **Commit point**: new site open (bail-out window) | New | **Second migration** (§14): its own window, checks and commit point | Normally none, but **not guaranteed**: unique-key conflicts (RB08) and ELM deliveries need reconciliation | Dev Pass B, including a failed import, out-of-scope SQL, a failed validation and an abandoned return |
| Return abandoned before legacy reopens | New, resumed | §14 "Abandon and resume": an infrastructure-only legacy fence, then resume; legacy cleanup may stay pending (H3) | None; ELM reconciled for the fence interval (V605) | Dev Pass B, with legacy PHP down and with Galera unreachable throughout |
| Last resort | Legacy, on the frozen database | Point legacy at the frozen `moodle`, only after any pending cleanup and the frozen checksums pass (H3) | Everything since reopening; ELM reconciled | Dev Pass B |
| After decommission | New | Restore from backups only | n/a | n/a |

During a bail-out window, legacy stays frozen and **running**. Galera is untouched. Redis, Sentinel, redis-proxy, php and web
run (D1). Legacy cron is at 0, and the site is in CLI maintenance.

## 5. Known facts (re-verify the live ones at the start of each phase)

### 5.1 Versions and plugins (live, 2026-11-17 and 2026-11-18)
- **Prod** is Moodle `4.5.11+ (Build: 20260525)`, version `2024100711.04`. **Test** is Build 20260519, version `2024100711.03`.
  Both have `backup_version` `2024100700`. Both run MariaDB 10.6.20.
- All 455 plugin versions are identical in prod and test.
- **Exact code, copied 2026-11-25** (read-only, checksums matched against the pods) to the private folder
  `legacy-code-20261125/`. Prod's core is `MOODLE_405_STABLE` at `32d78752`, test's at `d94b3c54`; dev (4.5.15) has no
  `.git`. **In code, prod and test differ in three core files** (`version.php` and two installer language strings, from
  their two core commits); every add-on is at the same commit in both. Their other differences are git metadata and
  legacy build files (Composer, `vendor/`, `openshift/`, `config/`). All three environments run the same php image; the
  code lives on each `moodle-app-data` volume.
- **The exact code is reproducible from public commits (checked 2026-11-25).** Core at the commit above plus each add-on
  at its recorded commit (`course_search` `bdda41e6`, `bcgovpsa` `62721920`, `psaelmsync` `ce1e3b32`, `allbackups`
  `a816aa7b`, `hvp` `a36099fe` with its submodules, `pathcurator` `537c9522`; `githubsync` `f80e7768`, excluded) gives
  29,628 of prod's 29,632 files byte for byte (test: 29,631 of 29,635), after the agreed exclusions. The only
  differences are four small legacy files: its own `composer.json` and `composer.lock` (one added package, the excluded
  `vendor/`), `favicon.ico` and `.github/security-tools.json`.
- The psa-moodle image is built from the **head** of `MOODLE_405_STABLE` and of each plugin's branch
  (`Containerfile.php`, `git clone --depth=1 --branch`), so its exact code is not pinned. It **lacks `report_allbackups`**
  (6 add-ons against prod's 7).
- Prod's PHP and cron were hand-patched on 2026-10-21 with `*-security-patch` images. The psa-moodle images use PHP **8.3.37** (security release; updated 2026-11-25).
- psa-moodle's web image uses nginx **1.30.8** (`docker.io/nginx/nginx-unprivileged`, pinned by digest, 2026-11-25). The
  November 2026 nginx advisories are fixed in it, including CVE-2026-132779 (1.30.8). Legacy dev, test and prod were
  patched by hand separately (owner, 2026-11-25).

### 5.2 Database (live, 2026-11-17 and 2026-11-18)
- **Prod:** 719 tables (all InnoDB) and 5,250,571 rows. The dump is about 96–100 MB gzipped (710 MB of SQL). On disk: 486 MiB
  data, 488 MiB index, 189 MiB free.
- **Test:** 713 tables and 316,427 rows; the dump is 10.1 MB gzipped. On disk: 55 MiB data, 50 MiB index.
- **Table prefix:** legacy uses `$CFG->prefix = ''`. psa-moodle's `config/moodle/config.openshift.php` uses `'mdl_'`.
- **Tables that are not in Moodle's schema** make `tool_dbtransfer` abort. Its `migrate.php` calls
  `database_mover(..., check_schema=true)`, which rejects extra tables.
  - Both environments: **195 `bht_*` Behat tables.**
  - Prod only: `course_completion_criteria_log` and six `local_psaelmsync_logs_*` copies:
    `_backup`, `_backup_20240522`, `_backup2`, `_bad_restore`, `_copy2` and `_muckedup`.
  - Test only: `local_psaelmsync_enrol`.
- **One custom trigger, prod only:** `trg_log_completion_criteria_delete` (`BEFORE DELETE` on `course_completion_criteria`,
  inserting into `course_completion_criteria_log`). It was created on 2026-05-15, during the split-brain recovery. There are
  no views, routines or events. Two consequences:
  - MariaDB cannot move a table that has a trigger to another database (error 1435), which is why the swap is gone (RB01).
  - **The new stack drops it (O4):** `tool_dbtransfer` builds the target from XMLDB, and the trigger is not recreated.
- `tool_dbtransfer` rebuilds `log_display` in the target, so that table is an expected difference (§8.3).
- **Binary-typed columns (prod, found 2026-11-18).** 26 columns are `longblob` or `varbinary` where Moodle's XMLDB defines
  text or char, most likely left over from the 2025 encoding conversion:
  - content: `page.content`, `book_chapters.content`, `forum_posts.message`, `event.description`,
    `hvp_xapi_results.description`, `question_attempts.questionsummary`, `.responsesummary`, `.rightanswer`;
  - short fields: `course.format`, `qtype_multichoice_options.answernumbering`, `quiz_attempts.state`, `user.auth`,
    `user.calendartype`, `user.lang`, `user.timezone`, `wiki.defaultformat`, `wiki.firstpagetitle`, `wiki.name`,
    `wiki.wikimode`;
  - `sha256hash` in `local_psaelmsync_logs` and its six ad-hoc copies.

  Consequences:
  - `check_database_schema.php` reports them.
  - They compare byte-wise and case-sensitively in MariaDB.
  - Any census or content comparison must include binary types; the 2026-11-17 census did not, and missed 76,644 mojibake
    values.
  - `tool_dbtransfer` does not reject them: its exporter sets `changedcolumns => false`.
  - After the 2026-11-18 fix every value in them is valid UTF-8.
  - **Test does not have this drift:** its only binary-typed columns are ASCII `sha256hash` fields.
  - Converting them back to text in legacy is **not** part of this plan.
- **Three more leftover tables, all empty in prod** (found 2026-11-25): `name`, `tool_lockstats_history` and
  `tool_lockstats_locks`. `tool_dbtransfer` skips them (they aren't in XMLDB), so they're expected differences.
- **First local forward conversions (2026-11-25, laptop, `ops/replatform/local-pipeline.sh`):**

  | | Load | Forward (to Postgres) | Reverse (to `moodle_bailout`) | Tables | Rows | `compare-content`, both directions |
  |---|---:|---:|---:|---:|---:|---|
  | Prod (post-fix dump, 18 Nov) | 92 s | **607 s** | **425 s** | 511 | 5,146,273 | every value identical except `log_display` (rebuilt) |
  | Test (17 Nov dump) | 10 s | 59 s | 76 s | 511 | 310,029 | the same |

  So the full round trip, MariaDB to Postgres and back, changes no data. Both have the same three empty leftover tables,
  which are not converted. Test needed no NULL filling. Still to come in §8.4: new writes before the reverse (accent-
  distinct tags, RB08), booting each stack against the result, and the timings on the cluster.
- **Nullable drift (found 2026-11-25 on a local copy of the post-fix prod dump).** `check_database_schema.php` also
  reports **72 columns that Moodle's XMLDB defines as NOT NULL but are nullable in prod** (29 tables, including `user`,
  `course`, `question` and `forum_posts`), and four default or length differences in `local_psaelmsync_logs`. No row
  holds a NULL in any of the 72. **The binary-typed columns hide the same drift** (the check reports only their type):
  `user.timezone` has **4,036 NULLs** and `course.format` **1** (course 231), and the first conversion attempt stopped on
  it. The pipeline therefore fills such NULLs with Moodle's own XMLDB default, in the local copy only, and lists each
  change as an expected difference: `user.timezone` → `99` (use the site timezone, which Moodle already does for an empty
  value) and `course.format` → `topics` (the site default format, which Moodle already falls back to). A NOT NULL column
  with NULLs and no default stops the pipeline for a decision. The target is built from XMLDB, so Postgres enforces NOT
  NULL again, and a return restores the constraint in `moodle_bailout` too.
- **Collation differs** (RB08). Legacy uses `utf8mb4_unicode_ci`, where `cafe` equals `café`. The PoC's Postgres 15
  (`en_US.utf-8`, deterministic) treats them as different. Prod's `tag` table has a unique index on `(tagcollid, name)`. So
  accent-distinct values accepted by the new site can collide in a reverse conversion. The 950003 Postgres collation is
  checked at Pass A.
- **Verified backups** are in `~/Moodle/private-backups/`: prod's final post-fix baseline (2026-11-18T23:36Z) and test's
  (2026-11-17T23:10Z).

### 5.3 moodledata (live, 2026-11-18)
| | Prod | Test |
|---|---|---|
| PVC | `moodle-data`, 12 GiB RWX, `netapp-file-standard` | same |
| Used / free | 8.4 GiB / **3.68 GiB** | 3.4 GiB / 8.7 GiB |
| `filedir` on disk | 9,326 files, 8.4 GiB | 7,342 files, 3.4 GiB |
| Referenced by `files` | 8,772 hashes, **2.93 GiB** | 7,241 hashes, **1.67 GiB** |
| On disk but unreferenced | 557 files, 5.25 GiB | 110 files, 1.56 GiB |
| Referenced but missing | 3 (one badge's images, 2021) | 9 (2021 user icons and backups; 2 H5P files, 2026-01) |

- **O1: only referenced files are copied** to the new stack. Legacy keeps every file until decommission.
- The unreferenced prod files are mostly 10–100 MiB. Their modification dates cluster in 2025-06 and 2026-05 (the two
  database events), but file dates reflect copies and restores, so their origin can't be told from metadata.
- **Durable dataroot items besides `filedir`** (RB07):
  - `lang/` (language customisations);
  - `secret/` (Moodle's encryption key lives in `secret/key` unless configured elsewhere). On the 18 November prod copy,
    no configuration value is encrypted with it, and the MFA secrets and OAuth 2 system-account tables are empty, so
    today little depends on the key; it is still carried over, and the canary (§8.3) proves it works;
  - `antivirus_quarantine/` and `.quarantine-20260826T190745Z/`;
  - `muc/config.php`, Moodle's cache-store configuration. It points at the **legacy Redis** and is never copied.

  §8.3 says how each item is handled.
- In legacy, `cachedir` and `tempdir` live under `/var/shared`, and `filecache` and `localrequestdir` on a RAM disk.
- `filedir` is content-addressed: each file's name is the SHA-1 of its content. It is append-only in normal operation.
- **Deleted content** (Moodle 4.5, `lib/filestorage/file_system_filedir.php` and `file_storage.php`):
  - when no `files` row references a hash any more, `remove_file()` moves it to `trashdir`, at the same `ab/cd/<hash>`
    path it had under `filedir`;
  - `recover_file()` moves it back automatically if a record that references it is read;
  - adding content from a file or a string checks **only** `filedir`: if the hash isn't there, Moodle writes a fresh copy
    (through a `.tmp` file), and never takes it from `trashdir`. Content is written before its `files` row is inserted;
  - **copying a file record writes no content** (V802): `create_file_from_storedfile()` (`file_storage.php`, line 1095)
    inserts a new `files` row for an existing hash. A request that read the source row before another request deleted the
    last reference therefore re-references a hash that is already in `trashdir`, or already purged;
  - `\core\task\file_trash_cleanup_task` runs every 6 hours. Once `$CFG->fileslastcleanup` is more than a day old, it
    removes files of deleted contexts and then **empties the whole trash, whatever the age of each file** (V701). Setting
    `$CFG->fileslastcleanup = time();` in `config.php` turns that block off. The new stack keeps the stock behaviour (J2).

  So no copy of the live directories can be proven to match a database target. C8 captures while writers are drained
  instead (J1).
- Legacy cron also writes a daily `moodledata` `.tar.gz` to `/tmp/file-backups/moodledata` and **keeps only the newest**. It
  is not a retained pre-cutover copy (RB09).

### 5.4 Quota and capacity (live, 2026-11-18)
Figures are **requests against quota**, not utilization. Long-running compute:

| Namespace | CPU free | Memory free | Storage free (aggregate) |
|---|---|---|---|
| Dev | 2.570 of 4 (2026-11-25) | 28.40 of 32 GiB | **28.66** of 96 GiB |
| Test | 2.625 of 4 | 26.53 of 32 GiB | **18.90** of 96 GiB |
| Prod | **1.025** of 4 | 26.53 of 32 GiB | **2.90** of 96 GiB |
| Tools | 2.000 of 2 | 8.00 of 8 GiB | 18.00 of 64 GiB |

- **The binding storage limit is the aggregate `storage-quota`.** Each storage class also has its own quota (for example
  96 GiB of `netapp-block-standard`, unused), but the aggregate caps them all. Legacy uses only `netapp-file-standard` and
  `netapp-file-backup`.
- **Time-bound quota** (`compute-time-bound-quota`, 4 CPU / 32 GiB per namespace, unused) applies only to pods with a
  **pod-level** `activeDeadlineSeconds`. The PoC's pgBackRest backup CronJobs set none, and nor do the chart's integrity and
  restore-rehearsal templates. Their pods therefore count against **long-running** quota (DR07), and are budgeted there
  unless the admitted pods actually qualify. The moodledata backup Job (C8) does set one, so it is time-bound; the prod
  quota draft still counts it as long-running, to be safe.
- Of prod's 2.975 CPU used, Redis, Sentinel and the proxy request 1.75. With D1 they keep running, so the new stack needs
  temporary CPU on top.
- **Admitted resources are more than the chart's containers.** The a58ce1 PoC admits **0.900 CPU / 2.69 GiB** at single
  replicas:

  | Pod | CPU | Memory | Containers |
  |---|---|---|---|
  | Postgres instance | 0.400 | 1.25 GiB | 4 |
  | pgBackRest repo host | 0.100 | 512 MiB | 2 |
  | php | 0.200 | 512 MiB | 1 |
  | cron | 0.100 | 256 MiB | 1 |
  | valkey | 0.050 | 128 MiB | 1 |
  | web | 0.050 | 64 MiB | 1 |

  Rollout surge also counts. Sizing uses admitted requests from dev Pass A, not template sums.
- **D1 request,** drafted in [quota-request-950003-prod-temporary.md](quota-request-950003-prod-temporary.md): prod
  **4 → 7 cores and 96 → 144 GiB**, from the start of prod coexistence until decommission.
  - CPU covers the new stack's peak, about 2.8 cores: three Postgres instances, rollout surge, backup Jobs counted as
    long-running, and the return's configuration probe (V506). With legacy's 2.975 that is about 5.8 of 7.
  - Storage covers 40 GiB of new PVCs: moodledata 6, Postgres 3 × 5, the pgBackRest repository 8, the moodledata
    snapshot destination 10 (G4) and Valkey 1. With legacy's 93.1 GiB that is **133.1 of 144 GiB**.
  - **No restore drill runs in prod during the parallel run** (G3, C7); combined restores are proven in dev (S12).
  - Replace these planning numbers with Pass A's admitted requests if they exist when it is submitted.

  **Test needs no request** if it runs **two** Postgres instances during the parallel run (three would need about 2.8 CPU
  against test's 2.6 free). The test profile is about 2.15 CPU, and **16 GiB** of PVCs: moodledata 3, Postgres 2 × 2,
  repository 3, snapshot destination **5** (H2, V604) and Valkey 1, against 18.9 GiB free. That is about **93.1 of 96 GiB**
  (re-checked on 2026-11-24: 78,948 MiB allocated), leaving 2.9 GiB. Nothing in a test return creates a PVC. It has no
  restore drill. Test moves to three instances after legacy test is decommissioned. Pass A confirms these numbers.
- **Legacy Galera PVCs:** prod 5 × 10 GiB with about 7.0 GiB free each; test 5 × 7 GiB with 5.1 GiB free each. Both are
  more than twice the database size, which a return needs (§14.0).

### 5.5 Legacy machinery that can interfere
- **`build.yml` is the only legacy workflow that deploys.** Its triggers are pushes and pull requests to `950003-dev`,
  `950003-test` or `950003-prod` (including dependabot PRs to `950003-dev`), and manual dispatch. **It has no schedule.** The
  weekly run came from `scheduled-rebuild.yml`, which dispatches `build.yml` on `950003-dev`. **`scheduled-rebuild.yml` was
  disabled on 2026-11-18** (undo `gh workflow enable`). E4 disables `build.yml`.
- **Cleanup deletes by fixed name.** `cleanup.yml` deletes the Service, Deployment, ConfigMap, PVC, Route and Secret by
  name. A new object whose name matches a legacy name could be deleted.
- **Legacy maintenance scripts patch every Route in the namespace** (`openshift/scripts/utils/maintenance-mode.sh` lines
  98–100, `remove-maintenance-message.sh`). They are never used during the migration.
- **The pod-health-monitor.** In all three namespaces: `GALERA_AUTO_HEAL_ENABLE_FAILSAFE=true`, `FAILSAFE_SCALE_REPLICAS=0`,
  and automatic Moodle and OpenShift maintenance. `MANUAL_MODE=true` in all three namespaces; test was switched on 2026-11-23 (Q18).
  **Its only alert channel is `ROCKET_CHAT_WEBHOOK`. Rocket.Chat is discontinued, so nobody receives its alerts.**
- **Prod cache topology** (RB04):

  | Controller | Replicas | Notes |
  |---|---|---|
  | `statefulset/redis-node` | 5 | Each pod has `redis` and `sentinel` containers; data and Sentinel state on `emptyDir`; no readiness or liveness probes |
  | `deployment/redis-proxy` | 5 | Readiness checks the master `ROLE` |
  | `deployment/php` | 3 | No probes |
  | `deployment/web` | 3 | No probes |
  | `deployment/cron` | 1 | Also runs the daily moodledata archive loop |

  **There are no HPAs** in any legacy namespace. With D1 none of these is stopped during the migration.
- **Legacy images (2026-11-23):** php, cron and, in test and prod, web run `*-security-patch` images by digest.
  - Web was rebuilt for the November 2026 nginx advisories in the moodle-nginx work. On 2026-11-18 it was still a mutable
    `nginxinc/nginx-unprivileged:1-alpine-slim` tag.
  - redis-proxy comes from Artifactory, by digest.
- **How legacy finds its database (DR01, DR02, DR05):**
  - php mounts ConfigMap `moodle-config`, and cron mounts `cron-config`, each as `/var/www/html/config.php` via `subPath`.
  - Both set `$CFG->dbname = $_SERVER['DB_NAME'];`, so each Deployment's `DB_NAME` environment variable chooses the database.
  - The application account `moodle@%` has privileges on `moodle.*` only.
  - Legacy's database backup (`moodle-db-backup-storage-config`) targets `mariadb-galera:3306/moodle`.
  - Cron's CLI-maintenance gate is the shared `climaintenance.html` (`lib/classes/cron.php` checks `CLI_MAINTENANCE`).
    Removing that file reopens cron, whichever database cron points at.

  The code is on the `moodle-app-data` PVC, mounted at `/var/www/html`. An environment-variable change restarts the pod,
  and a `subPath` ConfigMap change needs a restart, which is why S8 matters.
- **Legacy dev is not yet a proven rehearsal source.** Galera was at 4 of 5 nodes on 2026-11-18. On 2026-11-25 the reviewer
  read all three environments' Galera StatefulSets at 5 of 5 ready, with node 0 reporting cluster size 5, Primary and
  Synced; that is not a full consistency or failover test. Both of dev's Routes still point at `maintenance-message`.
  Legacy dev runs **4.5.15** (`2024100715`), newer than test and prod (J3). Pass B needs a healthy legacy dev (Q17).
- **Static fence page (reviewer, 2026-11-25).** Dev's `maintenance-message` workload is running; test has none; prod's is at
  0 replicas. Each environment's fence target is provisioned and verified before its window (§10, §11).
- **Course flow automation.** `migrate-courses-between-namespaces.sh` moves courses between namespaces by running `oc exec`
  in the legacy pods. It breaks after the replatform (Q5).

### 5.6 Chart, image and pipeline changes required before deploying into 950003
| # | Finding | Why it matters |
|---|---|---|
| C1 | `templates/php-service.yaml` creates a Service with the literal name **`php`**. **The only collision found by Phase 0**, in dev, test and prod. | Collides with legacy `service/php` |
| C2 | `templates/job-install.yaml` runs `install_database.php` on every `helm install` | A migrated site needs an empty database for `tool_dbtransfer` |
| C3 | `templates/cron-deployment.yaml` always runs one replica | S4 and S11 need cron off until the commit point |
| C4 | `psa-moodle-allow-monitoring` uses `podSelector: {}` (confirmed in Phase 0) | It opens ports 9187 and 9253 on **legacy** pods |
| C5 | No outbound guard | S4 needs the fail-closed guard in §8.2 |
| C6 | Values, images and hostnames point at a58ce1 | a58ce1 is being retired |
| C7 | `backup.restoreRehearsal` creates a temporary Postgres cluster. `scripts/ops/restore-rehearsal.sh` (lines 63–67) names a source cluster and repository but **no recovery target** | Needs storage headroom; a restore without a target isn't paired with any file set (V603) |
| C8 | The pgBackRest repository is on `netapp-block-standard`; retention is a count of full backups (`repo1-retention-full: 7`, `count`); there is no moodledata backup suitable for file storage | S12 needs an off-site copy, verifiable file backups and WAL covering every retained file snapshot; `netapp-file-standard` does not support snapshots |
| C9 | The SMTP egress policy selects only the backup components | Moodle's own email would be blocked after reopening |
| C10 | Moodle core and plugins are cloned from branch heads | S7 needs exact, per-environment code |
| C11 | Only the chart's own Route has the 900 s timeout | The public Routes keep 180 s or the 30 s default unless the cutover sets it |
| C12 | Nothing identifies which stack served a response | CP2 and CP3 checks must prove the new stack answered |
| C13 | `deploy.yml` runs `upgrade.php --non-interactive` after every deploy (line 154); the namespace comes from secrets | It could upgrade a copy or replace a pinned image (S7, RB12) |
| C14 | `Containerfile.php` has `pgsql`/`pdo_pgsql` but no `mysqli` | The conversion runtime needs both drivers, in both directions |
| C15 | The chart's external-HTTPS egress rule also carries ops jobs' Kubernetes API access | `externalEgress=off` would break backup checks (RB14) |
| C16 | `scripts/ops/moodledata-snapshot.sh` exits 0 when no snapshot class exists, and doesn't wait for readiness | A failing backup looks green (RB10) |

**psa-moodle CI today:** `build.yml` only verifies builds, because `ARTIFACTORY_PASSWORD` is unset. `deploy.yml` always skips,
because the `OPENSHIFT_*` secrets are unset. The image home is `artifacts.developer.gov.bc.ca/m950-learning` (Q13). Setting up
those secrets is a Phase 1 task, and only after C13 is in place.

### 5.7 Routes and hostnames (live, 2026-11-18)
| Namespace | Route | Host | To | TLS | Certificate | Timeout |
|---|---|---|---|---|---|---|
| prod | `moodle-custom` | `learning.gww.gov.bc.ca` | `web` | edge, HTTP→HTTPS redirect | **custom** | default (30 s) |
| prod | `moodle-web` | `moodle-950003-prod.apps.silver.devops.gov.bc.ca` | `web` | edge | router | 180 s |
| test | `moodle-web` | `moodle-950003-test.apps.silver.devops.gov.bc.ca` | `web` | edge | router | 180 s |
| dev | `moodle-web` | `moodle-950003-dev.apps.silver.devops.gov.bc.ca` | `maintenance-message` | edge | router | 180 s |
| dev | `redis-insight` | `redis-insight-950003-dev.apps.silver.devops.gov.bc.ca` | `maintenance-message` | none | n/a | default |

All legacy Routes use `targetPort: 8080`. The new chart's Service port is named `http`; its Route uses `targetPort: http` and
`timeout: 900s`. Full Route YAML is saved privately (S9).

### 5.8 NetworkPolicies (live, 2026-11-18)
- The platform applies a default deny in every namespace; allow policies are **additive**.
- `allow-all-internal` selects all pods and admits the same namespace and tools; **test's also admits 950003-dev**. Router
  ingress and console policies select all pods.
- Legacy's database and cache policies admit broad sources. The details are in the owner's private Phase 0 notes. Copy Jobs
  can reach Galera without new policies.
- No legacy policy restricts egress for Moodle pods.
- So the new stack's pods are reachable from those namespaces whatever the chart's own policies say. The plan does not
  claim per-component isolation; database and Valkey rely on their authentication. Phase 5 reviews the broad policies.

### 5.9 Integrations and outbound traffic
- **ELM completions (writes to ELM).** `local_psaelmsync`'s observer for `\core\event\course_completed` POSTs straight to
  `completion_apiurl` with `completion_apitoken`, using `curl_init`. Its "completion" scheduled task has an empty `execute()`
  and **no replay**. So any completion on a copy would report to the real ELM, and a blocked POST is never re-sent (R2, RB11).
  The POST (`curl_exec`, line 152) happens **before** the log insert (line 201). A process stopped between the two leaves a
  delivery with no local log entry, so the log alone is not a complete record of deliveries (DR06).
- **`local_psaelmsync` settings** (the guard's override list): `apiurl`, `completion_apiurl` (prod
  `analytics-api.psa.gov.bc.ca`, test `analytics-testapi.psa.gov.bc.ca`), `apitoken`, `completion_apitoken`, `enabled`,
  `notificationemails`, `notificationhours`, `datefilterminutes`, `ignorecourseids`, `last_record_enrol_id` and `version`.
  Test also has `dashboardlink`.
- **`local_githubsync` is unused** (owner), but:
  - its `sync_courses` task is enabled and runs nightly in prod and test;
  - each environment has one `local_githubsync_config` row (`auto_sync = 0`) holding a stored GitHub credential;
  - its manual sync page (`sync.php`) and its AJAX file editor call `https://api.github.com` directly with that credential,
    bypassing plugin settings and the web-services switch (DR03).

  The credential had long since expired (owner, 2026-11-23), but a blank or expired token **still sends the request**: a GET
  from manual sync, and a PUT carrying the edited content from the file editor (V503). **G1:** the plugin is uninstalled from
  legacy test and prod (E7) and left out of the new image. Until then, copies delete its configuration rows. This supersedes
  O2.
- **SMTP:** `smtphosts = apps.smtp.gov.bc.ca`; `allowedemaildomains = *.gov.bc.ca`.
- **SSO:** core `oauth2` only. "BC Government Login" is enabled (prod `loginproxy.gov.bc.ca`, test
  `test.loginproxy.gov.bc.ca`). Prod also has a disabled "Azure AD Login" issuer.
- **Web services:** enabled (`rest`). **All 25 prod tokens belong to the Moodle mobile app** (last used 2026-11-04, 23
  expired); test has 5, last used in 2024. There are no other database accounts. Q6 is answered: nothing else integrates.
- **Custom webroot files** (`cdata-proxy.php`, `list_courses.php`, the tag scripts, `migrate-courses`, `fix-mojibake*`,
  `moodle_index_during_maintenance.php`, `redis-stats.php`): **no requests in two weeks of prod logs** (Q8). They are not
  carried over.

### 5.10 Maintenance modes (deployed `admin/cli/maintenance.php`, verified 2026-11-18)
| Command | Mode | Who gets in | Cron |
|---|---|---|---|
| `php admin/cli/maintenance.php --enable` | **CLI maintenance.** Writes `climaintenance.html` and sets `maintenance_enabled = 'cli mode'` | Nobody over the web | Suspended |
| `php admin/cli/maintenance.php --enableold` | **Web maintenance** (`maintenance_enabled = 1`); leaves any `climaintenance.html` in place | Admins (19 in prod, 14 in test), and web-service callers with maintenance access | **Not** suspended |
| `php admin/cli/maintenance.php --disable` | Off (`maintenance_enabled = 0`, file removed) | Everyone | Normal |

- **Use:** CLI maintenance to freeze a source (legacy at cutover, the new stack at a return). Web maintenance on the new site
  between CP1 and reopening, with cron off and the outbound guard on, so admins can check it.
- Going from CLI to web maintenance: **`--enableold` first, then remove `climaintenance.html`**, so some maintenance is on
  throughout (V1005; `state-restore.sh` does exactly this). Then confirm `cfg.php --name=maintenance_enabled` prints `1`
  and the login page says "In maintenance mode". **S14:** fence the Routes first anyway.
- **Never `--enable` to "re-enter" maintenance.** It does nothing when `climaintenance.html` already exists ("already
  enabled", exit 0), so it doesn't write `'cli mode'` either. Removing the file afterwards then opens the site. Seen on
  2026-12-07 in prod's Pass C return (§0.14): the returned data said `0` (the new stack had left maintenance) and the
  fixture's file was still there from E1. Test's return had only worked because its data happened to say `'cli mode'`.
  A real return hits this case: after go-live the new stack's database says `0`, and legacy keeps E1's file.
- The legacy wrapper `config/moodle/enable-maintenance-mode.sh` passes an invalid `--wait`. It is never used.
- A copy taken during CLI maintenance carries `maintenance_enabled = 'cli mode'`, so it should start in web maintenance even
  without `climaintenance.html`. Rehearsal confirms this.
- **Observed in prod on 2026-11-18:**
  - `--enable` returned 503 on both hostnames at once.
  - A cron keep-alive loop already running finished about a minute later; then cron logged "CLI maintenance mode active, cron
    execution suspended", and `wsrep_last_committed` stayed constant.
  - The CLI page shows `$CFG->maintenance_message`, which now reads "We're running some upgrades, back soon!".
  - CLI scripts other than cron run normally.
- **Test has been in web maintenance since 2026-11-17,** and the owner is content for it to stay there with no deadline. Its
  window records whatever state it is in at T0, in the `precutover` capture (S14).

### 5.11 Legacy `config.php` and environment settings that psa-moodle does not set
- `disablelogintoken = true`
- `xsendfile = 'X-Accel-Redirect'`, with aliases
- `debugsessionlock = 10`
- `langstringcache`, `cachejs` and `enablecssoptimiser`
- `session_redis_serializer_use_igbinary = true`
- `wwwroot` derived from the request's `HTTP_HOST`
- **`pathtounoconv = /usr/bin/unoconv`** and **`pathtogs = /usr/bin/gs`**: the new image must include both, or document
  conversion and PDF annotation break.

Each one needs a decision, recorded in §16.

### 5.12 Data quality
- **Prod mojibake: fixed on 2026-11-18.** 80,726 values were repaired (4,082 in text columns and 76,644 in binary-typed
  columns), and the search index was rebuilt.
  - Acceptance (text and binary columns, plus a stray-character check): zero mojibake outside the excluded tables, except
    three explained values: `hvp_libraries_languages` id 863 "Âm" (Vietnamese); `book_chapters` id 961 and its search
    document (one invisible U+009D); and 8 orphaned search documents that Moodle deletes when a search touches them.
  - **Phase 1 uses the final post-fix baseline** `950003-prod-moodle-postfix2-20261118T233645Z.sql.gz`, or a newer frozen
    dump at cutover.
- **Test mojibake:** 51 known values plus one U+FFFD, all in courses that will not be used. The owner decided **not to fix**
  them. Re-checked over all column types: unchanged. Test's copy of the Vietnamese "Âm" is id 2289.
- **Test's automated course backups have failed since 2026-05-20 (O3).**
  - Each run logs "Specified backup directory is not writable – /tmp/file-backups/courses" (784 errors since 2026-11-01).
  - The configured directory doesn't exist on the `file-backup-data` volume, and the last automated backup file is from
    2026-05-20.
  - `backup_courses.laststatus` shows "OK" for most courses, so the log, not the status, is the reliable signal.
  - Course developers' work is covered by the nightly database backup and the daily moodledata archive (newest only).
  - The replatform's backups replace this; see Q21.

### 5.13 Traffic by hour (owner's query, read-only, 2026-11-25)
Moodle's event log (`logstore_standard_log`, web and web-service events by real users), hourly, Pacific time:
- **Prod, 1 October to 24 November 2026 (39 weekdays, 16 weekend days):** 92.2% of weekday events fall between 07:00
  and 16:00, and 5.9% between 16:00 and 17:00. After 17:00 there is **1.5%**, and **no weekday hour after 17:00 had more
  than 4 distinct users**; from 18:00 it was at most 2. Weekends total 1.7% of events, at most 2 users in any hour. The
  busiest hour (10:00) reached 227 distinct users.
- **Test, the 8 weeks before its maintenance began on 18 November:** 251 events in total, at most 2 users in any hour,
  and one person, once (two events), after 17:00.
- The prod web pods' access logs for 23–25 November agree.

This is the basis for K2: windows start at 17:00, and a maintenance page outside business hours goes essentially unseen.

## 6. Open questions for the owner

| ID | Question | Why it matters | Default if unanswered |
|---|---|---|---|
| Q1 | Who owns `learning.gww.gov.bc.ca` (DNS and certificate renewal)? *Test's only hostname is `moodle-950003-test.apps.silver.devops.gov.bc.ca` (Phase 0).* | Certificates must survive the Route switch | Patch the existing Route objects in place; never delete or recreate them |
| Q2 | Who can change the "BC Government Login" redirect URIs? Does anything need `disablelogintoken`? | Login must work the minute the Routes move | Keep the same hostnames; keep `disablelogintoken` until we know |
| Q3 | Is the ELM endpoint IP-allowlisted? Can ELM tell us about duplicates or test traffic? | Outbound safety, and the first post-reopening check | Treat any POST from a copy as an incident |
| Q4 | *Answered: GitHub sync is unused. G1: it is uninstalled from legacy test and prod (E7) and is not in the new image* | | |
| Q5 | Do course developers use the tag-based migration script, or move `.mbz` files by hand? | The script breaks after the replatform | Assume manual; tell the developers |
| Q6 | *Answered by Phase 0: only Moodle mobile app tokens; no other database accounts* | | |
| Q7 | Who must be told about downtime? Is there a change-approval process? | Comms and approvals | The owner decides each time |
| Q8 | *Answered by Phase 0: the custom webroot scripts are unused; not carried over* | | |
| Q9 | *Answered (D2): bail-out windows are 3 business days for test and 5 for prod; the owner makes each go/no-go call* | | |
| Q10 | Do the `bht_*` and ad-hoc `local_psaelmsync_logs_*` tables, and the trigger's log table, need keeping beyond the archived dumps? | They are not migrated | The archived dumps are enough |
| Q11 | *Answered 2026-11-23: the off-site copy is the owner's copy on the encrypted laptop disk, made and verified inside each window. `netapp-file-backup` holds a second, in-cluster copy* | | |
| Q12 | Who approves the GitHub changes (disabling `build.yml`; environment protection)? | E4 | The owner. Default branch is `main` |
| Q13 | *Answered by Phase 0: `artifacts.developer.gov.bc.ca/m950-learning`* | | |
| Q14 | Who receives alerts, and who is on call? *Legacy's alerts go only to the discontinued Rocket.Chat.* | Monitoring; S12 failure alerts | The owner, by email, until a channel is chosen |
| Q15 | Are there events to avoid when choosing windows (cohort starts, deadlines)? | Choosing windows | Ask before each window |
| Q16 | Is copying production personal data to the owner's encrypted laptop acceptable under PSA policy for the migration pipeline? | §13 uses a local pipeline | It was done on 2026-08-26, 2026-11-17 and 2026-11-18; confirm. *Answered 2026-11-26: covered by the director's low-risk clearance of the existing protections (S9, S16), per the owner* |
| Q17 | Legacy dev is unproven (Galera 4/5 on 2026-11-18; 5/5, Primary and Synced, on 2026-11-25; Routes on the maintenance page; runs 4.5.15). Check and repair it in dev? | Pass B needs a healthy legacy source; S8 needs a restart proof | Repair legacy dev as its own approved dev-only step, after E4 |
| Q18 | *Done 2026-11-23 (owner approved): test's health monitor is `MANUAL_MODE=true`. Undo: `oc -n 950003-test set env deploy/pod-health-monitor MANUAL_MODE=false`* | | |
| Q19 | *Answered 2026-11-23: the owner is the ELM contact for reconciliation (§14.9) and for the first post-opening check* | | |
| Q20 | *Answered 2026-11-23: site-level administration is frozen during bail-out windows (settings, language strings, plugin configuration); admins are told before each window* | | |
| Q21 | *Answered 2026-11-23: the course developers have been told that test's automated course backups haven't run since May* | | |

## 7. Phase 0: read-only discovery — **done 2026-11-18**

All steps ran read-only on 2026-11-18. The results are in
[replatform-950003-phase0-findings.md](replatform-950003-phase0-findings.md) and summarised in §5 and §16. Security
observations are in the owner's private notes. **At the start of each environment's phase, re-run steps 0.2, 0.5, 0.8, 0.11
and 0.13** for that environment.

| Step | What | How (all read-only) |
|---|---|---|
| 0.1 | Log in; one context per namespace | `oc login`; `oc --context … whoami` |
| 0.2 | Inventory | quota, workloads, Services, Routes, PVCs, NetworkPolicies, ConfigMaps, Secret names, RBAC, Helm release secrets; image streams in tools |
| 0.3 | Name collisions | `helm template` (dev and test values), list kind/name, intersect with live objects (normalise whitespace) |
| 0.4 | NetworkPolicies | The union per namespace; confirm no chart policy selects a legacy pod |
| 0.5 | Quota arithmetic | Per class and aggregate, long-running vs time-bound, against admitted requests |
| 0.6 | Crunchy | `oc api-resources --api-group=postgres-operator.crunchydata.com` |
| 0.7 | Image home | Artifactory objects in tools; pull secrets; legacy image references |
| 0.8 | Legacy automation | Health-monitor settings and alert channel; cron; HPAs; GitHub workflows |
| 0.9 | Moodle settings (SQL) | Auth, OAuth2 issuers, plugin setting names, `local_*` tasks, tokens by service, admins, database accounts, `pathto*`, automated backups, repositories, mail, search, column types, **triggers** |
| 0.10 | Custom script usage | php-pod access logs (the nginx `web` pods log nothing) |
| 0.11 | Data sizes | `information_schema`; moodledata `df` and `du`; referenced vs on-disk files; Galera PVC free space |
| 0.12 | Maintenance serving | `maintenance-message` per namespace |
| 0.13 | Routes | Host, target, port, TLS, certificate, annotations; full YAML saved privately |
| 0.14 | Record | Findings document; §5, §6, §16 |

## 8. Phase 1: local preparation (no cluster changes)

Work on a branch (`replatform-950003`) and have changes reviewed. Nothing here touches OpenShift, except pushing images,
which happens as its own approved step.

### 8.1 Chart and pipeline changes
- **C1:** render nginx's FastCGI upstream from the release's own php Service (for example a ConfigMap carrying
  `fastcgi_pass <fullname>-php:9000`), and delete the literal `php` Service. *Done 2026-11-25:* nginx's config is a
  template filled at start from `PHP_UPSTREAM` (only that variable), which the chart sets to `<fullname>-php:9000`; the
  image default `php:9000` keeps Podman compose working. Tested on the local stack.
- **C2:** add `install.enabled` (default `true`). Migrated installs set it to `false`. *Done 2026-11-25:* it gates the
  installer Job and sets `MOODLE_INSTALL_ENABLED` (which turns on `nokeygeneration`).
- **C3:** add `cron.enabled`, so cron runs 0 or 1 replicas (*done 2026-11-25*; it also suspends the cron CronJob mode). Every 950003 values file keeps `cron.mode: deployment` with
  `intervalSeconds: 60`. Moodle expects a cron run every minute, and on Silver Kyverno throttles a CronJob that mounts a PVC
  to hourly (recorded in `cron-deployment.yaml` from the PoC), so cron is a one-pod loop, never a CronJob. The loop doesn't
  start `cron.php` while the backup's `climaintenance.html` is present, and removes a backup-marked one older than
  15 minutes (C8). It never touches an operator's maintenance file.
- **C4:** scope every NetworkPolicy to release selector labels; no `podSelector: {}` anywhere. *Done 2026-11-25:* the
  only offender was the monitoring policy, which opened the metrics ports on every pod in the namespace, legacy's
  included; it is now one policy for this release's php pods and one for its Crunchy pods.
- **C5:** add `moodle.outbound: off | on` (default `off`), which sets `MOODLE_OUTBOUND` for php and cron (§8.2). *Done
  2026-11-25,* with `moodle.reviewerAdmins` (`MOODLE_REVIEWER_ADMINS`, G2). The existing PoC values files set `on`, so
  those sites keep today's behaviour.
- **C6:** add `values-950003-{dev,test,prod}.yaml` (*first version 2026-11-25:* the files exist and render; image digests,
  reviewer addresses and alert recipients are supplied at deploy time, the last two never committed) with:
  - temporary hostnames;
  - the image home and the per-environment image digest (C10);
  - sizes that fit the Phase 0 numbers, with `maxSurge` set so a rollout fits;
  - Postgres instances: **3 in prod, 2 in test during its parallel run** (G3);
  - the temporary Route's `route.allowedSources` (reviewer addresses; *in the chart 2026-11-25*). It is rendered as
    `haproxy.router.openshift.io/ip_whitelist`, and **defaults to admitting nobody**, so the Route is restricted from
    creation (S15, V505);
  - **HPAs set to min = max** (or disabled) in every migration state (RB04);
  - `restoreRehearsal` off until storage headroom is confirmed (C7). When used, the restore always takes an explicit
    target: a nightly set's restore point with its base backup and timeline
    (`--type=name --target=<set id> --set=<label> --target-timeline=<timeline>`), or `--set=<label> --type=immediate` for
    the window's set (V603, V804);
  - alert recipients (Q14).
- **C8, C16:** backups that S12 can rely on (RB10):
  - pgBackRest on `netapp-file-backup`, with the final recovery set also copied to the owner's encrypted disk as the
    off-site copy (Q11).
    - **Retention is time-based** (`repo1-retention-full-type: time`, at least **8 days**), so each nightly set's restore
      point stays reachable for 8 days (J4). A weekly full, daily differential and hourly incremental schedule
      keeps the repository small; Pass A measures its peak use against the PVC (prod 8 GiB, test 3 GiB).
  - a moodledata backup suited to **file** storage (G4, V508, V602–V604): each night, a set of the content the database
    references, on a `netapp-file-backup` PVC, 7 retained, taken during a short **backup pause** (J1).
    - *Built 2026-11-25:* `scripts/ops/moodledata-backup.sh` (ops image) and `templates/cronjob-moodledata-backup.yaml`
      (`backup.moodledata.*`): the PVC (kept on uninstall), its own ServiceAccount allowed to exec into
      `<cluster>-repo-host-0` only, the Crunchy user `moodle-backup` (EXECUTE on `pg_create_restore_point` at bootstrap;
      `SELECT` on `mdl_files` granted in the cutover's load step, and the job alerts clearly without it), 02:30
      `America/Vancouver`, a pod-level deadline of 3600 s, suspended when fenced. The cron loop skips its tick during a
      backup pause and removes a backup page older than 15 minutes, never an operator's. pgBackRest's retention type and
      differential schedule are values; the 950003 files use time-based 8 days on `netapp-file-backup`, a weekly full,
      daily differentials and hourly incrementals.
    - **Why a pause (V801, V802).** Moodle moves content between `filedir` and `trashdir`, and copying a file record adds
      a reference to a hash without writing its content (§5.3). So no copy of the live directories can be proven to match a
      database target. During the pause no Moodle code runs: a web request checks for `climaintenance.html` before it opens
      a database connection (`lib/setup.php`), and the cron loop doesn't start `cron.php` (C3). The restore point, the
      reference inventory and the files then describe one state. The probes don't run Moodle (`php-fpm-healthcheck`, nginx
      `/health`), so pods stay ready and visitors see the maintenance page.
    - **The job never deletes live files (J2).** Moodle's stock trash cleanup stays on. Sets hold referenced content only;
      `trashdir` is not backed up.
    - **Access:** the job mounts moodledata read-write but writes only its own `climaintenance.html`; everything else it
      only reads. It connects to Postgres as its own role, which can read `mdl_files` and run `pg_create_restore_point()`
      (granted in the chart's database initialisation SQL). It reads pgBackRest's repository information through
      `pods/exec`, limited by `resourceNames` to the repository host's pod.
    - **Each run:**
      1. **Lock (V803).** Take a Postgres advisory lock on the job's own session and hold it to the end; if it is already
         held, exit. Before every later change, confirm the session still holds it. If the session is lost, stop; the only
         thing the run still does is remove its own maintenance file (step 7). If a `climaintenance.html` already exists,
         an operator's or another run's, skip the run without pausing.
      2. **Space:** the rotation check below, before pausing.
      3. **Pause and drain.** Write `climaintenance.html`, marked with the run id, atomically (a temporary name, then a
         rename). Wait until **no session of Moodle's database role** has existed for 10 consecutive seconds. Moodle keeps
         no persistent connections (`dbpersist => false`) and there is no pooler, so a session means Moodle code is running.
         Scheduled Jobs that connect as Moodle's role are scheduled outside the pause. Limit: 5 minutes.
      4. **Target (V804).** `SELECT pg_create_restore_point('<set id>')`; record its LSN and timeline. No Moodle
         transaction commits between the end of the drain and the reopening, so the target's boundary is unambiguous.
      5. **Inventory (V801).** Read the distinct `contenthash` of every non-directory `mdl_files` row. Nothing has changed
         since the restore point, so this is the target's own inventory.
      6. **Capture.** For each inventory hash not in the previous published set, copy its content from `filedir`, or from
         `trashdir` if it is there, into this run's staging folder (`incoming/<run id>/filedir/ab/cd/<hash>`), and check
         that its SHA-1 equals its name. A hash in neither tree is a **source gap**: the live site lacks it, not the
         backup. Then copy `secret/` and `lang/`. Limit: 5 minutes.
      7. **Reopen.** Remove the job's `climaintenance.html`. A shell `trap` does this on any exit, including termination at
         the Job's deadline. If the pod dies outright, the cron loop removes a backup-marked file older than 15 minutes (C3).
      8. **Complete and check coverage** (site open). Hard-link every other inventory hash from the previous set. Every
         inventory hash must be present with the right size, apart from recorded source gaps; otherwise the set is not
         published. A source gap not listed in `expected-differences.md` alerts as a live-site incident; the set is still
         published, because it matches the site exactly.
      9. **Database gate (V804).** Wait, up to 30 minutes, until the repository (`pgbackrest info --output=json`) shows a
         backup of the same database system and timeline that finished before the restore point, and archived WAL through
         the restore point's segment. Otherwise: don't publish, keep the previous set, alert.
      10. **Publish.** Write the manifest into the staging folder, then rename the folder to `sets/<set id>/` in one step.
          The manifest records the set id; the database system identifier, timeline, restore-point name and LSN, and base
          backup label; the inventory's count and checksum; the source gaps; the durable items' checksums; and the pause's
          timings. Set files are read-only, because consecutive sets share them.

      If a limit in step 3 or 6 is reached, the job reopens the site, skips the night, alerts, and keeps the previous set.
      The window's recovery set (S12) is written to the same volume as `sets/<window id>/`, so the first nightly run
      hard-links from it and no run copies the whole file store during a pause.
    - **Staging is per run (V803).** A run never touches another run's staging folder, except to remove one older than the
      Job's `activeDeadlineSeconds` plus a margin, whose pod can no longer be running. `concurrencyPolicy: Forbid` stays as
      a second control.
    - **Schedule:** nightly at 02:30 Pacific (J1). The Job has a pod-level `activeDeadlineSeconds`, so it counts against
      time-bound quota (§5.4). The S11 upgrade enables the CronJob, and the fenced profile suspends it. Uptime alerts
      tolerate a pause of up to 10 minutes. A daily CronJob that mounts a PVC is within Silver's Kyverno limit (C3).
    - **Restore** of a nightly set: the database to its restore point
      (`--type=name --target=<set id> --set=<label> --target-timeline=<timeline>`), then the set's files into `filedir`,
      and the durable items (`restore-paired.sh`, §8.3).
    - **Retention and pairing (J4).** A set is a usable pair while the repository still holds its base backup and the WAL to
      its restore point. Each run re-checks the retained sets and marks any whose database half has expired as files-only.
      The newest usable pair is never pruned. pgBackRest keeps 8 days, so a usable pair survives 8 days without a new one;
      alert at 3 days without a new usable pair, and escalate to the owner at 5.
    - **Rotation (V604, V705).** Before pausing, the job estimates the delta from `mdl_files` (the sizes of referenced hashes
      not in the previous set) and needs that much free space plus 10% of the volume. If space is short, it deletes the
      oldest sets, files-only ones first, **only down to the floor of 3**, never below, and alerts. If space is still short,
      it **does not start**, alerts, and leaves the retained sets intact.
    - **Sizes and supported churn (H2):** prod 10 GiB, test 5 GiB. Allowing 25% growth of the live set and 10% overhead,
      that supports about **0.6 GiB a day** (prod) and **0.3 GiB a day** (test) of deleted or replaced content across 8
      sets (7 retained plus the incoming one). A hash is stored once and hard-linked from set to set, and `trashdir` isn't
      copied, so v0.8's cross-tree question (V703) no longer arises.
    - **Alert at 70%,** and whenever retention falls below 7. The response: grow the PVC (every NetApp class can grow, within
      the namespace's storage quota), or the owner approves a shorter retention. Phase 1 estimates upload volume from the
      prod and test dumps (busiest 8-day window) and revises the sizes if that exceeds the allowance.
  - `moodledata-snapshot.sh` fails loudly, or is removed for file-class volumes;
  - every backup Job ends by verifying its artifact.
- **C9:** an SMTP egress policy for php and cron to `apps.smtp.gov.bc.ca`, rendered only when `moodle.outbound=on`.
- **C11:** the public Routes' timeout is set by the cutover patch (§13.2), and by the chart from Phase 5.
- **C12:** nginx adds `X-PSA-Stack: psa-moodle` (and the release name) to every response.
- **C13 (RB12):** in `deploy.yml`, migration mode has:
  - no automatic deploy to any 950003 namespace;
  - no `upgrade.php`; instead, a version check that fails on any mismatch with the pinned build;
  - images referenced by digest;
  - a required-reviewer GitHub environment per namespace.

  *Written 2026-11-25 as a separate workflow, `.github/workflows/deploy-950003.yml`* (the PoC's `deploy.yml` now refuses
  any 950003 namespace): run by hand only, per GitHub environment `950003-dev|test|prod`; images by digest only (from
  `build-exact`); profiles `precommit` (outbound off, cron off, nightly backup off), `commit` (S11: outbound on, cron on,
  backup on) and `fenced` (S13); before any upgrade it runs `upgrade.php --is-pending` from the new php image against the
  target database and refuses unless Moodle reports "No upgrade needed"; it never runs `upgrade.php`; afterwards it runs
  `check-outbound-guard.php` (expecting the guard on before S11, off after) or `verify-fenced.sh`. **Owner setup before
  first use:** create the three GitHub environments with required reviewers; per environment, secrets `OPENSHIFT_SERVER`
  and `OPENSHIFT_TOKEN`, and variables `NAMESPACE`, `ALERT_TO`, `ROUTE_ALLOWED_SOURCES` (JSON list of CIDRs),
  `REVIEWER_ADMINS` and `FENCE_SERVICE`; and decide the 950003 image home (`EXACT_REGISTRY_REPO`) with its push
  credentials.

  The OpenShift and Artifactory secrets are added only after this is merged.
- **C15 (RB14):** separate the application's internet egress (`networkPolicy.externalEgress`) from a narrowly scoped rule
  for ops jobs' Kubernetes API access and alert delivery. Prove both in the isolated dev profile.
- **Fenced profile (S13, V501):** `migration.state: normal | fenced` (*done 2026-11-25*, verified by rendering both states;
  any other value fails the render; `ops/replatform/verify-fenced.sh <namespace> <release>` checks a fence with `oc get`
  only). `fenced` renders web, php and cron at 0 replicas,
  HPAs off, application CronJobs with `suspend: true` (the moodledata backup included), and outbound off. Every upgrade
  during a fence uses it. `verify-fenced.sh` also checks that no backup Job is active and no backup-marked
  `climaintenance.html` remains.
- **Fencing (S13, DR04):** no deny-all NetworkPolicy, because policies are additive. The writer fence and the full shutdown
  are scripted in `ops/replatform/` (§8.3). Any policy meant for the database pods must select Crunchy's own labels: the
  operator's pods don't carry the Helm release selector.
- **Route:** the chart's Route only ever carries the temporary hostname. **The public Routes stay legacy objects** until
  Phase 5.
- **Validation:** `helm lint`, `helm template` and `ops/replatform/check-collisions.sh` (read-only; normalises whitespace).
  *Written 2026-11-26:* `check-collisions.sh <ns> <release> -- <helm args>` renders the release locally and reads the
  namespace with `oc get` (Secret names and labels only). It fails on a rendered kind and name that already exists and
  isn't the release's (NAME); a live name under a PostgresCluster's operator prefix (PREFIX); any selector, either way,
  that matches the other side's pods, pod templates, Jobs, CronJobs or Postgres pods (ADOPT: Services, Deployments,
  StatefulSets, ReplicaSets, PDBs, NetworkPolicies, with `matchExpressions`); and a Route host already in use (HOST). It
  reports, without failing, legacy NetworkPolicies with an empty selector and new policy peers that admit legacy pods.
  Proven: a deliberately colliding chart triggered every category against legacy dev (50 findings), and a release's own
  labelled objects are excluded. **Legacy dev with `values-950003-dev.yaml` (39 objects, Pass A's install): PASS, no
  collisions.** Its notes are the four namespace-wide legacy policies already in §5.8 (`allow-all-internal`,
  `allow-from-openshift-ingress`, `deny-by-default`, `platform-services-controlled-default`). Run it again before every
  install or upgrade beside legacy, and for each Pass C fixture.

### 8.2 Image changes
- **Exact code (C10, S7).** Build one image per legacy build: **test** at `2024100711.03` (Build 20260519), **prod** at
  `2024100711.04` (Build 20260525), and **dev** at `2024100715` (4.5.15, Build 20261005, read by the reviewer on
  2026-11-25). The dev build is used only for Pass B (J3, V805). Every add-on, including `report_allbackups` and the
  theme, is at the commit that matches what legacy runs. **`local_githubsync` is excluded**, because E7 removes it from
  legacy (G1).
- **The cluster images (C13, option A chosen 2026-11-25):** `ops/replatform/exact-code.json` pins, per environment, core
  and every add-on to their commits, a four-file overlay (`ops/replatform/exact-overlay/<env>/`: legacy's own
  `composer.json`, `composer.lock`, `favicon.ico`, `.github/security-tools.json`), and the **tree hash** recorded from the
  code copied off that environment's legacy pods. `ops/replatform/build-exact-tree.sh build <env>` clones the commits
  (submodules at their pins), applies the overlay, drops the agreed exclusions, and **refuses unless the hash matches**.
  Rebuilt in Linux from GitHub on 2026-11-25, all three match: prod `5c42fd93…`, test `ab9f4afe…`, dev `e23ceb72…` (dev
  is the `v4.5.15` release tag with newer `hvp` `8057ece2` and `psaelmsync` `9963cc01`, found by matching git blob
  hashes; its build strips `.gitignore` files). The workflow `.github/workflows/build-exact.yml` (run by hand, per
  environment) does this, builds php, web and cron for `linux/amd64`, checks `version.php` and the exclusions inside the
  image, pushes only when registry credentials exist, and lists the digests for `values-950003-<env>.yaml`. It deploys
  nothing and never runs `upgrade.php`.
  - **It scans what it pushed (V1508).** The daily `image-scan` builds from moving branches, so its green result doesn't
    certify these images.
  - `build-exact` scans each pushed image **by digest from the registry**, and that environment's pinned Valkey, with
    the same Trivy as `image-scan`. It saves the fixable CRITICAL and HIGH counts with the digests and its commit (artifact
    `scan-<env>`).
  - A fixable CRITICAL, or an image it can't scan, turns the run red **after** the digests are saved. A window's
    go/no-go sees it, and only the owner's explicit acceptance can carry it.
  *First CI run, 2026-11-25 (`build-exact`, prod, run 45723409399): the tree matched, php/web/cron built for amd64,
  `version.php` read `2024100711.04` in the image, GitHub sync and `info/` absent; not pushed (no registry credentials).*
- **Keeping images patched (owner decision 2026-11-25: near-daily patching):** every base image is pinned by tag **and**
  digest. `.github/dependabot.yml` proposes new versions (PHP 8.3.x, nginx 1.30.x; minor and major lines held) and new
  digests (upstream OS-security rebuilds) in **one grouped PR a day at most**, plus weekly GitHub Actions updates. CI's
  `lint` refuses PHP base images that disagree. `.github/workflows/image-scan.yml` builds and scans php, web, cron and
  ops with Trivy daily and on Containerfile PRs, fails on fixable CRITICAL, lists HIGH, and reports to the Security tab.
  The ops image now uses upstream `kubectl` 1.32 (`oc` is a link to it): the `oc` 4.15 client had 6 CRITICAL; even
  4.18.56 had 2.
- **How (built 2026-11-25 for prod):** `Containerfile.php` now has a code-free `runtime` stage (`--target runtime`);
  `ops/replatform/Containerfile.php-exact` adds the context made by `prepare-exact-context.sh` from the read-only code
  copy; web and cron are built from it with `PHP_IMAGE`, as usual. The context drops `local/githubsync` (G1) and the
  top-level entries that aren't upstream Moodle at legacy's commit: `config/`, `example.versions.env`, `info/` (a PHP
  configuration checker, publicly reachable on prod and test but self-disabled), `last_migration_timestamp`,
  `migrate-courses/`, `openshift/` and `vendor/` (Composer development files, loaded only for developer-mode error pages).
- **Prove it.** Compare checksums of the image's code tree with the legacy pod's `/var/www/html`, excluding `config.php` and
  the custom webroot files, which are not carried over (Q8). **Prod, 2026-11-25:** all 30,197 files in the image are
  byte-identical to the pod's; the 165 legacy files not in the image are exactly the exclusions above. Every add-on's `version.php` must **equal** `config_plugins` in
  the source dump.
- **System packages:** `unoconv` and Ghostscript (§5.11); nginx 1.30.8 or later and PHP 8.3.37 or later (§5.1).
- **C14, conversion runtime:** `ops/replatform/Containerfile.convert`. It has PHP 8.3 with `mysqli` **and**
  `pgsql`/`pdo_pgsql`, plus the exact Moodle code for each environment. It runs `tool_dbtransfer` in both directions; client
  versions are recorded.
- **The outbound guard (C5).** In `config.openshift.php`, unless `getenv('MOODLE_OUTBOUND') === 'on'`:
  - `$CFG->noemailever = true;` and `$CFG->enablewebservices = 0;`
  - `$CFG->forced_plugin_settings['local_psaelmsync']`: `apiurl` and `completion_apiurl` are set to
    `http://127.0.0.1:9/outbound-disabled`; `apitoken` and `completion_apitoken` to `''`; `enabled` to `0`;
    `notificationemails` to `''`;
  - `local_githubsync` is not in the image (G1, E7). Its manual sync page and file editor send requests even with a blank
    token, so the plugin is removed rather than configured off (V503);
  - **reviewer-only administration (S15, G2):** `$CFG->siteadmins` is forced to the account ids in
    `MOODLE_REVIEWER_ADMINS`, so web maintenance admits only the named reviewers. This applies only while the guard is on;
    the commit point (`MOODLE_OUTBOUND=on`) returns site administration to the database's own setting;
  - `$CFG->scheduled_tasks` disables the `local_psaelmsync` tasks. Verify the 4.5 syntax.
  - `ops/replatform/check-outbound-guard.php` prints the effective values and runs at every checkpoint.
  - *Implemented 2026-11-25 and verified on the local prod copy:* with the guard on, every item above holds (both ELM
    URLs dead, tokens and notification emails empty, both ELM tasks disabled, only the named reviewer is a site admin,
    `nokeygeneration` on, `local_githubsync` absent); with `MOODLE_OUTBOUND=on`, the database's own values return. The
    ELM completion observer never checks `enabled`, so the dead `completion_apiurl` is what stops it.
- **Admins on a guarded copy** must not mark real courses complete. Acceptance uses **synthetic** records (§15, RB11).
- Decide each legacy setting in §5.11 and record the decision in §16.
- A migrated site gets its own Valkey cache configuration; `muc/config.php` is never copied. *(Not implemented as of
  v1.2: the live site uses Moodle's default file store; §0.10 proposes Valkey as the application cache.)*
- **Encryption key (V602):** when `install.enabled=false` (a migrated site, whose key is copied from legacy `secret/`),
  `config.openshift.php` sets `$CFG->nokeygeneration = true`. A missing or unrestored key then fails loudly
  (`encryption_nokey`) instead of Moodle generating a new key and leaving encrypted values unreadable.
- **Trash (J2, V802):** the new stack keeps Moodle's stock trash cleanup. v0.8's `$CFG->fileslastcleanup` override is
  withdrawn, and the backup job never deletes live files (C8).

### 8.3 Migration and recovery tooling (reviewed; `ops/replatform/` is deleted after Phase 5, `scripts/ops/` is kept)
**Forward**
- `migrate-config.php`: the source-side `config.php` for `tool_dbtransfer` (MariaDB, prefix `''`, a scratch dataroot).
- `local-pipeline.sh`:
  1. Restore the dump into MariaDB 10.6.20.
  2. Run `check_database_schema.php`; expect only the §5.2 items.
  3. In the local copy only, drop the reviewed extra tables **and the trigger** (O4). If the source predates E7, run the
     E7 uninstall in the copy, including its `upgrade.php` hash refresh (G1).
  3a. In the local copy only, fill NULLs in XMLDB NOT NULL columns with Moodle's default (`xmldb-notnull.py`, §5.2), and
     record each change for `expected-differences.md`.
  4. **Stop if any version differs** from the image (S7).
  5. Run `migrate.php --dbtype=pgsql --prefix=mdl_ …` with the C14 runtime.
  6. `pg_dump -Fc`.
- `compare-content.sh` (R12), built as `compare-content.php` with `compare-local.sh`: reads both databases through
  Moodle's own DML (so each side's prefix and driver are handled the same way), merges them in id order, and hashes
  every row with SHA-256 over all columns. A column binary on one side and text on the other compares as raw bytes;
  numbers compare by value. It reports table names, row ids and column names only, never values. `expected-differences.md` lists each accepted difference:
  - `log_display` (rebuilt by `tool_dbtransfer`);
  - `search_simpledb_index` (rebuilt on the target with `search/cli/indexer.php --reindex`, never compared);
  - the dropped tables and trigger;
  - `local_githubsync`'s tables and settings, when the source predates E7, and the hash and cache-revision rows its
    `upgrade.php` refresh changes;
  - the NULLs filled with XMLDB defaults (step 3a, `normalised-nulls-<env>.tsv`).

  Any difference not on the list is a no-go.
- **moodledata copy (O1):** `referenced-files.sql` lists the distinct `contenthash` values in `files` (excluding `.`).
  `moodledata-copy-job.yaml` mounts the legacy PVC **read-only** and copies `filedir` with `rsync --files-from=<that list>`.
  The source is `SOURCE_PVC`: legacy's `moodle-data`, or in Pass C the fixture's `fx-<target>-data`, which holds the
  target's verified copy.
  Durable dataroot items (RB07) go per `dataroot-inventory.md`:
  - `lang/` is copied;
  - `secret/` is copied, so values encrypted with Moodle's key stay readable;
  - quarantine folders, `muc/`, caches, sessions, temp, lock and `trashdir` are not copied.

  *Written 2026-11-26:* `scripts/ops/referenced-files.sql` (a `{PREFIX}` template: none on legacy, `mdl_` on the new
  stack), `scripts/ops/moodledata-copy.sh` (in the ops image, which now carries `rsync`),
  `ops/replatform/moodledata-copy-job.yaml` and `ops/replatform/dataroot-inventory.md`. The inventory comes from a
  read-only listing of all three environments, which found entries §5.3 hadn't reviewed: test's
  `psaelmsync_apitest_state.json` (state of `local_psaelmsync`'s API test page; copied) and `cdata_tools/` (8 hand-run
  PHP scripts from 2024 that no code reads; **Q for the owner**, kept on legacy); prod's empty `vendor/`; dev's
  `cdata.json`, `models/` and a hash-named folder. `lang/` is **empty in prod and test**. The key is
  `secret/key/sodium.key`, mode 0400 as Moodle creates it, so only the namespace's own UID reads it. The copy refuses an
  unlisted top-level entry. *Tested locally* in the ops image as a non-root user, with a read-only root filesystem and
  no capabilities, from the 25 November prod file copy mounted read-only: 8,710 files in 20 s, verified; a rerun
  resumes; a deleted and a changed file are repaired by a rerun; a same-size, same-time corruption is not repaired by
  `rsync` but **is** caught by `check-filedir`; an unlisted entry is refused. The Job renders and passes a client dry run
  (legacy volume read-only, distinct labels).
- `reverse-precheck.sh <postgres>` (RB08): finds values distinct in Postgres that would collide in a unique index under
  legacy's `utf8mb4_unicode_ci` (case- and accent-insensitive), using an ICU primary-strength collation. It reports index
  names and counts, never values. An early warning only: the reverse import stays the final check.
- `check-filedir`: every referenced `contenthash` exists in the target with the right size, and its SHA-1 equals its name.
  The known missing files (prod 3, test 9) are listed in `expected-differences.md`.

  *Written 2026-11-26* as `scripts/ops/check-filedir.sh` (kept after Phase 5: restores use it), and
  `ops/replatform/expected-differences.md`. **Known missing files are measured, not listed:** in each window,
  `check-filedir` runs first against the frozen legacy's own `filedir` with the final dump's list, and the target must
  then match that set exactly; a known-missing hash that turns up present also fails. Prod 3 and test 9 (Phase 0) are
  the reference figures. *Tested* on the 25 November prod file copy against the untouched 18 November dump: 8,772
  referenced, 8,710 intact (size and SHA-1), 62 missing. Those 62 are **not legacy gaps**: they were deleted, and purged
  from `trashdir`, between the dump and the copy. The backup tests' "62 known gaps" (§8.4 item 8) are the same
  artifact. After a restore from a nightly set, any
  gap other than the manifest's recorded source gaps is a failure.

**Recovery sets (S12, V602, V603; in `scripts/ops/`, kept after Phase 5, V806)**
- `recovery-set-manifest`: written by each nightly backup and by the window's recovery set. It names the database target
  (the window's backup label, or a nightly set's restore point with its timeline, base backup label and database system
  identifier), the file set and its reference inventory's count and checksum, any source gaps, the durable items, the chart
  values and image digest, the Secret names, and every checksum.
- `moodledata-backup` job (C8; it replaces the VolumeSnapshot-based `moodledata-snapshot`, C16): lock, pause and drain,
  restore point, inventory, capture, reopen, coverage and database gates, publish; with rotation and retention. It never
  publishes a set that fails a gate, and never deletes live files.
- `restore-paired.sh <manifest> <empty target>`: restores the database to the manifest's exact target (`--type=name` with
  `--set` and `--target-timeline` for a nightly set; `--set` with `--type=immediate` for the window's set), and refuses if
  the repository's database system identifier differs from the manifest's. It then restores the set's files into `filedir`
  and the durable items, onto **empty** storage. It never borrows `secret/` or `lang/` from a running source. It ends with
  `check-filedir` against the restored database, a login, the language-customisation check and the encryption canary below.
- **Encryption canary** (dev only): a synthetic value encrypted with `\core\encryption::encrypt()` and stored in a
  dedicated, synthetic config row before the backup. After the restore, `\core\encryption::decrypt()` must return it.
  Moodle 4.5 creates a **new** key silently when `secret/key` is missing (`lib/classes/encryption.php`, `get_key()`), so a
  successful boot alone proves nothing. Migrated installs also set `$CFG->nokeygeneration = true` (§8.2), so a missing key
  raises `encryption_nokey` instead.

**Safety and state**
- `state-capture.sh <name>` / `state-restore.sh <name>` (S14): write, or restore exactly, an immutable named capture
  (`precutover`, `prereturn`). A capture holds maintenance mode, cron replicas, all Route YAML, the health monitor, replica
  counts and `DB_NAME` for each consumer. The output is private (S9). *Written 2026-11-25:* capture is read-only (legacy's
  maintenance state via its own `cfg.php`); restore is a dry run unless `--apply`, restores only legacy objects (Helm
  owns the new stack's), and replaces Routes and env arrays whole. Since V1503, a restore:
  - stops on any read or apply error (only NotFound counts as missing);
  - stops **before cron and Routes** if php doesn't roll out, or maintenance can't be restored and read back;
  - after applying, compares again, and succeeds only if the namespace then matches the capture. Tested read-only against legacy dev: a fresh capture
  matches, and an altered copy produced exactly its four differences with the right commands. Legacy `DB_NAME` comes
  from the `moodle-secrets` Secret on php, cron **and the pod-health-monitor**.
- `writer-fence.sh` / `writer-unfence.sh` (S13, DR04, V501): work from an inventory of every ingress path (public,
  temporary and restricted Routes) and every writer (web, php, cron, application CronJobs and Jobs). The fence script:
  1. moves the Routes to the fence target;
  2. runs `helm upgrade` with the fenced profile, falling back to an imperative scale-to-0 and suspend if Helm fails, then
     retries the upgrade;
  3. runs `verify-fenced.sh`.

  *Written 2026-11-25* (`writer-fence.sh`, `writer-unfence.sh`; to be exercised in Pass A). The chart's own Route moves
  with the fenced profile via `migration.fenceService`; the fence page is `maintenance-message` where it exists (dev
  running, prod at 0 replicas, **none in test**).

  Postgres stays up. Neither script needs the new application to respond. `writer-unfence.sh` upgrades with the normal
  profile.
- `verify-fenced.sh` (V502): **no SQL.** Checks that every application controller is desired at 0 with 0 pods, no
  application Job is active, every application CronJob is suspended, and no Route reaches the new application. Run it
  after every upgrade while fenced.
- `full-shutdown.sh` / `full-start.sh`: the writer fence plus `PostgresCluster.spec.shutdown`, and the reverse.
  *Written 2026-11-26; to be exercised in Pass A.* `spec.shutdown` is now a chart value (`postgres.shutdown`, default
  false), set with `helm upgrade --reuse-values`, so a later upgrade can't silently keep Postgres stopped or start it.
  `full-shutdown.sh` waits until no pod of the cluster remains and re-runs `verify-fenced.sh`; `full-start.sh` waits for
  a Ready primary before `writer-unfence.sh`.
- `fence-target`: a static maintenance page the Routes can point at (legacy `maintenance-message`, or the chart's own page).
  The choice is decided and rehearsed in Pass B.
- `restrict-routes.sh <routes> <reviewer-ips>` / `unrestrict-routes.sh` (S15, DR08, DR09): add or remove
  `haproxy.router.openshift.io/ip_whitelist` on the named Routes. Hostnames stay the same, so SSO callbacks keep working.
  *Written 2026-11-26:* a dry run unless `--apply`. Before changing a Route, it records the current value (or its
  absence) in a private state folder and refuses to overwrite an existing record; `unrestrict-routes.sh` puts back
  exactly that and checks it reads back. It refuses `0.0.0.0/0` and anything that isn't an IPv4 address or CIDR.
  *Tested:* dry runs against legacy dev's `moodle-web` (nothing changed or recorded), bad input refused, and both record
  forms restored correctly in a dry run.
- `reviewer-write-check.sql`: before the commit point, lists log-store write events by users outside the reviewer list.
  Expect none.
  *Written 2026-11-26:* the acting user (`realuserid` during "log in as") must be on the list; prints a summary and the
  other writers by id and event name only; psql exits 3 if there are any. *Tested on the local prod copy:* it found the
  local test steps' own writes (user 0 from CLI scripts, and test users), as intended. **CLI steps in the window write as
  user 0**, so the window log must account for each user-0 write before `0` may be added to the list.
- `recovery-package.sh` (S8, RB09): export legacy manifests, ConfigMaps, Secret names (values only into the private
  folder), image digests (pulled and saved), and a read-only copy of the `moodle-app-data` code PVC. The result is private
  and checksummed.

  *Written and run 2026-11-25 on legacy dev (read-only, 2 minutes, 597 MB):*
  - **Manifests** of 15 kinds as `oc apply`-ready JSON, the new stack's Helm objects left out. Dev: 21 Services,
    40 ConfigMaps, 14 PVCs, 8 NetworkPolicies, 4 ImageStreams, 3 BuildConfigs, and the rest.
  - **Images:** all 10 running digests recorded. The namespace's own php, web and cron images were copied by digest with
    `skopeo` (`dir:`), and the script checks that each manifest's sha256 equals the running digest. The copied php
    image loads and runs (PHP 8.3.37). Images from Artifactory (Galera, Redis, backup) are recorded by digest only.
  - **Secrets:** names and keys only; values only with `--with-secret-values`.
  - **Code:** `/var/www/html` from a running php pod, 29,741 files, hashed in the pod and checked against the copy. It
    includes the `config.php` mounted over it, so the package holds credentials and stays private (S9).
  - The `SHA256SUMS` check passes, and the folder is owner-only and read-only.

  *Still open:* the test and prod packages, taken close to their windows (§10, §11). The dev restart proof passed
  (below).
- `restart-proof.sh <ns> <package> [--apply]` (S8): read-only checks that each live php, web and cron pod template equals
  the package's, the running digests are the package's copies, the php pod's code matches `code.sha256` file for file,
  the login page renders through the web Service with the site's host name, and cron completed a run in the last
  5 minutes. `--apply` deletes one pod of each, waits for the replacements and repeats every check on them.
  *First run, legacy dev, 2026-11-25:* checks 1-3 pass; **the login page fails (HTTP 500)**, because legacy dev's Moodle
  sessions are broken. Dev has **no `redis-proxy` Service** (test and prod have one, identical to the legacy template
  `moodle-nginx/openshift/redis-proxy.yml`), and the `redis-proxy` pod has been stuck since 2026-11-02: it logged
  `no such host` for `redis-node-0` while Redis restarted, and drops every connection since. Redis itself is healthy (5/5
  ready, DNS resolves). Not public, because dev's Route points at the maintenance page. Pass B (J3) and the restart proof
  both need legacy dev working, so the fix (create the Service, restart the proxy) comes first.

  *Fixed with the owner's approval, 2026-11-26 00:44Z:* `redis-proxy` Service applied in `950003-dev` (identical to
  test's), and `redis-proxy` restarted; the login page renders again. Rollback: `oc -n 950003-dev delete service
  redis-proxy`. The dev package was retaken afterwards (`recovery-package-950003-dev-20261126T004421Z`, 598 MB, now with
  22 Services).

  ***Restart proof PASSED on legacy dev, 2026-11-26 00:47-00:50Z (owner-approved):*** all five checks passed before;
  `restart-proof.sh --apply` deleted the php pod, one of three web pods and the cron pod; the replacements were ready in
  32 s; all five checks passed again on the new pods (same digests, the same 29,741 files, login page HTTP 200, cron
  completing runs). Log: `private-backups/restart-proof-950003-dev-20261126T004705Z.log`. The "drain a node" repeat is not
  possible: tenants on the shared Silver cluster cannot cordon or drain nodes. A pod rescheduled to another node is the
  closest equivalent, and the replacement pods are evidence of it only if they landed elsewhere (not required for S8).

**Return (D3, RB13)**
- `bailout-dump-check.sh`: accepts only a single-database `mariadb-dump`, without `--databases`. It rejects `USE`,
  `CREATE DATABASE`, `DROP DATABASE` and any statement naming another schema. It reports the table count and checksums.
- `return-guard.sh` (V1501) holds a return's identity and state:
  - **Identity:** a `RETURN_ID`, bound to the cluster, namespace, Galera, capture, checksum record and dump.
  - **State:** a private journal, plus the database's own `COMMENT`: `loading`, `loaded`, `handover`, `live`.
  - **Fresh proof** before any import or drop:
    - ownership, by this attempt's nonce;
    - no pod terminating;
    - nothing names `moodle_bailout`: no workload template at any replica count, pod, ConfigMap or referenced Secret
      (Secrets are tested privately, never printed);
    - the backup's mounted configuration, read inside its pod, doesn't name it;
    - legacy fenced and drained;
    - no connection on any Galera node;
    - no privilege but the import account's;
    - every Galera node Primary and Synced.
  - `commit` records §14.8.
  - Local negative tests: `test-return-guard.sh`.
- `bailout-import.sh`:
  1. As an approved E5 step, after the guard's proof, create `moodle_bailout` (tagged with this attempt) and the account
     `moodle_bailout_import` with privileges on `moodle_bailout.*` **only**.
  2. Load the return's own checked dump (bound by SHA-256) through that account, then tag the database `loaded`.
  3. Drop the account afterwards.

  `--abort` drops an attempt only on the guard's proof, and never one that was handed over.
- `db-consumers.md`: the reviewed inventory of everything that selects legacy's database. That is php and cron (via
  `DB_NAME`), **the pod-health-monitor (also `DB_NAME`, found 2026-11-25)**, the database backup
  (`moodle-db-backup-storage-config`), and anything else the pre-phase re-run of Phase 0 finds.
- *Written 2026-11-25 in `ops/replatform/`:* `bailout-dump-check.sh`, `bailout-import.sh`, `frozen-checksums.sh` (all
  proven locally, §8.4 step 6); `which-db.php` (fed on stdin, so nothing is written to legacy's code volume; proven in
  legacy dev and on the local stack); `bailout-switch.sh`, `bailout-unswitch.sh`, `legacy-fence-infra.sh`,
  `verify-legacy-fenced.sh`, `legacy-cleanup.sh` (dry run by default; the read-only parts run against legacy dev; the
  changes themselves are exercised in Pass B); `db-consumers.md` and `unique-conflicts.md`. "Reaches legacy" is decided
  from each Service's selector against legacy web and php pods: in dev that is `php`, `php-backup` and `web`.
- `bailout-switch.sh` / `bailout-unswitch.sh` (D3, DR01, DR02, DR05):
  1. `GRANT ALL PRIVILEGES ON moodle_bailout.* TO 'moodle'@'%'`, then prove a php pod can connect to it as `moodle` before
     anything switches.
  2. `oc set env deploy/php deploy/cron DB_NAME=moodle_bailout` (cron stays at 0), and the same for any other consumer in
     `db-consumers.md`. Wait until ready.
  3. Prove every consumer's database (V506):
     - **php:** run `which-db.php` in each pod to print the effective `$CFG->dbname`;
     - **cron (still at 0):** check the Deployment template's `DB_NAME`, then run a probe pod built from cron's own pod
       template with its command overridden, so neither the cron loop nor its wrapper runs:
       `oc debug deploy/cron --one-container -- php /var/www/html/ops/which-db.php`. It must print `moodle_bailout` and
       connect;
     - **any other consumer** in `db-consumers.md`: its own check.

     A consumer with no evidence fails the handover.
  4. Retarget the backup (`mariadb=mariadb-galera:3306/moodle_bailout`) and restart its pod.

  The undo reverses each step from the return's capture: `DB_NAME=moodle`, the original backup target, then
  `REVOKE ALL PRIVILEGES ON moodle_bailout.* FROM 'moodle'@'%'`.
- **Legacy targets (V1504).** Every name above is legacy's own. Pass C returns into a fixture beside legacy dev, so the
  tools take every name from a **target bundle**, `ops/replatform/targets/<target>.env`: the php, web and cron
  Deployments, the env consumers, the backup and its ConfigMap, the code and data volumes and paths, the frozen database,
  the application account, the return database and import account, and the label selector that scopes captures.
  - `legacy` is legacy's own names, in each of legacy dev, test and prod: nothing changes there.
  - `fixture-test` and `fixture-prod` are the names each fixture is built with (§9). Each has its own database,
    account, return database and import account, and no backup or health monitor.
  - Where a namespace holds a fixture, every tool refuses to guess: give `LEGACY_TARGET=legacy` or
    `LEGACY_TARGET=fixture-<target>`.
  - A return binds its target and the bundle's SHA-256 (`return-guard.sh new`). Every later step takes them from
    `RETURN_ID` and refuses another.
  - A capture records its target, and `state-restore.sh` restores with that target only.
  - `unrestrict-routes.sh` opens only the target's own Routes, under that target's commit gate.
  - Bundles are read as data, never run, and every value is checked.
  - `legacy-target.sh show <ns>` prints the target that applies there; `legacy-target.sh render` fills in a Job manifest
    (§14.4).
  - `legacy-unchanged.sh <ns> <legacy capture>` (read-only) proves that legacy itself is still exactly as captured: every
    restore scope matches, php is on `moodle`, and nothing names `moodle_bailout`.
- **Pass C fixture (`fixture.sh`, `fixture.jq`; §9).** It builds a target's legacy fixture in 950003-dev from the
  target's recovery package, dump and verified file copy, with the bundle's names. A bundle that disagrees is refused.
  - **`render`** (local) is `fixture.jq`'s transform of the package. It knows test's three Deployments and every
    ConfigMap they mount, and refuses anything else: another Secret, volume kind or claim, `envFrom`, an image not pinned
    by digest, an unknown session handler, nginx backend or `cron.sh`. The recorded differences are listed in
    `fixture.jq`'s header. Rendered from test's real package: 22 objects.
  - **`check`** (read-only):
    - the package's checksums and source;
    - the dump's footer, nothing outside its own database, and its tables;
    - the file copy's parts, manifest, `secret/` and `lang/`;
    - no live selector over a fixture pod, and none of the fixture's over a live pod;
    - no other egress policy selecting fixture pods;
    - Galera's Service, nodes and free space on every node;
    - the quotas;
    - what of the fixture already exists, and any open return into it.

    `FX_DUMP_BYTES=<n> check <target> <package> - -` checks the cluster alone, before the dump exists.
  - **`build --apply`**, in five resumable phases:
    1. the images, pushed by digest and read back;
    2. the objects, each carrying its render's hash;
    3. the database, created with its own account. The dump is checked by SHA-256 inside the Galera pod, then loaded
       *as that account*, so nothing outside `moodle_fx_<target>` can be written. Definers are dropped, and the tables
       are compared on every node;
    4. the files, through a loader pod; each volume must equal its list, file for file. An interrupted load is
       extracted again; foreign files stop it;
    5. the start, with `which-db.php`, the cron probe and `restart-proof.sh`'s checks.

    It refuses any state it didn't make.
  - **`delete --apply`** (S16):
    - refuses while a return into the fixture is open, or if anything labelled as the fixture is named otherwise;
    - drops only databases tagged as the fixture's or a return's;
    - then proves nothing is left, by label, by name prefix and on every node.
  - `restart-proof.sh` with `LEGACY_TARGET=fixture-<target>` compares the fixture with the same render of the same
    package, and its code with the package's list, except the files the fixture mounts over it. Legacy's own proof is
    unchanged.
- **Legacy fence for an abandoned return, in two tiers (V504, V601, H3).** `maintenance.php` loads Moodle's configuration
  and connects to the database before it reads `--enable`, so it can't be the fence when legacy PHP or Galera has failed.
  - `legacy-fence-infra.sh` (**required; OpenShift API only**): points every Route in the `prereturn` capture that
    reaches legacy at the static fence page, and confirms legacy cron is desired at 0 with 0 pods.
  - `verify-legacy-fenced.sh` (**no PHP, no SQL**). The invariant is by backend (V704): **no Route in the inventory
    reaches legacy** web, php or their Services. During the abandonment the public Routes target the fence page; after
    resumption they target the new stack, which also satisfies it. Legacy cron is at 0 with 0 pods, and no legacy Job or
    CronJob that runs Moodle code is active. This stops **new** ingress only; it does not prove that requests legacy
    had already accepted have finished (V702), which is why cleanup starts with drain.
  - `legacy-cleanup.sh` (**ordered; each step requires the previous one**, V702):
    1. **Maintenance and drain:** `maintenance.php --enable` on legacy (CLI maintenance, which also blocks any request
       arriving through an internal Service), then wait until no legacy php request or Moodle CLI process is running.
       Needs legacy PHP and Galera.
    2. **Switch back and prove it:** `bailout-unswitch.sh` (`DB_NAME=moodle` on php, cron and every consumer in
       `db-consumers.md`; the original backup target), then `which-db.php` on every php pod and the cron probe must show
       `moodle`.
    3. **Frozen checksums:** `frozen-checksums.sql` must match the §14.0 record, taken **after** the switch.
    4. **Remove the return's resources:** only on the guard's fresh proof, never on earlier marks. The import account
       and `moodle_bailout` are dropped only if the database's tag is unchanged at that moment. Step 2 already revoked
       the grant.

    If a step can't run, **it and every later step wait**, and nothing is changed partially: until step 1 succeeds,
    legacy's database configuration (`DB_NAME`, the grant, the backup target) is left exactly as it was. The script
    records where it stopped, and why, in the return's own `pending-cleanup.md`; re-running it resumes from that step.
    It refuses a committed return, and a legacy that isn't proven fenced.
  - **While `pending-cleanup.md` lists anything:** no Route reaches legacy, legacy cron stays at 0, and legacy is not
    reopened, is not a return target, and is not the last resort. The original `moodle` database is preserved, and
    `moodle_bailout` is kept.
- `frozen-checksums.sql`: per-table `CHECKSUM TABLE` of the frozen `moodle`, taken at `prereturn` and compared after any
  abandoned return (V504), after the consumers have been switched back (V702). If Galera is unavailable it waits, as
  pending cleanup (V601).
- `unique-conflicts.md`: how to read and resolve a unique-key failure in the reverse conversion (RB08). Every resolution is
  an owner decision.
- `quiescence-pg.sql` (RB05; **returns only**, V502): a fresh `pg_stat_activity` read, checked against an allowlist of our
  management sessions. Write counters are reported as supporting evidence only. A failure stops the return; it is never
  part of an abort.
  *Written 2026-11-26:* a session is allowed only if both its role and its application name are listed; client
  backends on the moodle database only; never prints query text; psql exits 3 on any other session. *Tested locally:*
  idle passes; a planted session named `intruder` fails it. The row counters (`tup_*`) are the ones to watch:
  `xact_commit` moves with read-only sessions too.
- `elm-reconcile.md` (DR06, V605; *written 2026-11-26*, with the two extraction queries, tested on the local prod copy):
  compares three sources over a reconciliation window:
  - ELM's records of received completions, obtained by the owner as the ELM contact (Q19);
  - Moodle's `course_completions`;
  - `local_psaelmsync_logs`.

  It classifies each completion as received and logged, received but not logged (interrupted), logged but not received, or
  completed but never sent. **Nothing is re-sent blindly:** a completion is sent again only after ELM's records show it
  wasn't received. Ambiguous cases are decided with ELM; anything unresolved after 5 business days goes to the owner, who
  records the outcome.

  The window depends on how the return ended:
  - **successful return:** from the §13.3 baseline to the §14.1 end-mark;
  - **abandoned return:** from the fence start minus a margin (the longest observed cron task or request, at least
    15 minutes) to the moment the new site resumed. A request or cron task interrupted by the fence can leave a
    completion saved but never sent, or sent but never logged, and the plugin's `process_course_completion` task does not
    replay anything (its `execute()` is empty).
- **Removed in v0.4:** `bailout-swap.sql` / `bailout-unswap.sql` (RB01).

### 8.4 Full local rehearsal
Use the **final post-fix prod dump**, which includes the trigger, and the test dump. The local stack runs on a Podman network
created with `--internal`, so it has no route to the internet.
1. Restore and run the schema check. Expect **only** the §5.2 items. Drop the extra tables and the trigger in the copy.
2. Run `tool_dbtransfer` into Postgres (C14 runtime) and time it. Run `compare-content.sh`: only the expected differences.
3. Boot psa-moodle locally against the Postgres copy with the referenced moodledata. **First boot, prod, 2026-11-25** (exact
   image, no files yet): `upgrade.php --is-pending` reports no upgrade needed; `check_database_schema.php` says "Database
   structure is ok" (the §5.2 drift is gone on Postgres); the login page renders with the `bcgovpsa` theme and the "BC
   Government Login" button; the site starts in maintenance, because the freeze's `maintenance_enabled = 'cli mode'` is
   carried over and only `maintenance.php --disable` clears it. Status checks: cron not running (no cron locally), one
   queued ad hoc task, and `registration_cron_task` at the maximum fail delay, which it already is in prod. **With files
   (2026-11-25):** a read-only copy of the referenced files (8,710 of 8,772, 2.4 GiB, every SHA-1 correct) plus `secret/`
   and `lang/` (empty: prod's language customisations live only in `tool_customlang`). The 62 missing are the 3 known
   (§5.3) plus 59 referenced in the 18 November database but deleted and purged from prod since, the skew of copying
   files a week after the dump; a real window takes both at the same freeze. Moodle used prod's copied key with
   `nokeygeneration` on. Check:
   - `admin/index.php` shows **no pending upgrade**;
   - the environment check passes;
   - the site starts in maintenance;
   - pages work.
4. **Guard test (R2):** with the guard on, complete a **synthetic** course as a synthetic user. Confirm the ELM POST went to
   the dead address and nothing else, and that no email left. Record the cleanup: delete the synthetic records, or reload the
   baseline. `ops/replatform/guard-test.php --run | --cleanup` does this. **Passed on the local prod copy, 2026-11-25:** a
   learner with no ELM enrolment record makes the observer stop at an alert email with no recipients; a learner with a
   synthetic ELM record makes it POST to the dead `completion_apiurl`, and the attempt is logged as `Error`. Cleanup left
   no synthetic course, user or log row.
5. **Reverse direction with new writes (R12, RB08):**
   1. Create a user, a course, an enrolment, an upload, a quiz attempt, a completion, and **two tags differing only by
      accent in one collection**.
   2. Run `tool_dbtransfer` from Postgres into an empty local MariaDB. It must **stop on the tag conflict**; resolve it per
      `unique-conflicts.md` and run it again.
   3. Run `compare-content.sh`, then boot the legacy code against the result. Confirm the records exist and there is no
      pending upgrade. Create another record to prove IDs continue correctly.
6. **Import safety (RB13):** run `bailout-dump-check.sh` against a dump made with `--databases`; it must reject it. Load a
   good dump through the restricted account into a local `moodle_bailout`. Prove that a planted `INSERT INTO moodle.…` is
   denied and that a copy of the "frozen" `moodle` is unchanged. **Passed locally, 2026-11-25,** against the prod copy:
   the checker accepted the real return dump (511 tables, 16 s) and rejected the `--databases` dump (`CREATE DATABASE`,
   `USE`) and five planted statements, each for its own reason; `bailout-import.sh` loaded it in 92 s and dropped its
   account; an account with the same privileges could write `moodle_bailout` but was denied `INSERT INTO moodle.config`
   and `DROP DATABASE moodle`; `--abort` removed only `moodle_bailout`; `frozen-checksums.sh` matched on all 514 tables
   after every step.
7. **GitHub (V503):** confirm the image has no `local_githubsync`, and that a copy restored from a pre-E7 dump has none of
   its tables or settings after the pipeline. On a copy that **has** HTTPS egress (the dev profile, not `--internal`), its
   former URLs return 404, and no connection to GitHub is attempted.
8. **Moodledata backup (V801–V803),** with the job image's own tools, against a local Postgres copy, local php and cron,
   and a local moodledata. **First results, 2026-11-25** (`scripts/ops/moodledata-backup.sh` in the ops image, against the
   prod copy and its 2.4 GiB of files; pgBackRest stood in by a stub, so the real gate is for Pass A): first set, pause
   24 s (drain 9 s, all 8,711 files copied and SHA-1-checked in 15 s, the 62 known gaps recorded; they are an artifact of the test data, not legacy gaps: see `check-filedir` in §8.3); every later night, pause
   9 s, nothing copied, the rest hard-linked (same inode, no extra space); two runs at once: the second exits on the lock;
   an operator's maintenance file: skipped and left alone; a drain that never quiets (a Postgres worker owned by the
   local superuser): the site reopened at the 5-minute limit, alert, night skipped; archive behind the restore point: not
   published, previous sets kept, staging kept for diagnosis; rotation to the retention limit works. Fixed on the way:
   the drain counts only client sessions; the job must run as the php pods' UID (`secret/key` is mode 0400), which
   OpenShift's namespace default UID gives both; busybox has no `join`/`comm`. **A silent-failure bug, found and fixed
   the same day:** busybox `grep -vxF -f <empty file>` matches every line (GNU grep matches none), so once a set's gap
   list was empty its coverage check could not fail. Every set difference now uses one `awk` helper that is safe with
   empty files, "what to copy" is the inventory minus what the previous set actually holds (so last night's gaps are
   looked for again), and a hash missing from a damaged previous set is fetched from the live site, SHA-1-checked, and
   alerted. Proven: a file deleted from the previous set made the next run refuse to publish; with self-healing, the
   following night fetched it and published. **Restore of the file half** (`scripts/ops/restore-set-files.sh`): onto an
   empty volume in 13 s, 8,711 files, SHA-1 all correct, coverage and the `secret/`/`lang/` checksums verified; Moodle
   booted on it with `nokeygeneration` found every referenced file but the 62 known and decrypted with the restored key.
   Still to test: the V801 sequence with
   live file activity during the pause, a killed run (cron-loop clean-up), and the real pgBackRest gate. Cases:
   1. **the pause:** web requests get the maintenance page without opening a database connection; the cron loop starts no
      `cron.php`; a request still running when the pause starts holds the drain until it ends; each 5-minute limit reopens
      the site and skips the night;
   2. **the target's inventory:** a file uploaded just before the pause, after the previous run, is in the inventory and the
      set. The review's V801 sequence (an upload, a file-record copy in flight, a deletion, then `recover_file()`) arranged
      around the pause leaves no hash required at the restore point outside the set;
   3. **negative test:** remove one inventory hash from a staged set; the hash is required at the restore point, and the
      set is **not** published;
   4. **a source gap:** a referenced hash deleted from the live volume before a run is reported as a source gap and alerts;
   5. **overlap:** two runs started together: the second exits on the lock and changes nothing. A run whose database
      session is cut stops before its next change. A killed run's maintenance file is removed by the cron loop after
      15 minutes, and its staging folder is left alone until its deadline has passed;
   6. a run interrupted at each step, a space-short run that prunes to the floor of 3, and a run that can't start;
   7. an unchanged hash is the **same inode** in consecutive sets.
9. Write the measured timings into §13.

**Exit gate:** reviewers sign off v1.0 of this runbook, and the owner approves the start of Phase 2.

## 9. Phase 2: 950003-dev (the only place for experiments)

- **2.0 Prerequisites.**
  - **E4, GitHub (once, for all environments):**
    - disable legacy `build.yml` and cancel any queued or running runs;
    - confirm `scheduled-rebuild.yml` is still disabled;
    - put psa-moodle's deploy workflow under C13, with required reviewers;
    - add branch protection on legacy `950003-test` and `950003-prod`.

    *Restoration condition:* re-enable only if the replatform is abandoned for an environment, and only after its pipeline is
    fixed.
  - **E4, dev:** scale the dev pod-health-monitor to 0. *Restoration condition:* scale to 1 if the replatform of that
    namespace is abandoned.
  - **Repair legacy dev (Q17)** as its own approved dev-only step: Routes back on `web`. Galera read 5/5, Primary and Synced,
    on 2026-11-25; re-check it before Pass B.
  - **E7 rehearsal:** uninstall `local_githubsync` in legacy dev with the exact E7 commands, and roll it back once. Then
    schedule E7 for test and prod (each at the start of its own window since 2026-12-03, E7).
  - **Recovery package and restart proof (S8, RB09):** build the package for dev. From it alone, with the old pipeline
    untouched, start fresh legacy php, web and cron pods (delete one pod of each). Prove the site works. Repeat after
    draining a node, if the platform allows it. The test and prod packages are proven by their Pass C fixtures (J3).
  - **Egress proof (C15):** with `externalEgress=off`, show the application cannot reach the internet while backup checks
    still reach the Kubernetes API.
  - **Rehearsal matrix (J3, V805).** No rehearsal returns a database to code other than its own (S7):

    | Rehearsal | Legacy code | Source database | Conversion runtime and new image | Returns into |
    |---|---|---|---|---|
    | Pass A | n/a | none (empty install) | prod build | n/a |
    | Pass B (twice) | legacy dev as deployed: 4.5.15, `2024100715` | legacy dev's own | dev build | legacy dev's own pods |
    | Pass C, test | test's recovery package, `2024100711.03` | test's latest verified dump | test build | the test fixture |
    | Pass C, prod | prod's recovery package, `2024100711.04` | prod's post-fix dump | prod build | the prod fixture |

  - **Isolated legacy fixture for Pass C,** one per target, each built as its own approved dev change:
    - a separate database on legacy dev's Galera (the same MariaDB 10.6.20), loaded from the target's dump, after checking
      Galera's free space. Legacy dev's own database is never touched, and never downgraded;
    - legacy php, web and cron started from the target's **recovery package** alone (its images by digest and its
      configuration, with `DB_NAME` set to the fixture database). This is also that package's restart proof (S8). The
      fixture keeps sessions and caches on its own volume instead of legacy dev's Redis: the one recorded difference from
      the package;
    - **distinct names and labels,** so that no legacy dev Service, Route or NetworkPolicy selects a fixture pod and no
      fixture object selects a legacy dev pod (`check-collisions.sh`);
    - **exactly the names in its target bundle** (`ops/replatform/targets/fixture-<target>.env`, V1504):
      - `fx-<target>-php`, `-web` and `-cron`, and volumes `fx-<target>-app-data` and `-data`;
      - its own database `moodle_fx_<target>` and account of the same name (never `moodle`, so legacy dev's connections
        never count as the fixture's);
      - return database `moodle_fx_<target>_bailout`;
      - **every one of its objects labelled `replatform.psa-moodle/fixture=<target>`**; nothing of legacy dev's carries
        that label.

      The return tooling finds the fixture only through that bundle.
    - a moodledata PVC of about 4 GiB with the target's referenced files, `secret/`, and `lang/` when the target has files
      there (test's and prod's `lang/` are empty: their language customisations live in `tool_customlang`);
    - `psaelmsync_apitest_state.json`, the inventory's other durable item (`dataroot-inventory.md`):
      - test's copy missed it, so on 2026-12-01 it was read from test and written to the fixture, checked by SHA-256 and
        mode;
      - prod's copy takes it as its own chunk.
    - no public Route; at most a restricted temporary Route for reviewer addresses (S15). Reviewers sign in with the local
      admin account, because SSO is registered only for the target's own hostnames;
    - an egress NetworkPolicy that selects only the fixture's pods and allows DNS and legacy dev's Galera pods on port
      3306, nothing else. Before loading, confirm no other policy grants those pods egress;
    - storage: see the budget below; one fixture at a time, removed after its pass.
    - **Built with `fixture.sh`** (§8.3):
      - `check`, then `build --apply` as the approved dev change, then `restart-proof.sh --apply` as its own approval;
      - deleted with `fixture.sh delete --apply`.

      It needs the target's **dump and verified file copy first**: Set B's read-only extraction from the target (the
      dump and `offsite-copy.sh`) comes before the fixture, not after.
    - **Galera free space (2026-12-01).** In the morning (read-only), dev's nodes 0, 1 and 3 had about 1.79 GiB free
      each, and nodes 2 and 4 about 4.3 GiB.
      - Each node keeps **14 days** of binlogs (`expire_logs_days=14`; this section first said 1 day, wrongly) and
        purges only when it rotates. So nodes 0, 1 and 3 still held 1 GiB binlogs from 13 November. Test's and
        prod's nodes are healthy: two recent binlogs each, 4.5 to 6.9 GiB free.
      - Nodes 1 and 3 purged their 13 November binlog themselves, at a rotation at 08:51Z.
      - **The owner approved purging the expired binlogs.** `PURGE BINARY LOGS BEFORE NOW() - INTERVAL 14 DAY` on nodes
        0, 1 and 3 removed only node 0's, so node 0 went from 1.7 GiB free to 2.7 GiB. Afterwards nodes 0, 1 and 3
        each had about 2.7 GiB free, all Synced.
      - `check` wants twice the dump (its data and its binlog) plus 1 GiB on every node. Test's dump is 72 MiB, so it
        needs about 1.2 GiB.
      - **Before prod's Pass C,** the owner may choose a wider purge of logs that haven't expired:
        `INTERVAL 1 DAY` frees about 2 to 3.5 GiB a node. Dev's Galera doesn't use binlogs for replication or
        backups.
    - **Before prod's fixture:**
      - Prod's dump carries `trg_log_completion_criteria_delete`. With binary logging on, an account without SUPER
        can't create a trigger (error 1419), so loading as the fixture's account stops there.
      - The fixture must create that trigger separately, as the administrator, with the fixture's account as its
        definer. This is to be built and tested before prod's Pass C; test's dump has no trigger.
- **Rehearsal states: storage and compute (V1007, V1205).** Dev has **34.66 GiB** of storage free since 2026-11-26 (two
  unmounted PVCs deleted with approval), and a long-running compute quota of 4 cores and 32 GiB of requests, of which
  legacy dev holds 1,380m and 3,688 MiB. PVCs can't shrink, so between passes the release is uninstalled **and its
  PVCs deleted**, including the backup PVC, which `helm.sh/resource-policy: keep` otherwise preserves. Each state is a
  `deploy-950003` overlay; its storage comes from `scripts/chart-storage-budget.sh`, which renders it and counts every
  volume, Crunchy's included. Valkey has no volume from v1.3 (§0.11).

  | State (overlay) | Shape | Storage | Compute requests, new stack (with legacy dev) | Runs there |
  |---|---|---|---|---|
  | Pass A (`dev-pass-a`) | 1 of each | 8 GiB | 951m / 3,072 MiB, measured (2,331m / 6,760 MiB) | done (§0.10) |
  | Pass B (`dev-pass-b`) | 1 of each | 17 GiB | about 951m / 3,072 MiB (2,331m / 6,760 MiB) | the dress rehearsals |
  | Pass B-HA (`dev-pass-b-ha`) | php 3, web 3, Postgres 3 | 23 GiB | about 2,250m / 6,900 MiB (about 3,630m / 10,600 MiB) | failover, evictions, load |
  | Pass B-HA with a paired restore | plus the restore's Postgres 3, files 4, repository 1 | 31 GiB | plus the restore's pods | a restore after a failover |
  | Pass C (`dev-pass-c`) | 1 of each | 23 GiB; 29.1 with the fixture's volumes (code 2, moodledata 4, shared 0.1; `fixture.sh check` counts them) | about 951m / 3,072 MiB, plus the fixture's 175m / 576 MiB | production-scale acceptance |
  | Pass C paired restore, fixture removed | plus Postgres 4, files 5, repository 1 | 33 GiB | plus the restore's pods | the S12 restore at scale |
  | *Pass C at three instances, with the fixture* | | *35 GiB: doesn't fit* | | *not planned* |

  - The Pass B-HA compute is Pass A's measurement plus two php, two web and two Postgres pods. It leaves about 370m of
    CPU headroom: a php rollout's surge pod (200m) fits, and Jobs with a deadline count against the separate
    time-bound quota (4 cores). Record the admitted figures in Pass B-HA, and stage any Job that the quota refuses.
  - The Pass C restore leaves 1.66 GiB spare. The fixture's database lives in legacy dev's existing Galera volumes
    (check their free space first), so it adds no PVC. The backup PVC's class (`netapp-file-backup`) has its own
    48 GiB cap, 5 GiB used.
  - Nothing in legacy dev is scaled down for any state, and Galera is never scaled or restarted.
  - Measure actual use in each pass and correct the next overlay before it runs.
- **Pass A: coexistence with an empty install.**
  - `check-collisions.sh` first. Then `deploy-950003` with profile `empty-install`, `site_host=temporary`, overlay
    `dev-pass-a`: the installer, outbound off, external egress off. Then `backup-role-grants.sql` and
    `encryption-canary.php create`.
  - Verify the legacy object list and the legacy site are **unchanged**; compare before and after.
  - Record **admitted** requests of every pod, including sidecars, rollout surge and backup Jobs, **in the quota class each
    one is actually charged to** (DR07). These numbers finalise the D1 request (§5.4).
  - Record the actual Postgres collation (RB08).
  - Exercise:
    - a pgBackRest backup, and the repository's peak use under the time-based retention schedule (C8);
    - a restore drill, with an explicit recovery target (C7);
    - pod-kill and PDB behaviour;
    - alerts (then delete each deliberately failed Job, or `KubeJobFailed` repeats until it's gone);
    - **the writer fence and the full shutdown**, and their reverses, with quota measured in each state (RB04, DR04).
  - ***First run, 2026-11-26 (owner-approved; fifth attempt, `deploy-950003` run 45757308604):*** **installed.**
    Helm `deployed`; Moodle's installer completed (511 tables); the outbound guard verified on; the login page is served
    through the restricted temporary Route ("Log in to the site | PSA", HTTP 200). **Legacy dev unchanged:** it matches
    the `prepassa` capture, and its workload images are identical to the baseline. Measured, against the baseline (dev,
    Pass A size): requests **+951m CPU, +3,072 MiB memory, +9 GiB storage**. Crunchy's sidecars
    (`replication-cert-copy`, `pgbackrest`, `pgbackrest-config`) take the namespace's default 50m / 256 MiB each because
    the chart doesn't size them, so one Postgres instance pod requests 401m / 1,344 MiB and the repo host 100m / 512 MiB:
    count them in prod's quota (D1). Collation (RB08): `en_US.utf-8`, ctype `en_US.utf-8`, UTF8, PostgreSQL 15.15.
    **Egress, live (C15):** from the php pod, the internet (`www.google.com:443`), the SSO server
    (`loginproxy.gov.bc.ca:443`), the SMTP relay, legacy's Galera (`mariadb-galera:3306`) and the Kubernetes API
    (`142.34.194.119:6443`) all time out; Postgres, Valkey and DNS work. **First pgBackRest backup:** full backup
    `20261126-045042F` (276 s, 5 MiB, empty site). Crunchy's first backup Job failed three times on its start-up race
    (`hash ... does not match local hash`: the repo host's configuration hadn't caught up yet) and succeeded on its
    fourth attempt, about 8 minutes after creation; expect this on every new cluster. (The console keeps showing the
    three failed pods of that Job; they are history, not a fault.)
    **Backup role and canary (owner-approved):** the restricted role `moodle-backup` existed from the first install with
    both bootstrap grants (V1004); `backup-role-grants.sql` granted SELECT on `mdl_files` and proved nothing broader;
    `encryption-canary.php create` stored the canary, which decrypts with the dataroot's key.
    **First nightly moodledata backup, run by hand (owner-approved, Job `psa-moodle-moodledata-backup-manual-1`):
    published.** The drain, as the restricted role, waited **162 s** for Moodle's sessions to end (V1001 fixed: v1.0's
    query would have counted none); restore point `rp-set-20261126T045919Z-1` with its WAL segment closed; **the gate
    against the real pgBackRest passed** on the first look: the live system identifier matched, base backup
    `20261126-045042F_20261126-050006I` (the hourly incremental), WAL archived through the restore point's segment
    (V1002); the ops pod reached the Kubernetes API through the new egress rule; 4 files, published. **To follow up:** a
    162-second pause is longer than J1's "about a minute", most likely Moodle 4.5's cron keep-alive holding `cron.php` for
    up to 3 minutes; within the 5-minute drain limit, but worth shortening (*fixed in the chart 2026-11-26: cron runs
    with `--keep-alive=0`; §0.9 "Still open in Pass A"*).
    **Integrity check, run by hand (owner-approved): passed:** repo host found by name; full, daily and hourly backups
    current; `pgbackrest verify` clean; required tables present.
    **Paired restore drill (S12, C7, V1012; owner-approved): PASSED** on `rp-drill-2`: Crunchy restored a new cluster to
    restore point `rp-set-20261126T045919Z-1` (`--type=name --set=<incremental> --target-timeline=1`), the set's files
    went onto an empty volume, and the check found every referenced file present with the right SHA-1, missing files
    exactly equal to the recorded gaps (none), no upgrade pending, and **the canary stored before the backup decrypting
    with the restored key**: the files and the database are a pair. The drill's objects were deleted afterwards
    (approved) and storage returned to the post-install figure. Three script defects found and fixed on the way: a set
    with no gaps stopped the script silently (`grep` under `pipefail`); Crunchy rejects `--target-action` in a restore
    request (it sets it itself), which left the first drill waiting in `ReadyForRestore`; and the check Job ran before
    Crunchy reset the restored `moodle` role's password to the new Secret, so it now retries (`backoffLimit: 4`).
    **Pod kills (owner-approved), one at a time with the login page probed every 2 s:** every component recovered by
    itself. web: ready in 8 s, about 20 s of connection failures then 503; php: 9 s, about 10 s of 502; cron: no site
    impact; Valkey: 20 s, about 20 s of 500; Postgres primary: back within seconds, about 12 s of 500. These outages come
    from dev's single replicas. Test runs php 2, web 2, Postgres 2; prod php 3, web 3, Postgres 3, so those kills there
    should be invisible or a short failover. **Valkey is one replica in every environment and has no disruption
    budget:** in prod, any Valkey restart (node drain, eviction, out of memory) means about 20 s of errors for every user,
    where legacy runs Redis with Sentinel on 5 nodes. *(Owner's decision 2026-11-26: sessions move to Postgres and Valkey
    becomes the cache; §0.10. Built in v1.3, with a single cache-only Valkey and a bounded interruption accepted; §0.11.)*
    **Open question for the owner and the next review:** accept that,
    or run Valkey with a replica and Sentinel before prod. The php and web budgets (`maxUnavailable: 1`) allow evicting
    dev's only pod, which is right for dev and harmless at 2 or more replicas.
    **Alerts fired on purpose (owner-approved):** a backup run with a zero drain limit paused, reopened at once and
    emailed "drain limit reached: skipped tonight"; the pair-age watch with zero-day thresholds emailed its ESCALATE
    message. Both reached the owner through the ops jobs' SMTP rule (relay: "Queued mail for delivery"); the site
    stayed open. **Delete a deliberately failed Job as soon as its email arrives:** the platform's `KubeJobFailed`
    alert fires for every Job left in the Failed state and repeats until it's gone. The two test Jobs were left in
    place and set off repeated `KubeJobFailed` warnings overnight; they were deleted (owner-approved) 2026-11-26
    ~15:50Z, leaving no failed Job. Pass B's failure tests (the backup matrix) do the same: each deliberate failure
    ends with `oc delete job <name>`.
    **Writer fence, full shutdown and their reverses (owner-approved), quota in each state (requests, CPU / memory):**
    normal 2,331m / 6,760 MiB. `writer-fence.sh` (58 s): every `verify-fenced.sh` check passed, the temporary Route
    served the maintenance page; 1,981m / 5,928 MiB. `full-shutdown.sh`: Postgres stopped with both volumes kept
    (storage unchanged), still fenced; 1,480m / 4,072 MiB. `full-start.sh` (86 s): primary ready, fence lifted, site
    back; 2,331m / 6,760 MiB, the normal figure exactly; CronJobs resumed, the outbound guard still on, and legacy dev
    matching its capture. One script defect: `full-shutdown.sh` counted the operator's finished backup-Job pods, which
    keep the cluster label, as Postgres pods still running, so it reported a timeout although Postgres had stopped;
    it now counts live pods only.
    Earlier attempts each found a defect, fixed before the next: `oc` missing on the runner; pasted variables breaking
    the render; an empty AlertmanagerConfig recipient; Valkey not available through `m950-learning`; the empty reviewer
    list. Still to fix with the next images: the `X-PSA-Stack` header (C12) isn't set, and the responses expose
    `server: nginx/1.30.8` and `x-powered-by: PHP/8.3.37` (*fixed in code 2026-11-26, live after the next build; §0.9
    "Still open in Pass A"*).
  - **The empty install needs `REVIEWER_ADMINS=2`** in the `950003-dev` environment. With outbound off the guard makes
    only the reviewer list site admins, and Moodle's installer creates its admin as user 2 and then calls `get_admin()`
    (`lib/installlib.php` line 521). The fourth attempt, 2026-11-26, failed exactly there with the list empty, after
    installing every plugin. `deploy-950003` now refuses `empty-install` unless the list includes 2. Pass B sets the list
    back to the real reviewers' ids in legacy dev's data.
  - **Undo:** first delete a failed installer Job if there is one (`oc delete job psa-moodle-install`): Helm never
    removes a failed hook, and its pods hold the moodledata volume, which then can't be deleted (the second undo,
    2026-11-26, timed out on exactly that). Then `helm uninstall psa-moodle --wait` (it removes the PostgresCluster, and
    Crunchy then removes its pods and volumes); then delete what survives an uninstall by design: PVCs `psa-moodle-moodledata-backup` (resource policy
    keep) and `data-psa-moodle-valkey-0` (a StatefulSet volume; not created from v1.3, when Valkey has no volume), and Secrets `psa-moodle-admin` and
    `psa-moodle-valkey-auth` (keep). Verify no object labelled for the release or for `psa-moodle-pg` remains, storage
    is back to its baseline, and `RESTORE_SCOPE=all state-restore.sh <ns> prepassa` reports a match.
    *Rehearsed 2026-11-26 after Pass A's first install failed (an empty AlertmanagerConfig recipient, and Valkey not
    available through `m950-learning`): every check passed, and legacy dev matched its capture exactly.*
- **Pass B: dress rehearsal of the cutover (§13) and the return (§14).** Legacy dev is the source, at its deployed 4.5.15
  with the dev build (J3), and its Routes play the public Routes. Record the starting state (S14) first. Each run must
  include:
  - ***Started 2026-11-26:*** Pass A uninstalled by the rehearsed undo (owner-approved): `helm uninstall`, then the two
    kept PVCs and two kept Secrets deleted; nothing of the release or of `psa-moodle-pg` left; storage back to
    62,814 MiB; legacy dev matches `prepassa`; the deploy account kept. v1.4's dev build: `build-exact` run
    45884132438 (4.5.15, commit `befd3f8`). Legacy dev captured as **`prepassb`**. `check-collisions.sh` on the
    bootstrap render with those images and `dev-pass-b`: **PASS**, 0 collisions.
  - ***Bootstrap, 2026-11-26*** (`deploy-950003` run 45886022456, owner-approved; the gate approved in chat): fenced
    release installed, Postgres primary ready about 84 s later, Valkey up as a Deployment, both database Secrets
    created, storage 80,222 MiB (Pass B's 17 GiB), legacy dev matches `prepassb`. The workflow's verify step failed on a
    race (`oc wait` before Crunchy had created the primary); fixed, and the checks were completed by hand: `FENCED`.
    **S15 proved: the router enforces the reviewer allowlist.** The temporary Route answered the owner's allowed
    address (HTTP 200, the maintenance page) and **refused the owner's phone on cellular**, with no data loaded yet.
  - ***Files pre-copied, 2026-11-26*** (§13.1 T−7d, owner-approved):
    - a pre-window dump of legacy dev (`mariadb-dump --single-transaction`, 5 s, 22 MB, 713 tables, footer and
      SHA-256 checked), loaded into the local pipeline's MariaDB (`local-pipeline.sh dev`, version `2024100715`);
    - `referenced-files.sql`: 7,519 hashes, 1.64 GiB, no hash with two sizes;
    - a read-only check Job on legacy's own filedir found **1,399 referenced files missing from legacy dev itself**,
      none in its `trashdir` (prod: 3, test: 9). By area: H5P libraries (`mod_hvp` 681, `core_h5p` 404), automated and
      user course backups (163, about 1.3 GB), H5P exports and cached assets, 2021 user icons and badge images. They are
      legacy dev's own gaps, accepted as Pass B's known-missing list; H5P content may not render in dev on **either**
      stack, so Pass B's functional checks compare like with like;
    - `rp-moodledata-copy`: **6,120 files copied and verified** (size and SHA-1), `lang/` and `secret/` identical, 0
      unexpected missing, in about a minute; legacy dev matches `prepassb`.
    - Found on the way: `check-filedir.sh` stopped silently on an empty or comments-only known list (`grep` under
      `pipefail`); fixed in the repository, so the next build's ops image carries it. Pass B is unaffected: its known
      list isn't empty.
  - ***Local dry run, 2026-11-26*** (pre-window dump; laptop, no cluster change): `local-pipeline.sh dev all` first
    **stopped before any change**: `version-compare.php` compared versions as text, and legacy dev's `2024100715`
    (database) against `2024100715.00` (code) differed only in form. Fixed to compare decimal values (prod's `.04` and
    test's `.03` had matched by luck of formatting). Rerun: 289 s; every version matches (455 plugins);
    `local_githubsync` uninstalled on the copy with only documented changes; `tool_dbtransfer` 247 s; **row counts
    identical, 511 tables, 1,054,418 rows**; `compare-local.sh dev forward`: only the expected differences (D6's three
    tables, `log_display`).
  - **Window 1's plan:** [passb-window-1.md](passb-window-1.md): forward through CP1–CP3, then the CP3 rollback, after
    E4 and the Q17 repair of legacy dev.
  - ***Window 1 ran 2026-11-26, 20:33–21:45 UTC (72 minutes; owner-approved as a set; the owner made every checkpoint
    call and approved each gate in chat).*** P1 (dev monitor to 0), P2 (Q17: `moodle-web` back on `web`; legacy dev
    serves its login page) and P3 (`passb1-ready`) first.
    - **Freeze:** E1 (503 on the public URL), drain, E2, quiescence (`wsrep_last_committed` unchanged for 5 min, 0
      application connections on all 5 nodes). **Final dump: 713 of 713 tables identical to the live frozen database**
      (1,062,091 rows).
    - **To CP1** (42 min, including 10 lost to an operator slip): file delta verified (6,120 intact, the 1,399 known
      gaps, 0 unexpected); local conversion 204 s, every version matching, **511 tables and 1,055,722 rows
      identical**; only the expected differences. **CP1: GO.**
    - **To CP2:** `pg_restore` 9 s, **511 of 511 tables identical** to the local copy, all owned by `moodle`; file
      references identical (7,519); backup role grants checked; `precommit` deploy (run 45897274346): version check,
      guard and cache mapping all pass (application and session caches on Valkey, first live proof of §0.12); web
      maintenance, sessions cleared, caches purged, search index, canary decrypts. The owner logged in as the copy's
      `admin`. **CP2: GO.**
    - **To CP3:** `review` deploy (run 45898735232; its checks pass); `moodle-web` restricted and repointed (E3);
      the public hostname served the new stack to the owner and **refused the phone on cellular**; **SSO signed in**
      (twice). Caveat: SSO mapped the owner to `admin`, because P4 had set `admin`'s email to the owner's and the
      issuer auto-links by email (`requireconfirmation=0`); a plain user's SSO login is run 2's check. The write check
      found only the operator's own planned step. **CP3: GO on the evidence, no-go by plan.**
    - **CP3 rollback, 2 minutes:** writer fence 10 s (`FENCED`, no hostname reaches the new stack); legacy dependencies
      hold (5 Sentinels with quorum, `redis-proxy`, `php`, `web`); `state-restore.sh … passb1-precutover psa-moodle
      --apply` 7 s; **legacy dev matches `passb1-precutover` exactly** and serves its own login page.
    - **Defects found and fixed** (each in its own commit):
      - `moodledata-copy.sh` refused legacy's `climaintenance.html`, which E1 creates at every freeze, so every real
        final copy would have failed. Allowed and never copied. This window ran the fixed scripts from the Job's
        ConfigMap, a logged deviation that took two mechanical retries; the next build carries the fix.
      - `version-compare.php` compared versions as text (`2024100715` against `2024100715.00`); found by the dry run.
      - `check-filedir.sh` stopped silently on an empty known list; found by the pre-copy.
      - `deploy-950003`'s verify step ran `oc wait` before Crunchy had created the primary.
      - `state-restore.sh` could never confirm a restored Route, because `oc replace` rewrites
        `last-applied-configuration`; it now ignores that annotation.
      - The plan omitted `state-restore.sh`'s release argument (without it, it would patch the new stack's own
        Deployments), `backup-role-grants.sql`'s `-v backup_role`, and the canary's `MOODLE_ROOT`. The plan and §13.4
        are corrected.
    - **Facts learned:**
      - Moodle 4.5's `maintenance.php --enable` also writes `maintenance_enabled='cli mode'`, so the copy arrives in
        maintenance and `--disable` resets it.
      - `reviewer-write-check.sql` counts the operator's own CLI steps (user 0): reconcile them against the window log,
        or start the check after the last planned CLI step.
      - The issuer auto-links SSO identities to accounts by email; in test and prod, `admin` carries a former
        colleague's email.
    - **Operator slips** (all corrected in the window log): zsh word splitting (two steps logged as done that hadn't
      run), a drain loop that couldn't recognise zero, and a misread grouped count.
    - **Next:** the new stack stays fenced with the loaded copy. Before run 2: a build with the fixes, then discard the
      copy (separate approval). Run 2 goes through the commit point and a return (§14), and checks a plain user's SSO.
  - ***Reset for run 2, 2026-11-26*** (owner-approved): the copy discarded by the rehearsed undo (storage back to
    62,814 MiB; legacy dev matching `passb1-precutover`, after `state-restore.sh` learned to skip the release's Route and
    Crunchy's own objects); `build-exact` with window 1's fixes (run 45901281051, `1c46829`); bootstrap (run
    45902512348; the fixed verify step passed); files pre-copied with the fixed ops image as is (6,120 intact, 0
    unexpected). Owner decisions: email stays diverted to the owner (already so in dev's and test's databases); **ELM
    goes to a mock** in run 2. **Run 2's plan:** [passb-run-2.md](passb-run-2.md).
  - a rollback at **every** checkpoint (CP1, CP2, CP3), ending in exactly the recorded state;
  - a rollback with **new PHP down**, with **new Postgres down**, and after a **failed Helm rollout** (S13; the old site's
    return must not need the new site);
  - the **restricted Routes** (S15): only reviewer addresses reach the copy, SSO works on the real hostname, and the write
    check finds nobody else (DR08, DR09);
  - one complete forward run to reopening, with the commit point recorded before it happens (S11);
  - a return (§14) that includes:
    - an **import interrupted halfway**, recovered by dropping `moodle_bailout`, with the frozen `moodle` proven untouched;
    - an **out-of-scope SQL statement denied**;
    - a **writer fence with new PHP down**, followed by a successful extraction from the still-running Postgres (DR04);
    - the **handover**: the runtime grant, `DB_NAME` on php and cron, `which-db.php` on every consumer, the backup retarget,
      and the full undo (DR01, DR02, DR05);
    - an **ELM reconciliation dry run** against a mock endpoint, including a request interrupted between sending and
      logging (DR06);
    - a **validation failure after the handover**, undone with `bailout-unswitch.sh`, with the new site resumed and no work
      lost;
    - a complete return to legacy dev, ending with legacy reopened by its own approval;
  - **representative new writes** before the return: uploads, edits and deletes, a course restore, a quiz attempt,
    synthetic completions, accent-distinct tags, and fresh IDs (RB08, RB11);
  - a check that legacy serves the CLI maintenance page;
  - the fourth review's scenarios (V501–V508):
    1. a fenced `helm upgrade` (with `outbound=off`), including a failed upgrade and a retry, with no application writer
       reappearing throughout an extraction;
    2. a precommit abort with the new Postgres **unavailable for the whole procedure**;
    3. GitHub: the plugin is absent, and no request leaves for GitHub under the HTTPS-capable CP3 profile;
    4. an abandoned return **after** legacy web validation, with a reviewer session left refreshing, and the frozen
       `moodle` proven unchanged;
    5. the Route restricted before import, and a non-reviewer admin from an allowed address refused;
    6. the cron database proven by the probe while cron stays at 0;
    7. the snapshot rotation, including an interrupted run, and every restore state within the resource budget.
  - the fifth to seventh reviews' scenarios (V601–V605, V701–V705, V801–V806):
    1. **an abandoned return with legacy PHP unavailable** for the whole procedure (legacy php scaled to 0 in dev):
       `legacy-fence-infra.sh` and `verify-legacy-fenced.sh` succeed, the new stack resumes, `legacy-cleanup.sh` stops at
       step 1, and legacy's `DB_NAME`, grant and backup target are **unchanged** (V702);
    2. **an abandoned return with Galera unreachable** for the whole procedure. Galera is made unreachable **without
       stopping or restarting it**: its client Service's selector is patched to match nothing, and the tooling's
       database target is pointed at a pod that doesn't exist. The new stack resumes; cleanup stops at step 1 with nothing
       changed. Then restore the Service, re-run `legacy-cleanup.sh`, and see it complete steps 1–4 in order, with the
       frozen `moodle` unchanged;
    3. **a long legacy request still running** when the Routes move (a slow synthetic request from a reviewer address):
       cleanup waits at step 1's drain until it finishes (V702);
    4. after resumption, `verify-legacy-fenced.sh` passes with the public Routes on the new stack (V704);
    5. the existing abandonment after legacy web validation (scenario 4 above) still passes;
    6. **ELM after an abandoned return** (mock endpoint): fence while one completion's request is in flight and another
       has been received but not logged; abandon; reconciliation finds both, re-sends only the unreceived one, and sends
       nothing twice;
    7. **backup capacity:** replacement activity (upload, then delete or replace, at the supported daily allowance)
       over a full rotation (runs started by hand, K1), an interrupted run, and a space-short run that prunes to the floor of 3 and alerts, all
       within the destination's size. Record the peak space used;
    8. **the backup pause (V801–V804)** on the real stack:
       - uploads, file-record copies and deletions right up to the pause and straight after it, with Moodle's own trash
         cleanup on its schedule: every published set restores to its restore point with every referenced file;
       - a long request holding the drain to its limit: the site reopens, the night is skipped, and the alert fires;
       - two runs started together, and a run killed during the pause (the cron loop reopens the site within 15 minutes);
       - delayed archiving (the repository host scaled to 0 during a run): the set waits, isn't published, and the
         previous one is kept;
       - Postgres down during a run: the site reopens and nothing is published;
       - a Postgres failover between two sets, then a restore of the older set to its recorded timeline (in Pass B-HA:
         Pass B runs one instance).
  - the ninth review's scenarios (V1201–V1205), with **sessions in Postgres and Valkey as the cache from the first
    install** (§0.11):
    1. **Valkey under traffic on real data,** web and cron: killed with requests in flight; down for 10 minutes;
       recovery; eviction pressure (`maxmemory` reached); concurrent cache rebuilds. Expected: failures only in the
       second it goes; slower but successful pages while it's down; nobody logged out. **Count how the failures show**
       (the friendly page's 500, Moodle's own error page with a 404, or a cut-off page) and record the mix (self-review
       V1304). **Staleness:** change a gradebook category and a course category in one session, restart Valkey, and
       check another open session sees both changes (V1301). **Retained-cache connectivity loss (V1506):**
       - cut php off from a running Valkey with a NetworkPolicy for five minutes, and make the same two changes;
       - restore the connection, record whether the other session reads stale values, and how long they stay;
       - follow §13.5: detect the case from its signals, purge, and confirm both changes read fresh;
    2. **sessions:** several requests sharing one session (a quiz page with autosave), many sessions, a long request, a
       php pod killed mid-request; lock waits and connections against `max_connections`;
    3. **the nightly pause with database sessions:** idle logged-in users don't hold it; an in-flight request and a lock
       waiter do, within the drain limit; the skipped-night alert when they don't;
    4. **session lifecycle:** a cookie saved before logout is refused after a paired restore, after the cutover and
       after a return;
    5. **SSO under the `review` profile** at CP3, with email, ELM, web services and GitHub still fenced;
    6. **in Pass B-HA** (`dev-pass-b-ha`, an upgrade of the Pass B release): a Postgres failover under traffic; pods
       evicted through the Eviction API one at a time, as a drain does, against the disruption budgets; then the load
       test below.

  Time everything. From the measured durations, set a **latest-abort time** for each window. **Do this twice cleanly.**
- **Performance acceptance (V1206–V1208; the owner's bar, §0.10).** Legacy loads a page in about 200 ms and was
  load-tested past 1,500 concurrent users; losing that speed is a deal breaker.
  - **Gate first:** Platform Services review and schedule the test, even though it runs inside dev
    (`prepare-to-load-test-application-on-openshift.md`). Email `PlatformServicesTeam@gov.bc.ca` with:
    - the traffic's origin: a Job in 950003-dev, against each stack's web Service, never a Route. Moodle checks the Host
      header and sends `Secure` cookies (HTTPS wwwroot, `sslproxy`), so the generator pod carries a TLS-terminating
      sidecar: JMeter talks HTTPS to `localhost`, and the sidecar forwards plain HTTP to the web Service with the
      wwwroot's Host header (self-review V1305). This leaves out the router; the browser probe below covers the full
      path. The Route's reviewer allowlist is never widened for the generator;
    - the ramp, duration and rate;
    - its dependencies: none outside the namespace (SSO and every integration are excluded);
    - the abort criteria: errors above 5% for 2 minutes, any effect on legacy dev, or a quota refusal.

    The run itself must start on a weekday after 17:30 or at a weekend, with the owner present as namespace
    administrator, and the generator pod must have a **pod-level** `activeDeadlineSeconds` (`spec.template.spec`): only
    that puts it in the time-bound quota, not the Job's own deadline (self-review V1314).
  - **Scenario:** Moodle's own load-test generator (`admin/tool/generator`), which produced the plan legacy's BlazeMeter
    runs used (legacy's cleanup script deletes its forum replies). `maketestcourse.php --size=XL` builds a synthetic
    course with 10,000 enrolled synthetic users in each dev stack. `maketestplan.php --size=XL` writes the JMeter plan
    and users file. Each simulated user logs in with its own session and cookie jar, then views the front page, the
    course, a page, the forum and a discussion, posts a reply, views the participants, and logs out. Run with Apache
    JMeter (open source) in the time-limited Job, from the same plan file against both stacks.
  - **Prerequisites (self-review V1314):**
    - the synthetic users' password reaches Moodle as `$CFG->tool_generator_users_password` through the chart value
      `loadTest.generatorPasswordSecret` (a Secret with key `password`, dev only);
    - the synthetic users have accepted the site policies (legacy dev's data has `tool_policy` policies), or the first
      login of every user lands on the policy page;
    - the plan's login assertions match the `bcgovpsa` theme's markup;
    - the site is out of maintenance mode for the run;
    - `maketestcourse.php` and `maketestplan.php` run with `--bypasscheck` (they otherwise need developer debugging).
  - **Like-for-like comparison (self-review V1306):**
    - the relative check runs at **equal shape**: psa-moodle at one php replica with legacy dev's CPU limit (1.5 cores),
      against the legacy side; the 1,500-user target runs separately at prod shape (Pass B-HA);
    - the legacy side runs against a **disposable legacy fixture database** loaded from legacy dev's dump (the Pass C
      fixture's machinery, with mail disabled there), never against legacy dev's own `moodle`: the generator writes
      10,000 users, a course and forum replies, and legacy has no outbound guard.
  - **Workload, stated explicitly** (the plan's pacing is a throughput cap *shared by all users*, 120 requests a minute
    unless set):
    1. normal: 50 users at 120 requests a minute for 15 minutes;
    2. load: a ramp to **1,500 users** over 10 minutes, then 30 minutes at **3,000 requests a minute** (one page per
       user about every 30 seconds);
    3. burst: 300 logins within 60 seconds.

    A run fails if its achieved rate is below 95% of the target: a slow stack must not pass by sending less work.
  - **Success means saved work, not HTTP 200:**
    - the plan's assertions check every page is logged in (confirm they match the `bcgovpsa` theme's markup first);
    - the reply count after the run equals the successful reply samples;
    - between runs, the synthetic replies and logs are deleted, as legacy's cleanup script did.
  - **Measured alongside:**
    - per page: median, p95, p99, errors and throughput;
    - PHP-FPM workers and queue: `php-fpm-healthcheck -v` in each php pod every 10 s (V1209);
    - Postgres: connections, lock waits, WAL rate and replica lag;
    - Valkey memory and `evicted_keys` (any eviction is a finding: Moodle's Redis store assumes nothing is evicted,
      self-review V1313);
    - pod memory and CPU, each PHP-FPM worker's memory, and the generator's own CPU (a saturated generator invalidates
      the run). The worker memory sets the php pods' final memory limit and `pm.max_children` (self-review V1303).
  - **Browser probe:** headless Chromium times full page loads (warm and cold, median and p95) through each stack's
    Route, as a reviewer address. It runs before the load and during it, on login, dashboard, course, forum discussion,
    quiz attempt and a file download.
  - **Pass criteria (proposed; the owner approves the numbers before the run):**
    - no errors in the steady state;
    - achieved rate at least 95% of target;
    - each page's p95 within 20% of legacy dev's on the same scenario, **and** within an absolute budget per page;
    - the budgets are set from legacy's measured browser timings, legacy prod's anonymous pages (§0.10) and legacy
      dev's logged-in pages in Pass B, and approved by the owner;
    - fault phases (the Valkey outage, a Postgres failover) are judged separately: failures only at the moment of the
      fault, and recovery within a minute.
  - **On a miss,** the stack is tuned (PHP-FPM pool and memory, Postgres, Valkey memory) and re-tested; **prod's** cutover
    does not proceed on a miss. Pass C repeats the browser probe with each target's own image and data.
  - **When (owner, 2026-11-30):** the load test gates **prod's window**, not Pass C or test's window. Platform Services
    is backlogged (the prod quota request of 2026-11-25 was still waiting on 2026-11-30), and test's users are a handful
    of course developers. Booked by email the same day, asking whether in-namespace traffic needs a slot at all.
  - **Owner, 2026-12-06: prod launches without the formal load test.** Real peak is about 50 concurrent users, a course
    page on the copy of test's data loaded in 1.40 s against legacy's 2.54 s, and Platform Services hasn't answered
    the booking. In its
    place, prod's window still needs:
    - Pass C for prod's page timings at least as good as legacy prod's;
    - the new stack within the memory condition (§11.1);
    - a watch on PHP-FPM's queue and slow responses in the first days.

    The full load test still runs once Platform Services books it.
- **Pass C: production-scale acceptance, once per target: test first, then prod (J3).**
  - **S16 gate first, before any of the target's data is loaded:** `access-diff.sh <target> 950003-dev` is clear, or
    each name it reports is confirmed or paused.
  - Build the target's isolated legacy fixture (above, `fixture.sh`) and prove the site works from its recovery package
    alone (S8): `build --apply` ends with the restart proof's checks, and `restart-proof.sh --apply` replaces one pod of
    each.
  - Load the target's database (through the local pipeline, with that target's conversion runtime) and its full referenced
    file set (prod about 3 GiB, test about 1.7 GiB) into the new dev stack running the **target's image**, with
    `outbound=off` and `externalEgress=off`.
  - Run §15 and compare page timings with the live environment.
  - Demonstrate the S12 combined restore from a **named recovery set** with `restore-paired.sh`: retrieve it
    independently, restore it **onto empty storage** at the manifest's enforced target, boot Moodle, and run
    `check-filedir` and login (V602, V603). Include:
    - an upload and a deletion just before and just after a nightly set's pause; confirm the restored site matches the
      database at the restore point, and that every file it references is present;
    - a synthetic **language customisation** and the **encryption canary**, both verified after the restore;
    - `secret/` and `lang/` taken only from the recovery set, never from the running source.

    Record the time taken and the complete-site recovery point (H1).
  - **Restore the target's largest real course `.mbz`** on the new stack and record its peak memory: legacy allows PHP
    2048M and course developers depend on that flow (self-review V1303).
  - **Legacy dev stays untouched (V1504).** Before the fixture is built, capture legacy dev
    (`LEGACY_TARGET=legacy state-capture.sh 950003-dev passc-<target>-legacy`).
    `legacy-unchanged.sh 950003-dev passc-<target>-legacy` must pass:
    - after the fixture is built;
    - after the fixture's handover;
    - after the return ends or is abandoned.
  - Run a full return (§14) **into the fixture's legacy pods** with `LEGACY_TARGET=fixture-<target>` at
    `return-guard.sh new` and at every step without a `RETURN_ID`. The captures, the version check and `render` are
    examples. Record the return's duration and storage use
    (RB07). The returned database never meets code other than its own (S7).
  - **Delete the copy (S16),** dated in the window log: release and every PVC, restore drill, fixture database and PVC.
    Pass C for prod doesn't start until test's copy is gone.
- **Soak: two nights, alongside Pass B and Pass C, not after them (K1).** A week of an idle dev site adds little, so what
  a week would show is triggered instead, and test's bail-out window is prod's soak with real use (§11 needs it closed).
  **The two nights are the first two 02:30 pauses after Pass C's load completes** (V1507): a Wednesday-evening load
  can't use Wednesday's 02:30. Its nights are Thursday and Friday, and 48 hours of metrics end after a Friday 17:00
  start, so test's window then moves to Monday. A load finished by Tuesday evening gives Wednesday and Thursday.
  - **every scheduled task run once** with `admin/cli/scheduled_task.php --execute=…`, guard on and no internet; `task_log`
    shows no failures and no outbound attempt;
  - a pgBackRest full, differential and incremental backup **triggered by hand**; the repository's peak use measured;
  - backup Jobs started by hand from the CronJob template until **8 or more sets** exist, so rotation is exercised
    (Pass B scenario 7);
  - **every alert fired once on purpose** (a failed backup, a killed pod, a filling volume) and received (Q14);
  - **two real 02:30 pauses** on the prod-sized Pass C stack, with durations recorded. Night 1 is the first run after the
    window's set; night 2 is the first ordinary run that links unchanged files from the previous night;
  - **48 hours of metrics:** no restarts, and flat memory in php, cron, Valkey and Postgres.

  The stack must be in its normal state at 02:30 on both nights; Pass B fences are scheduled around that.
- **Operator checklist:** a one-page checklist per window, kept beside this runbook, so a tired operator doesn't have to
  reconcile §11, §13 and §14. It names exactly what runs (V1508, review answer 6):
  - the `build-exact` run, its commit, its four digests and its scan counts;
  - the `deploy-950003` run and its commit, which must be the commit whose scripts and chart were tested;
  - the captures, the legacy target and every command, with its verification and the latest-abort time.

**Exit gate, as the owner split it (2026-11-30, V1507).** Window 1 and run 2 found and repaired defects, so they are
not two clean runs of the whole matrix above. Each exercise counts for what it actually proved:
- **Before test's window:**
  - Pass B's forward path and ordinary return;
  - Set A's drills;
  - Pass C for test, including its full return into the fixture, its S12 restore and its two soak nights;
  - durations the owner accepts;
  - sign-off.
- **Before prod's window:**
  - all of the above for prod (its own Pass C);
  - the deferred drills (abandonment, backup pause, cache and session faults, Pass B-HA);
  - the load test (owner, 2026-11-30).

Test's window therefore isn't a guarantee of a lossless return along the paths not yet rehearsed: abandonment with legacy
PHP or Galera down, and backup-pause or cache faults.

| Exercise | Status | Evidence | Needed before |
|---|---|---|---|
| Forward cutover to CP3, the commit point, live use | Done | Pass B window 1 and run 2 (2026-11-26/27) | test |
| An ordinary full return to legacy | Passed with v1.6's tools | Run 2, on v1.5's tools. V1501, V1503 and V1504 then rewrote its paths. They were re-proved locally (219 checks) and on Galera (drill 4). The whole path then passed in Pass C's return into test's fixture (2026-12-02, §0.14) | test |
| CP1 rollback | Passed | Set A drill 1, 2026-11-30 | test |
| CP2 no-go with new php at 0, Postgres shut down and a failed Helm rollout, then the rollback | Passed: legacy open 19 s after the rollback | Set A drills 2 and 3 | test |
| An import interrupted halfway, recovered with `--abort` | Passed | Set A drill 4, 2026-12-01. Interrupted at 250 of 511 tables; the guarded drop replicated to all 5 nodes; frozen `moodle` matched 511 of 511 tables | test |
| Out-of-scope SQL denied to the import account | Passed: 16 of 16 as expected, 14 of them refusals | Set A drill 5 | test |
| Pass B's copy discarded | Done: 17 GiB freed | Set A step 6 | n/a |
| Pass C for test: fixture, full return, S12 restore, largest `.mbz`, timings | Passed | Set B steps 1 to 6, 2026-12-01 to 03: the S12 restore at scale onto empty storage passed on 2026-12-03 (§0.14) | test |
| Two soak nights (K1) | Passed | Pass C's first two 02:30 pauses: night 1 a 94 s pause (the first set), night 2 a 9 s pause (no new files), both published (§0.14) | test |
| The soak's extras | Partly done: one alert fired on purpose and received; a pgBackRest full by hand; every scheduled task once (one expected outbound failure) | Set B step 7, 2026-12-03 (§0.14). The 48 hours of metrics are read in the console; rotation to 8 sets is with the backup-pause drills | test, rest prod |
| **Test's window** | **Committed 2026-12-03 at 22:35Z** | [test-window-2026-12-03.md](test-window-2026-12-03.md) | n/a |
| Abandoned-return scenarios (V504, V601–V605): legacy PHP down, Galera unreachable, a long request, ELM | **No longer applies:** legacy was deleted on 2026-12-16, so there is no return to abandon (deferred past prod's window, owner, 2026-12-08) | Needs a return and a broken legacy at once. The return itself passed twice on real data; the required tier of abandoning is infrastructure only. Exposure: ELM reconciliation done live | prod |
| Backup-pause edge cases (V801–V804), rotation and capacity | **Deferred** to January's PostgreSQL 17 and Moodle 5.3 rehearsal, on a fresh copy of prod (owner, 2026-12-21; first deferred to prod's bail-out window, 2026-12-08) | Test's real nights cover the normal path; on 2026-12-08 a real unmet gate behaved as designed (site reopened, nothing published, previous set kept, alert). Test rotates first, about 11 December | prod |
| Valkey and session faults under traffic (V1301, V1304, V1506) | **Deferred** to January's PostgreSQL 17 and Moodle 5.3 rehearsal, on a fresh copy of prod (owner, 2026-12-21; first deferred to prod's bail-out window, 2026-12-08) | Sessions are in Postgres and Valkey is cache only (V1201); staleness proven locally on the exact build. Exposure: stale reads until a purge (§13.5) | prod |
| Pass B-HA (failover, evictions) and the load test | **Open, with no date yet:** Pass B-HA was deferred past prod's window (owner, 2026-12-08). The load test was waived (2026-12-06) | Platform Services' slot. A one-instance copy recovered unaided in 17 s from a replaced pod, and its S12 restore crossed the timeline switch (2026-12-07); prod runs 3 instances | prod |

**Set A's notes (2026-11-30 to 12-01)**, for every later window:
- **Drain before E2.** In drill 1, cron went to 0 before the drain finished, and one scheduled task was killed; Moodle
  cleared it on the next cron. The drain is checked in SQL: no scheduled task running and no ad hoc task started, within
  15 minutes.
- **After a database-only reset:**
  - a CP2 retry needs `allow_host_change=true` (V1008), because the release kept run 2's public host;
  - the new moodledata's `climaintenance.html` must be cleared too. Run 2's was still there and kept even admins out.
- **Delete the `rp-*` Jobs before `helm uninstall`.** A completed Job's pod held the moodledata PVC in Terminating, and
  Helm's `--wait` timed out.
- **Large ConfigMaps** (the copy Job's hash list, up to about 480 KB): make them with `oc create` and change them with
  `oc replace`, never `oc apply`. Apply copies the whole object into an annotation capped at 256 KiB.
- **Drill 4:**
  - the interrupted import's database session in the Galera pod ended within about 25 s and added no tables. The
    abort's wait (up to 120 s) covers it;
  - the journal didn't record the interruption. Fixed in V1504.
- **Drill 5:** four statements named `moodle.mdl_config`, a table that doesn't exist because legacy's tables have no
  prefix. MariaDB checks privileges first, so the refusal (1142) still proves there was no privilege; with one, the
  answer would have been 1146. Next time, name `moodle.config`.
- **The OpenShift login expired mid-evening.**
  - The owner logged in again in their own terminal; a token is never pasted into a chat.
  - A capture that failed on the expiry left a partial folder that blocked the retry. Fixed in V1504.

## 10. Phase 3: 950003-test (production-grade)

*Done 2026-12-03:* test's window committed at 22:35Z
([test-window-2026-12-03.md](test-window-2026-12-03.md)). Its bail-out window closed after Tuesday 8 December, legacy
test was deleted on 2026-12-16 (§12), and test moved to prod's build with Moodle 4.5.17 on 2026-12-17. What changed
from the plan below:
- E7 ran at the start of test's window, and prod's E7 moved into prod's window (E7);
- the new stack was deployed during the window's staging, not some days before, and the pre-copy was skipped: the
  window's own file copy took about 1.5 minutes.

- **Before:**
  - tell the course developers about the window and the freeze on site-level administration (Q20); they already know
    automated course backups haven't run since May (Q21); and that the new site shows a maintenance page for about a
    minute at 02:30 each night while its backup runs (J1);
  - agree the window: from 17:00 Pacific, running overnight if needed; the site must be back by business hours (K2);
  - **E7 on test** (G1), at the start of test's window (E7; until 2026-12-03 this said test and prod, the same week);
  - take fresh verified backups of the database **and** moodledata: our own, checked by content (S6, V1505);
  - build the test recovery package (S8), and pass Pass C for test (J3);
  - provision and verify test's static fence page (S13; test has none as of 2026-11-25);
  - confirm the quota (test fits).
- **E4 in test:** scale test's pod-health-monitor to 0 before the new stack is installed.
- **Some days before:** deploy the new stack beside legacy with the **test image (`.03`)**, `install=false`, `outbound=off`
  and `cron=off`. Pre-copy the referenced files with the copy Job; that is safe while legacy is live, because filedir is
  append-only.
- **The window:** follow §13, starting with `state-capture.sh` (test may be in web maintenance; S14). SSO only works on the
  public hostname, so it is checked at CP3.
- **Bail-out window: 3 business days (D2).** Legacy test stays frozen and running, with cron at 0. Course developers work on
  the new stack, and site-level administration is frozen (Q20).
- **Prove the course flow:** a course backed up from the new test must restore into legacy prod.
- **Build alignment:** test moves to prod's build (`.04`) in its own window, only after **both** bail-out windows have closed.
  *Done another way on 2026-12-17: test and prod each moved to the same 4.5.17 build in their own window.*

**Exit gate:** sign-off from the owner and the course developers, and the bail-out window closed.

## 11. Phase 4: 950003-prod

### 11.1 Before the window
- **D1 temporary quota: approved and applied 2026-11-30.** Prod has 7 cores and 144 GiB of storage until decommission
  ([request](quota-request-950003-prod-temporary.md)), with three Postgres instances and no restore drill in prod (G3).
  Memory stays at 32 GiB of requests.
  - **Returned on 2026-12-23** (§12 step 7): prod is back to 4 cores and 96 GiB.
  - **Platform Services' condition:** legacy and the new stack together must actually use no more than 32 GiB of
    memory during the overlap.
  - With legacy cron at 0, legacy prod uses about 17 GiB, so the new stack has about 13 GiB. That's a pass figure in
    Pass C for prod. Test's new stack used 1.0 GiB idle (2026-12-06).
- **ELM contact (Q19):** the owner. Before the window, confirm with ELM how received completions can be checked.
- **Tell the admins** that site-level administration is frozen for the bail-out window (Q20).
- **Tell learners** and agree the window (from 17:00 Pacific, K2), including the nightly backup pause at 02:30 (J1).
- **E4 in prod:** scale prod's pod-health-monitor to 0 before the new stack is installed.
- **E7 in prod at the start of prod's window** (owner, 2026-12-03), before the freeze, as in test's window: our own backup
  of prod verified by content first, then E7's steps and checks. The recovery package (S8) is built after E7.
- **`build-exact` for prod at `9f80c6f` or later.** Earlier ops images misread the backup volume's free space, so every
  nightly moodledata backup would fail (test's window, 2026-12-03).
- **The cron heartbeat fix in the chart** (`cron.maxTickSeconds`, `cef4ea2` or later). Without it, a cron run longer
  than about 12 minutes is killed mid-task (test's bail-out night 1, 2026-12-04, §0.14). Proven in dev and live in test
  since 2026-12-04; prod takes it with its own deploy.
- **The backup settings in the chart** (`542e48a` or later: block incremental, `wal_compression`), and **a full backup
  by hand right after prod's install**, so block incremental starts at once (§0.14, 2026-12-06). Live in test since
  2026-12-06. The ops image needs the repository space check in `backup-integrity.sh` (2026-12-06) or later.
- Build the prod recovery package (S8), and pass Pass C for prod (J3).
- **No formal load test before prod's window** (owner, 2026-12-06; §9 "Performance acceptance" for what replaces it).
  Prod's temporary quota (D1) is in place.
- **The ops image with the backup gate fix (`efc52fc`) or later.** Earlier images can't publish a nightly set once the
  WAL list passes 128 KiB, about 4 days after install (§0.14, 2026-12-08). Prod takes the ops digest test runs.
- **The deferred drills (owner, 2026-12-08):** none runs before prod's window. The backup-pause and Valkey drills run on
  prod's copy in dev during prod's bail-out window; abandonment and Pass B-HA wait (§9).
- Provision and verify prod's static fence page (S13; scaled to 0 as of 2026-11-25).
- Deploy the new stack in its smallest shape with the **prod image (`.04`)**, `install=false`, `outbound=off`, `cron=off`.
  Pre-copy the referenced files.
- Recompute the quota with admitted requests at T−1d.

### 11.2 Capacity in the window (rehearsed in dev Pass B)
- **Forward:** at the freeze, legacy cron goes to 0 (E2). **Nothing else in legacy is scaled** (D1). Then the new stack is
  scaled to the prod shape within the temporary quota; wait until every pod is ready.
- **Reverse:** §13.4. Legacy dependencies are still running, so there is no cold start.

### 11.3 Window and bail-out
- **Window:** follow §13.
- **Bail-out window: 5 business days (D2).** Legacy stays frozen and running; site-level administration is frozen (Q20).
- **Backups (S12)** are working, as a named recovery set, before reopening.
- **Prod's window ran on 2026-12-09** and committed at 16:29 PT ([prod-window-2026-12-09.md](prod-window-2026-12-09.md)).
  Its bail-out window was due to close after Wednesday 16 December. **It closed on Tuesday 15 December at 10:13 PT**, a
  day early, by the owner's decision, after that day's clean §13.5 checks:
  - every backup Job had succeeded, and the nightly set was published;
  - there were no new errors;
  - the reverse precheck found no collisions;
  - legacy was still frozen at the cutover point.

  The daily reverse precheck and the RB07 capacity watch ended with the window. Site-level administration is no longer
  frozen (Q20).
- **Legacy prod was deleted on 2026-12-16** (§12; §0.14).

## 12. Phase 5: decommission (per environment, dev first, after its bail-out window and sign-off)

**Status, 2026-12-23:** steps 1 to 4 are done in all three namespaces (dev on 2026-12-15, test and prod on
2026-12-16; the record is in §0.14). Steps 5 to 10 are open, each with its own approval.

1. Confirm that the pre-cutover dumps, the referenced-file copies and the recovery package are archived and readable.
   *Done 2026-12-15.*
2. **Archive the unreferenced files** (O1) from legacy moodledata into the private archive, with a checksum list.
   *Done 2026-12-15: test 1.56 GiB and prod 5.84 GiB, verified file by file. Dev's weren't archived (nobody's data).*
3. Scale the remaining legacy workloads to 0, Galera last, and wait an agreed number of days. *Done 2026-12-15; one
   night at 0, then checks.*
4. Delete the legacy objects **by name from a reviewed list**, never by label or `--all`. PVCs go last. *Done: dev
   2026-12-15, test and prod 2026-12-16. Kept: the fence page (psa-moodle's own), and the objects listed in each
   namespace's `not-deleted` list.*
5. Adopt the public Routes into the chart, and remove the chart's temporary Route. *Open: test's and prod's temporary
   Routes (`psa-moodle`) are still there.*
6. Review the namespace-wide NetworkPolicies (§5.8). *Open: `allow-all-internal`, `allow-from-openshift-ingress` and
   `deny-by-default` in test and prod.*
   - **First:** `deploy-950003`'s version-check pod (`oc run`) carries no psa-moodle labels. It reaches Postgres only
     through `allow-all-internal`, so label it or add a rule before that policy goes
     (moodle-security-update-4.5.17.md §3).
7. Return the temporary quota. Archive the moodle-nginx workflows and mark the repository read-only.
   - *Quota returned 2026-12-23.* The decrease was submitted in the Product Registry at about 16:05 PT,
     auto-approved, and applied by 16:07 PT. Prod is back to 4 cores, 32 GiB and 96 GiB. The per-class storage limits
     dropped to match: `netapp-file-backup` 48, `netapp-block-standard` 96, `netapp-file-standard` 96. Use was
     unchanged (2.25 cores, 8.5 GiB, 39 GiB), and no pod restarted.
     ([How](quota-request-950003-prod-temporary.md#returning-the-temporary-quota).)
   - *moodle-nginx open.* Its deploy workflow has been disabled since test's window (E4), and `scheduled-rebuild.yml`
     since 2026-11-18.
8. Retire a58ce1 (including the learningcurator leftovers) and release ad4087. a58ce1-dev's psa-moodle objects have no Helm
   release records any more, so delete them by name.
   - *ad4087: released by the owner* (recorded 2026-12-23). psa-moodle never ran there.
   - *a58ce1: kept for now* (owner, 2026-12-23), for experiments expected shortly. Its psa-moodle PoC was deleted on
     2026-12-08, so all four namespaces have 0 pods and 0 PVCs; left are two Ingresses in test, and pull secrets in dev
     and tools. It is retired in the Product Registry once it's no longer needed.
9. **Before deleting `ops/replatform/` (V806),** restore a recovery set in dev using only `scripts/ops/` and the released
   images. The backup and restore tooling stays. *Open.*
10. Update `README.md`, `CLAUDE.md` and this runbook. *This runbook: 2026-12-23. `README.md` and `CLAUDE.md`: open.*

**Also open after the decommission:**
- **Test's third Postgres instance (G3).** Test ran two during its parallel run so that it needed no quota request.
  The third instance fits test's own quota (about +0.4 cores and +2 GiB). It is a deploy to test, with its own approval.
- **The `not-deleted` lists** (people's and old CI RoleBindings, old pull secrets): the owner decides what goes.
  They are in the private decommission folder.

**Last of all, once prod's cutover has succeeded and a week has passed (owner, 2026-12-02): compress Moodle's pages in
nginx.** *Eligible since 2026-12-16; not started.*
- **Finding:** Pass C for test found that pages are sent uncompressed on both stacks:
  - course 49's page is 1.09 MB of HTML;
  - the login page shrinks from 31 KB to 9 KB with gzip.
- **Why:** Moodle compresses only its own CSS, JavaScript and SVG and leaves pages to the web server, but
  `config/nginx/` has no `gzip` settings.
- **Before turning it on:** check the BREACH exposure, because pages carry the session key and some show user input.
- **Rollout:** a web-image change, built, scanned and deployed like any patch, dev and test before prod.

## 13. The cutover window (used in dev Pass B, test and prod)

The timings are placeholders until Phase 1 measures them. Every step is approved in advance as a set, and each checkpoint
(CP) is an explicit go/no-go call by the owner. Throughout, until §13.3: **new cron is 0, the outbound guard is on.**

### 13.1 Freeze legacy (R3)
| T | Step | Verify | Undo |
|---|---|---|---|
| T−7d | New stack deployed (`install=false`, `outbound=off`, `cron=off`, temporary host **restricted from creation**, S15); the restriction verified from a non-reviewer address before any data is loaded; referenced files pre-copied | Collision check clean; legacy unchanged; non-reviewer refused | `helm uninstall` and delete its PVCs |
| T−1d | Backups verified; recovery package current; comms sent; quota recomputed; laptop on power and wired, sleep disabled | n/a | n/a |
| T0 | **`state-capture.sh precutover`** (S14); note the latest-abort time | Saved privately | n/a |
| T0 | **E1:** `php admin/cli/maintenance.php --enable` in one legacy php pod | Public URLs return the maintenance page to anonymous users **and** an admin session; a web-service call is refused | `state-restore.sh precutover` |
| T0 | **Drain:** wait for running scheduled and ad hoc tasks to finish | No cron or ad hoc PHP processes; no `task_adhoc` rows with a `timestarted`; limit 15 minutes, then the stop rule | n/a |
| T+? | **E2:** scale legacy cron to 0 | Pod gone | Scale to the captured count |
| T+? | **Quiescence:** Galera `wsrep_last_committed` unchanged for 5 minutes; no client connections except ours | Both hold | Find the writer before continuing |
| T+? | Final `mariadb-dump --single-transaction`, verified for footer, table count, checksum and live row counts | As in the mojibake run's `dump.sh` | n/a (read-only) |
| T+? | Final referenced-files delta (list regenerated from the final dump) and durable dataroot items | `rsync` exit 0 | Delete the Job |
| T+? | Local pipeline: restore, schema check, drop extras and trigger in the copy, version check, `tool_dbtransfer`, `compare-content.sh` | Only expected differences | n/a (local) |
| **CP1** | **Go/no-go: is the data correct?** | | No-go: §13.4. **No data lost.** |

### 13.2 Load, check, switch (R7, R8)
| T | Step | Verify | Undo |
|---|---|---|---|
| T+? | `deploy-950003` profile `bootstrap` (fenced: Postgres, volumes, Secrets and the backup role; no application), at the target shape within quota (§11.2) | Primary ready; quota not exceeded | §13.4 |
| T+? | `pg_restore` into the new primary, then `scripts/ops/backup-role-grants.sql` (grants SELECT on `mdl_files` to `moodle-backup` and checks the role has nothing broader) (the nightly backup's role, C8); `compare-content.sh` against the frozen source; `check-filedir` | Only expected differences | Drop and recreate the new database; then §13.4 |
| T+? | **Known gaps for the nightly backup:** `oc create configmap psa-moodle-known-gaps --from-file=known-gaps.txt=<the freeze's known-missing list>` (hashes only, from the private run folder; never in git). The profiles name it (`backup.moodledata.knownGapsConfigMap`) | The ConfigMap holds the same count as the freeze's list. Without it every backup alerts on every legacy gap (Pass B run 2: 1,399); the backup still runs and says the list is missing | Delete the ConfigMap |
| T+? | `deploy-950003` profile `precommit`, `site_host=temporary`. Site in **web** maintenance (a dump taken after E1 already carries `maintenance_enabled = 'cli mode'`, which Moodle treats as web maintenance; §13.3's `--disable` clears it); **clear sessions** (`DELETE FROM mdl_sessions`: the copied rows are legacy's, and no copied session may be used, V1203); purge caches; rebuild the search index; `check-outbound-guard.php`; `encryption-canary.php create` (V1012; after `compare-content`, so the canary is not a difference) | No pending upgrade; no sessions; guard values correct; `configure-cache.php --check` passes (§0.11); canary decrypts | n/a |
| T+? | Re-verify the temporary Route's restriction (in place since creation, S15); checks by named reviewers through it, with wwwroot on the temporary host | Every response carries `X-PSA-Stack: psa-moodle`; other addresses are refused; a non-reviewer admin is refused | n/a |
| **CP2** | **Go/no-go: does the new site work for admins?** | | §13.4 |
| T+? | Generate exact Route undo patches from the captured YAML. `deploy-950003` profile **`review`**, `site_host=public`: wwwroot = public hostname, still maintenance, cron 0, guard on, and php may reach HTTPS for SSO's token exchange (V1204). SMTP stays blocked | Pods ready; the workflow's review checks pass (HTTPS policy present, app SMTP policy absent, cron 0) | `helm rollback` |
| T+? | `restrict-routes.sh` on **both** prod Routes (S15), then **E3:** patch them: `spec.to.name` → `psa-moodle-web`, `spec.port.targetPort` → `http`, timeout annotation `900s`. Certificates untouched | Reviewer addresses get `X-PSA-Stack: psa-moodle`; other addresses are refused; the custom certificate is still served | Undo patches (Routes first), `unrestrict-routes.sh`, then `helm rollback` |
| T+? | Reviewer checks through both public hostnames, including **SSO login**; §15 spot checks with **synthetic** records only; `reviewer-write-check.sql` finds nobody else. While the guard is on, a non-reviewer's SSO sign-in ends at Moodle's 503 maintenance page; the completed round trip is the evidence (prod's window). **The SSO check itself shows up** (test's window): the SSO account's sign-in logs a `\core\event\user_updated` with acting user 0 in the same second as its `user_loggedin` (the profile refresh from the identity provider). Accept exactly that pair, for the account that did the SSO check; anything else is a write | SSO login completes; `check-outbound-guard.php --expect=on` still passes (no email, ELM, web services or GitHub) | |
| **CP3** | **Go/no-go: open the site?** | | Routes back, then §13.4. **No data lost.** |

### 13.3 The commit point (S11, S12, RB11)
| T | Step | Verify |
|---|---|---|
| T+? | **S12 recovery set:** named pgBackRest backup after the restore, plus the matching moodledata archive and checksums; artifacts read back; the off-site copy written to the owner's encrypted disk and checked against the checksums (Q11). The moodledata backup run by hand pauses every request behind its own "Nightly backup in progress" page, in place of the maintenance page (prod's window: 122 s for 3 GiB); tell the owner first. **Copy off-site with `offsite-copy.sh`**, in chunks of tens of MiB. Each chunk is checked against a source manifest read separately in the pod: every file's SHA-256, with a trailer that catches a short manifest. `REQUIRED` names the set's artifacts (the database backup, the inventories, `lang/`, `secret/`), and a missing artifact fails the copy however valid the tar is (V1502). In Pass B run 2, two single streams of about 130 MiB arrived short with exit status 0. **Order (test's window):** run the moodledata backup Job first, and only then create the read-only reader pod for the set's copy, then delete it before the next 02:30 run. The backup volume is ReadWriteOnce, so a reader that holds it blocks the Job (Multi-Attach). Run the copy under bash; build the chunk list in bash, not zsh. The pgBackRest repository is copied from the repository host's `pgbackrest` container (no `find` there; `offsite-copy.sh` lists with `tar` instead) | Each item recorded in the window log; `offsite-copy.sh` exits 0; the reader pod deleted |
| T+? | **Record the commit point** in the window log: time, the exact command about to run, and the **ELM baseline** (the latest `local_psaelmsync` log id and time on the new site). From the next step on, going back means §14 | Logged before continuing |
| T+? | `helm upgrade` with `outbound=on` and `cron=on` (this also renders the SMTP egress policy, C9). **This is the commit point, even if the rollout fails part-way** | `check-outbound-guard.php` shows real values; a cron run succeeds |
| T+? | `unrestrict-routes.sh` on both prod Routes; `php admin/cli/maintenance.php --disable` on the new site; announce | Learners and authors can log in; a test email arrives (prod doesn't divert mail: send it to the operator's own account, its address checked read-only first; prod's window); the first real ELM completion appears in the plugin's log |

### 13.4 Reverse sequence (any rollback before the commit point)
1. **Writer fence (S13),** or a full shutdown if the new database isn't needed:
   - if the Routes were switched, apply the saved undo patches first, or point the Routes at the fence target;
   - run `writer-fence.sh`: the fenced profile, then `verify-fenced.sh`. It uses no SQL, so this works with the new Postgres
     down (V502);
   - run `full-shutdown.sh` as well, if wanted.

   Use `maintenance.php --enable` on the new site only if it responds. Verify that no hostname returns `X-PSA-Stack`.
2. **Legacy dependencies are already running (D1).** Confirm Sentinel reports a master and quorum, redis-proxy is ready,
   and legacy php and web are ready.
3. **Validate legacy before anyone else returns (RB02).** Keep legacy in CLI maintenance behind the fence. If admin checks
   are needed:
   - restrict the public Routes to the reviewers (S15) and point them at legacy;
   - move legacy to web maintenance **behind that restriction** (S14).

   SSO works because these are the registered hostnames.
4. **Separate approval: `RESTORE_SCOPE=all state-restore.sh <ns> precutover psa-moodle --apply` (S14).** Name the release
   (`psa-moodle`): without it the script would also patch the new stack's own Deployments, which Helm and the fence own
   (Pass B window 1). Dry-run first. It restores, exactly as captured and without the restriction:
   - maintenance mode (prod: off; test: whatever was recorded, possibly web maintenance);
   - cron replicas;
   - both Routes.
5. The health monitor stays at 0 until the owner decides whether the replatform continues (E4 restoration condition).
6. Afterwards, if wanted, release the new stack with `helm uninstall` (its PVCs are kept until the owner decides).

### 13.5 Running the new site through its bail-out window (V1506, review answer 3)
**Every night, weekends included** (don't wait for the three- and five-day pair-age alerts to find a missed first
backup):
- the backup pause ran within its limits and published a usable set;
- the backup space and the newest set's age;
- new errors in the PHP and cron logs;
- the daily `reverse-precheck.sh` (§14.0).

Record each check in the window log.

**A failed backup or check Job alerts twice:** our email and the platform's `KubeJobFailed`. The platform's keeps
firing until the Job is deleted. Save its log to the window's folder, then delete it (its own approved change in test
and prod).

**After Valkey was unreachable but kept its data: purge the caches.**
- A Valkey that stops answering is restarted by its liveness probe and comes back **empty**, so it can't serve anything
  stale (V1302).
- The case that needs action is php losing Valkey while Valkey keeps running with its data: a network, DNS or
  NetworkPolicy fault, or a Service with no endpoints. Moodle then works through its dummy store, so a change made
  meanwhile invalidates nothing in Valkey. Once php reconnects, Valkey can serve those stale entries.
- Moodle logs nothing by default: `cachestore_redis` reports the failure through `debugging()`, which production
  doesn't log.

So treat it as that case if **all** of these hold:
1. the Valkey pod did **not** restart through the incident: same pod, same restart count, and `valkey-cli INFO server`
   uptime spans it;
2. php may have been cut off from it, shown by any of these:
   - pages about a second slower than usual (Moodle's connection timeout) or the friendly error page;
   - a network, DNS, NetworkPolicy, Service or node incident (including Platform Services' notices);
   - a change to the policies or Services around php or Valkey.

Then, before calling the incident closed:
- run `php admin/cli/purge_caches.php` in a php pod. It empties every Moodle cache, Valkey's included. If PHP can't run,
  use `valkey-cli FLUSHALL` in the Valkey pod instead;
- record it in the window log.

When unsure, purge. It costs a cold cache, slower pages for a minute or two, and never data: sessions are in Postgres
(v1.3). A Valkey restart needs no purge.

## 14. Return after the commit point (a second migration, D2)

This is **planned as its own change**: its own approval, window, checks and commit point. It is **not lossless by
guarantee.** ELM deliveries made by the new site cannot be undone, and records valid on Postgres may conflict with legacy's
unique keys (RB08). The frozen `moodle` database is never written. It is available during the bail-out window only: 3
business days for test, 5 for prod.

### 14.0 Decide and prepare
- Owner approval; window and latest-abort time agreed; the ELM contact engaged (Q19).
- Capacity:
  - every Galera PVC has at least twice the database size free;
  - legacy moodledata has free space for the new content hashes plus a stated reserve (RB07; monitor it throughout the
    bail-out window, and alert before the reserve is reached);
  - the temporary quota still holds (D1).
- The recovery package is current (S8); `state-capture.sh prereturn` has run (S14); `frozen-checksums.sql` has recorded
  the frozen `moodle`'s per-table checksums (V504).
- **Start the return** (V1501): `TARGET=<galera> return-guard.sh new <ns> prereturn <frozen-checksum file>`.
  - Where the namespace holds a Pass C fixture, give the legacy returned into: `LEGACY_TARGET=legacy` or
    `fixture-<target>`, for this command, the capture and the checksums. The return binds it, and later steps take it
    from `RETURN_ID` (V1504).
  - It refuses while another return into the same return database on that Galera is open, or while that database or
    its import account exists.
  - It binds the cluster, namespace, Galera, capture and checksum record (and, at the first import, the dump) to a new
    `RETURN_ID`, which every later step names. The switch and the clean-up take the capture from it.
  - Progress lives in that return's private folder, and on the database itself as its `COMMENT`:
    `loading` → `loaded` → `handover` → `live`.
- **`reverse-precheck.sh` reports no collisions** (RB08). It also runs **daily through the bail-out window**, so a
  collision is resolved per `unique-conflicts.md` before anyone needs a return, not during one. Proven locally on
  2026-11-25: two synthetic tags differing only by an accent made the reverse conversion stop with `Duplicate entry ...
  for key 'tag_tagnam_uix'`, and the precheck found exactly that collision beforehand.

### 14.1 Stop the new site's writers, keep its database (RB03, RB05, DR04)
1. Optionally, `maintenance.php --enable` on the new site, if it responds.
2. **`writer-fence.sh`** (S13, V501):
   - every Route that reaches the new stack goes to the fence target;
   - `helm upgrade` with the **fenced profile**: writers at 0, application CronJobs suspended, outbound off, so no later
     upgrade can bring a writer back;
   - `verify-fenced.sh`, with no SQL;
   - Postgres **stays up**.
3. **Database quiescence** (returns only, V502): `quiescence-pg.sql` shows only allowlisted management sessions. Write
   statistics are supporting evidence only. If it fails, or the database is unreachable, **stop the return**: either unfence
   the new site, or use the abort path.
   Re-run `verify-fenced.sh` just before the dump starts.
4. **ELM end-mark:** record the last `local_psaelmsync` log id and time, and the latest `course_completions.timecompleted`.
   The completions to reconcile lie between the §13.3 baseline and this mark (DR06).

### 14.2 Convert locally
1. `pg_dump -Fc` the new database (in the primary's `database` container); `DUMP=<file> local-pipeline.sh <env> load-pg`
   restores it into a fresh local Postgres, skipping what Crunchy adds and Moodle doesn't own (`pgaudit`,
   `pg_stat_statements`, the backup role's grants).
2. Run `tool_dbtransfer` into an empty local MariaDB 10.6.20 with prefix `''` (C14 runtime, exact code, S7).
   - **If it fails on a unique key (RB08):** stop. List the conflicts and resolve each one per `unique-conflicts.md`, with the
     owner deciding. Then run it again.
3. Run `compare-content.sh` between Postgres and MariaDB.
4. Run `mariadb-dump` **without `--databases`** and validate the result with `bailout-dump-check.sh` (RB13).
5. **`LEGACY_NS=<ns> local-pipeline.sh <env> reverse-version-check`:** legacy's *actual* code (its `version.php` files,
   read from a legacy php pod) against the returned `moodle_bailout`. Every version must match; nothing is allowed.
   - **A plugin in legacy's code but not in the returned data** means E7 isn't done on that legacy (Pass B run 2, dev:
     `local_githubsync`). Switched as it is, legacy would report an upgrade pending, send admins to the upgrade page, and
     cron would refuse to run. Either:
     - **finish E7 on legacy first** (its own approved change; already a gate for test and prod, §10), then re-run this
       check; or
     - **reinstate the plugin after the switch** (Pass B run 2, owner decision): `admin/cli/upgrade.php
       --non-interactive` on legacy installs only that plugin (core is already equal); copy the plugin's `config_plugins`
       values and its `task_scheduled` state from the frozen `moodle`; prove its settings (by SHA-256, never printed),
       task, capabilities and tables equal the frozen ones; `upgrade.php --is-pending` then reports nothing.

### 14.3 Load (E5)
1. `RETURN_ID=<id> bailout-import.sh <dump>` first runs the guard's fresh proof (V1501, `return-guard.sh`):
   - nothing committed or handed over;
   - no `moodle_bailout`, no import account, and no privilege that applies to the name;
   - nothing in the namespace names it;
   - legacy fenced and drained.

   It then creates `moodle_bailout`, tagged with this attempt in its `COMMENT`, and the `moodle_bailout_import` account,
   which has privileges on `moodle_bailout.*` only. The first import binds the return to its dump.
2. It loads the dump through that account, sets the tag to `loaded` and drops the account.
3. Compare with the local MariaDB: `TARGET=local:<container> RP_LOCAL_PASS_FILE=<its root password file>
   DB=moodle_bailout frozen-checksums.sh record`, then the same `compare` on Galera. Both are MariaDB 10.6.20, so
   `CHECKSUM TABLE ... EXTENDED` agrees table by table (Pass B run 2 and Pass C for test: 511 of 511). Check that the
   record says 511 tables before comparing: without the password file it stops and leaves an empty record.

**If anything fails:** `RETURN_ID=<id> bailout-import.sh --abort`. It drops `moodle_bailout` only when the guard proves
the database is this attempt's, was never handed over, and nothing uses it. It never decides from the name, maintenance
mode or an empty connection list alone. The frozen `moodle` is untouched. Then retry (a new attempt), abandon (below),
or stop.

### 14.4 Files and durable state (E5, RB07)
- Copy, add-only, the content hashes referenced in `moodle_bailout.files` that are absent from legacy
  (`return-files-job.yaml`: the new stack's volume read-only, `rsync --ignore-existing`, then `check-filedir`;
  `lang/` and `secret/` compared, never copied).
  - Render the Job with the return's target:
    `LEGACY_TARGET=<target> OPS_IMAGE=<digest> legacy-target.sh render return-files-job.yaml | oc apply -f -`.
  - It writes to the target's own volume: `moodle-data` for legacy, `fx-<target>-data` for a fixture (V1504).
  - `render` refuses any variable without a value.
- Handle durable dataroot items per `dataroot-inventory.md`. Changed `lang/` customisations are returned after review. The
  key in `secret/` is unchanged on both sides, because the new stack used the copied key.
- Run `check-filedir` against `moodle_bailout.files`.

### 14.5 Go/no-go 1: is the returned data verified?

### 14.6 Handover (E5, D3, DR01, DR02, DR05)
Run `bailout-switch.sh`, which:
1. grants `moodle@%` privileges on `moodle_bailout.*` and proves it can connect;
2. sets `DB_NAME=moodle_bailout` on php, on cron (still at 0) and on every other consumer in `db-consumers.md`;
3. proves every consumer's database: `which-db.php` in each php pod, and for cron (still at 0) its template plus a probe
   pod with the cron loop disabled (V506);
4. retargets legacy's database backup.

Legacy stays in CLI maintenance (`climaintenance.html` also keeps cron gated), and the public Routes stay on the fence target.
**Before step 1,** `RETURN_ID=<id> bailout-switch.sh` refuses anything but this return's latest import, tagged `loaded`.
With `--apply` it then tags it `handover` and records that, before anything is granted (V1501). From then on `--abort`
refuses it: only the clean-up below (which switches back and proves it first) or the commit (14.8) can follow.

**Undo:** `bailout-unswitch.sh` puts the frozen `moodle` back everywhere and restores the backup target. It stops on any
read or apply error and compares the result with the capture (V1503). It then restarts the backup and waits for every
consumer's rollout. It revokes the grant (if one exists) only after proving, fresh:
- php in every pod, with none left terminating;
- the cron probe;
- nothing in the namespace names `moodle_bailout`;
- the running backup's own target, read in its pod, doesn't name it.

The switch's backup retarget likewise needs exactly one target line. It reads the change back, then sees it inside the
restarted backup pod. Run again after stopping part-way, it finds the target already retargeted and carries on.

The switch and `bailout-unswitch.sh` both take the return's capture and legacy target from `RETURN_ID` (V1504). Run on
its own, the undo used to fall back to a capture named `prereturn` and to legacy's own names. `bailout-unswitch.sh` names
the release (`RELEASE`, default `psa-moodle`), so
the new stack's own objects are never touched. Their proofs (`which-db.sh`) wait out php pods still terminating, and fail
if one still is. They give the cron probe its script as `php -r` code, because `oc debug` passes no stdin to a command
(both broke the first switch in Pass B run 2).

### 14.7 Caches and validation (RB02)
Redis is already running (D1).
1. Clear the sessions table in the returned database, `moodle_bailout.sessions`. Legacy's tables have no prefix, so it
   isn't `mdl_sessions` (V1504). The new stack's sessions came back with the data (V1203). Moodle ends any
   session whose row is missing, so everyone signs in again, whatever legacy's Redis still holds. Legacy's Redis is
   never flushed as a shortcut. (Pass B's session-lifecycle test proves this on the return.)
2. `purge_caches.php` on legacy.
3. Restrict the public Routes to the reviewers (S15), point them at legacy, then move legacy from CLI to web maintenance
   behind that restriction (S14): `maintenance.php --enableold`, check `maintenance_enabled` is `1`, and only then remove
   `climaintenance.html` (§5.10). Not `--enable`: with the file present it does nothing, and removing the file opens legacy.
4. Validate through those restricted public Routes only, so SSO uses the registered hostnames (DR09). Check:
   - no pending upgrade, and versions equal;
   - records created on the new stack are present, files included;
   - the local admin login and SSO;
   - a controlled synthetic record gets a fresh ID.

Legacy has **no** outbound guard, so nobody triggers completions during these checks.

### 14.8 Go/no-go 2 and separate approval: reopen legacy
1. **Recovery set first (S12, DR05, V1505).** Take our own consistent dump of `moodle_bailout` while legacy is still in
   maintenance after the handover, and verify it by content (S6):
   - it loads into a local MariaDB, and its per-table checksums equal Galera's (`frozen-checksums.sh record` with
     `DB=moodle_bailout` on both sides);
   - legacy's moodledata has every hash that `moodle_bailout.files` references, with `secret/` and `lang/`;
   - everything is checksummed, and the off-site copy is on the owner's encrypted disk (`offsite-copy.sh` with
     `REQUIRED`, as §13.3).

   A run of the retargeted backup job doesn't count. Retargeting changed the database's name, not the job's defects.
2. **Record the commit first** (V1501): `RETURN_ID=<id> return-guard.sh commit`.
   - It needs a proven handover. It tags `moodle_bailout` `live`, so abort and clean-up refuse it from then on, even
     paused with nobody connected. Retiring it later is a separately planned change with its own backup.
   - `unrestrict-routes.sh` refuses to open legacy on `moodle_bailout` until the commit is recorded, so give it
     `RETURN_ID` and `TARGET`.

   Run `unrestrict-routes.sh`. Then set the Routes, maintenance mode and cron to the **`precutover`** capture's values: the
   state before the original cutover, not the frozen `prereturn` values. **`DB_NAME` stays `moodle_bailout` on every
   consumer, and the backup stays retargeted.** Only Routes, maintenance mode and cron come from `precutover`. Announce.

**This is the return's commit point.** After it, going back to the new stack is another migration.

**Backups while legacy runs on the returned database (V1505).** The frozen pre-cutover set can't protect anything
written after legacy reopens. Until the replatform is retried, or a repaired backup job is proven in dev:
- the operator takes the §14.8 checked set of `moodle_bailout` with its files **every day, weekends included**, and sends
  each set off-site;
- the retargeted job keeps running alongside, but isn't counted;
- a day without a verified set is an incident for the owner.

### 14.9 ELM reconciliation (RB11, V605)
**This follows every return attempt that fenced the new stack after the commit point, whether the return succeeded or was
abandoned.** With ELM (the owner is the contact, Q19), work through `elm-reconcile.md`. It compares ELM's records of what
it received with Moodle's completion records **and** the local log, over the window for that outcome:
- **successful return:** between the §13.3 baseline and the §14.1 end-mark;
- **abandoned return:** from the fence start minus the margin to the new site's resumption.

That includes requests interrupted between sending and logging (DR06). Nothing is re-sent unless ELM's records show it
wasn't received. Handle duplicates and gaps as agreed. Neither legacy nor the plugin replays anything automatically (the
plugin's `process_course_completion` task has an empty `execute()`). Record the outcome; after an abandonment this is
usually a short check with nothing to resolve.

### Abandon and resume (before 14.8, RB03, V504, V601)
The return can be abandoned at any point before 14.8, losing no work, because no writes were accepted anywhere after the
fence. Abandonment must work **even when legacy PHP or Galera is what failed**, so it never waits on either (H3).
**The order matters:**
1. **Fence legacy with infrastructure only** (`legacy-fence-infra.sh`): every Route that reaches legacy goes to the static
   fence page; legacy cron confirmed at 0 with 0 pods.
2. **`verify-legacy-fenced.sh`** (no PHP, no SQL) must pass: no Route reaches legacy (V704). This is the only legacy
   precondition for resuming. It stops new ingress; work legacy had already accepted is dealt with by cleanup step 5.1.
3. **Resume the new stack:** `writer-unfence.sh` (plus `full-start.sh` if a full shutdown ran): the normal profile,
   `outbound=on`, cron on. Then `RESTORE_SCOPE=routes state-restore.sh prereturn` for the Routes, which sends them back to the new stack, and
   `maintenance.php --disable` on the new site.
4. **ELM reconciliation for the fence interval** (§14.9, V605), even though the return was abandoned.
5. **Legacy cleanup, strictly in order** (`RETURN_ID=<id> legacy-cleanup.sh`, V702, V1501).
   - Progress is kept per return, never per namespace.
   - It refuses a committed return. On every run it also refuses a legacy that `verify-legacy-fenced.sh` doesn't prove
     fenced: a Route reaching legacy means it may be serving, and switching it back would put users on the frozen copy.
   - Each step needs the previous one to have succeeded:
   1. **maintenance and drain:** `maintenance.php --enable` on legacy (CLI maintenance), then wait until no legacy php
      request or Moodle CLI process is running;
   2. **switch back and prove it** (if 14.6 ran): `bailout-unswitch.sh`, then every consumer in `db-consumers.md` shown
      on `moodle` (`which-db.php` on each php pod, the cron probe, the backup target);
   3. **frozen checksums,** after the switch: every table of the frozen `moodle` matches the checksums recorded in §14.0;
   4. **remove the return's resources** (if 14.3 ran), only on the guard's fresh proof. Earlier runs' marks are never
      proof. It requires:
      - the database is this return's latest attempt and was never committed;
      - nothing in the namespace names it;
      - no connection on any node;
      - no privilege but the import account's;
      - the frozen checksums again, if step 3 ran in an earlier run.

      Then the import account and `moodle_bailout` are dropped, only if the database's tag is unchanged at that moment.

   If a step can't run (legacy PHP down, Galera unavailable, or the drain doesn't finish), **it and every later step
   wait.** Nothing is changed partially: legacy's `DB_NAME`, grant and backup target stay exactly as they were until step
   1 has succeeded. `pending-cleanup.md` records where cleanup stopped and why; re-run `legacy-cleanup.sh` once legacy PHP
   and Galera are available, and it resumes from that step. Steps that don't apply are recorded as skipped.

Legacy ends as it was during the bail-out window: frozen, cron at 0, and no Route reaching it. Until `pending-cleanup.md`
is empty it may lack CLI maintenance, may still name `moodle_bailout`, and its frozen database is unverified, so it is
**not reopened, not a return target and not the last resort** (H3). `moodle_bailout` is kept until step 4. If the frozen
checksums fail to match, stop and treat it as an incident before any further use of legacy.

### Last resort (owner only)
If the new site cannot resume and the return cannot complete:
- legacy goes back on the frozen `moodle` (`bailout-unswitch.sh` if needed), losing all work since reopening. This requires
  Galera available and `frozen-checksums.sql` matching (H3);
- the new stack's database, files and backups are kept for manual recovery;
- ELM is reconciled for every completion the new site sent (§14.9).

## 15. Acceptance checks (each environment)

- **Data, at CP1 and CP2 (frozen baselines, before any activity):**
  - `compare-content.sh` shows only the differences in `expected-differences.md`;
  - `check_database_schema` is clean, apart from the documented items;
  - `check-filedir` finds no missing files except the known ones (prod 3, test 9), and no SHA-1 mismatches;
  - the mojibake census over **text and binary-typed columns**, plus the stray-character check, matches §5.12;
  - the search index is rebuilt on the target and then passes the same census.
- **Which stack answered:** every check confirms the `X-PSA-Stack` header.
- **Outbound (V503):** `local_githubsync` is absent (no code, no tables, no settings), its former URLs return 404, and no
  request leaves for GitHub. `check-outbound-guard.php` shows the guarded values.
- **Reviewer-only access (S15):** other addresses are refused on every restricted Route; a non-reviewer admin from an
  allowed address is refused too (G2); and `reviewer-write-check.sql` finds no writes by anyone outside the reviewer list
  before the commit point.
- **After a return (DR05, V506, V1505):**
  - every consumer in `db-consumers.md` reports `moodle_bailout`, cron through its probe;
  - legacy's scheduled backup targets `moodle_bailout`, but the recovery evidence is our own checked sets (§14.8): the
    first one before legacy reopens, then one for every day since.
- **Login:** SSO ("BC Government Login") on the public hostnames and the local admin account.
- **Courses:** course pages, images and files; H5P (`mod_hvp` and core); lessons, books and quizzes, including an attempt;
  grades; search; reports, including `report_allbackups`; document conversion (unoconv, Ghostscript).
- **Completion:** only on **synthetic** courses and users, with the guard on, and with the recorded cleanup applied afterwards
  (RB11).
- **Course flow:** back up a course (`.mbz`) and restore it across environments.
- **Before opening (S12):** a named recovery set with its manifest (database target, file set, `secret/` and `lang/`,
  configuration), artifacts read back, checksums, off-site retrieval evidence, scheduled backups with alerts, and the
  paired restore onto empty storage demonstrated in dev (language customisation and encryption canary verified), with its
  duration.
- **After opening:**
  - a test email is delivered (C9);
  - the first real ELM completion POST succeeds, and ELM confirms receipt (Q3, Q19);
  - `task_log` shows tasks succeeding, and ad hoc tasks drain;
  - no new errors in the PHP and cron logs.

  There is **no** row-count comparison after opening.
- **Platform:** the integrity CronJob passes; alerts reach the recipients (Q14); the PDBs and HPA behave as expected.
- **Cron (C3):** cron runs every minute: the last run is under two minutes old, and `task_log` shows the per-minute tasks.
- **Nightly backup (C8):** the first nights' pauses stay within their limits and publish a usable set.
- **Performance:** login and course-page response times no worse than legacy (prod login was about 130 ms on 2026-11-16).

## 16. Decision log and Phase 0 findings

| Date | Decision | By |
|---|---|---|
| 2026-11-17 | 950003-test is production-grade; dev is the only experiment target | Owner |
| 2026-11-17 | Replatform in place inside 950003 instead of ad4087 or a new project set | Owner |
| 2026-11-18 | Don't fix test's 51 mojibake values (courses that won't be used) | Owner |
| 2026-11-18 | Fix prod mojibake before migration (done 2026-11-18, including binary-typed columns; three explained exceptions accepted) | Owner |
| 2026-11-18 | GitHub sync is unused; disabled on copies; dropped from acceptance | Owner |
| 2026-11-18 | Accept review findings R1–R12 into v0.2 | Owner |
| 2026-11-18 | Freeze with CLI maintenance; never use the legacy maintenance wrapper | v0.2 |
| 2026-11-18 | Pin each environment's image to its legacy build; align test to prod only after both bail-out windows | v0.2 |
| 2026-11-18 | ~~Bail-out swaps databases with one `RENAME TABLE`~~ (superseded on 2026-11-23 by D3) | v0.2 |
| 2026-11-18 | Disable moodle-nginx `scheduled-rebuild.yml` (the weekly dev deploy). Done | Owner |
| 2026-11-18 | Test stays in web maintenance until the week of 2026-11-23 or its replatform; communicated and approved (extended on 2026-11-23: no deadline) | Owner |
| 2026-11-18 | Q18 deferred (done on 2026-11-23) | Owner |
| 2026-11-20 | psa-moodle web image on nginx 1.30.7 (`docker.io/nginx/nginx-unprivileged`, by digest); the a58ce1-dev PoC was patched by hand | Owner |
| 2026-11-23 | Accept second-review findings RB01–RB14 into v0.4 | Owner |
| 2026-11-23 | **D1** One temporary prod request for CPU and storage; legacy dependencies stay running through the bail-out window | Owner |
| 2026-11-23 | **D2** Firm rollback before the commit point; a second migration after it; bail-out windows of 3 (test) and 5 (prod) business days | Owner |
| 2026-11-23 | **D3** Return by switching legacy `config.php` to a verified `moodle_bailout`; no `RENAME TABLE` | Owner |
| 2026-11-23 | **O1** Copy referenced files only; archive the unreferenced set before decommission; investigate only on report | Owner |
| 2026-11-23 | **O2** ~~Leave GitHub sync's task in legacy~~ (superseded the same day by G1: uninstall) | Owner |
| 2026-11-23 | **O3** Test's automated course backups (failing since 2026-05-20): leave to the replatform; tell the developers | Owner |
| 2026-11-23 | **O4** Drop `trg_log_completion_criteria_delete` on the new stack | Owner |
| 2026-11-23 | **Q19** The owner is the ELM contact; **Q20** freeze site-level administration during bail-out windows; **Q21** course developers told about test's automated backups | Owner |
| 2026-11-23 | **Q18 done:** test's health monitor set to `MANUAL_MODE=true` (approved change; backups verified first) | Owner |
| 2026-11-23 | Test may stay in web maintenance with no deadline | Owner |
| 2026-11-23 | Accept third-review findings DR01–DR09 and both procedure points into v0.5 | Owner |
| 2026-11-23 | **The stored GitHub sync credential had long since expired** (DR03); copies also blank it | Owner |
| 2026-11-23 | **Q11** The off-site copy for S12 is the owner's copy on the encrypted laptop disk | Owner |
| 2026-11-23 | Accept fourth-review findings V501–V508 into v0.6 | Owner |
| 2026-11-23 | **G1** Uninstall `local_githubsync` from legacy test and prod (E7); the new image excludes it | Owner |
| 2026-11-23 | **G2** Routes restricted from creation; reviewer-only `siteadmins` in the pre-commit profile (default reviewer: the owner) | Owner |
| 2026-11-23 | **G3** Three Postgres instances in prod, two in test during its parallel run; no restore drill in prod or test during the parallel run; quota draft 4 → 7 cores, 96 → 144 GiB | Owner |
| 2026-11-23 | **G4** Moodledata backups as daily `rsync --link-dest` snapshots, 7 retained (mechanism revised on 2026-11-25 by J1 and J2; still nightly, 7 retained) | Owner |
| 2026-11-24 | Fifth review: Phase 1 preparation may start. Accept findings V601–V605 into v0.7 | Owner |
| 2026-11-24 | **V505 residual risk accepted:** a non-reviewer changing data during review is considered practically nonexistent; not a cutover blocker | Owner |
| 2026-11-24 | **H1** Complete-site recovery point: up to 24 hours if the moodledata volume is lost; minutes if only the database is lost | Owner |
| 2026-11-24 | **H2** Test's moodledata snapshot destination 5 GiB; test at about 93.1 of 96 GiB during its parallel run; prod quota request unchanged | Owner |
| 2026-11-24 | **H3** An abandoned return resumes the new site behind an infrastructure-only legacy fence; legacy isn't reopened or used as a fallback until pending cleanup and the frozen checksums complete | Owner |
| 2026-11-24 | Sixth review: continue Phase 1. Accept findings V701–V705 into v0.8. The v0.7 "T − 60 s" pairing is withdrawn; the moodledata backup job owns the trash and verifies coverage before publishing | Owner |
| 2026-11-25 | Seventh review: continue Phase 1. Accept findings V801–V806 into v0.9. v0.8's live-copy capture and job-owned trash are withdrawn | Owner |
| 2026-11-25 | **J1** Nightly backup pause (CLI maintenance and drain), about a minute at 02:30 Pacific, 10 minutes at most; past a limit, reopen, skip and alert | Owner |
| 2026-11-25 | **J2** The backup job never deletes live files; Moodle's stock trash cleanup stays on | Owner |
| 2026-11-25 | **J3** Rehearsal matrix: Pass B on legacy dev's 4.5.15 with a dev build; Pass C per target on an isolated fixture built from its recovery package | Owner |
| 2026-11-25 | **J4** A nightly pair is guaranteed only within pgBackRest's 8-day retention; alert at 3 days, escalate at 5 | Owner |
| 2026-11-25 | **K1** The dev soak is two nights, run alongside Pass B and Pass C, with weekly and rare events forced by hand instead of waited for; test's bail-out window serves as prod's soak with real use (replaces the one-week soak; for review in v1.0) | Owner |
| 2026-11-25 | **K2** (evidence in §5.13) During the migration weeks the site needs to be available only in business hours, and traffic after 16:00 is negligible. Cutover and return windows start at 17:00 Pacific and may run overnight; latest-abort times are set against the next business morning. J1's pause limits may be raised if Pass B's drains need it | Owner |
| 2026-11-25 | psa-moodle images on PHP 8.3.37 (security release) and nginx 1.30.8 (CVE-2026-132779), web pinned by digest; legacy 950003-dev, test and prod already patched by hand | Owner |
| 2026-11-25 | Near-daily patching: base images pinned by tag and digest; Dependabot PRs (PHP 8.3.x and nginx 1.30.x lines held); daily Trivy scan; the ops image uses upstream `kubectl` instead of `oc` (CRITICAL CVEs in the `oc` client) | Owner |
| 2026-11-25 | Dependabot PRs #9 (GitHub Actions majors) and #10 (Alpine 3.24 for the ops image) merged after local and CI checks | Owner |
| 2026-11-26 | Approved and done in legacy 950003-dev: restore the missing `redis-proxy` Service (identical to test's) and restart the proxy; then the recovery-package restart proof (`restart-proof.sh --apply`), which passed | Owner |
| 2026-11-26 | v1.0 written: Phase 1's implementation reported for the eighth review (§0.8) | Owner |
| 2026-11-26 | Eighth review (Codex): do not execute v1.0; correct isolation, bootstrap and capacity, then a narrow empty dev Pass A. Accept V1001–V1014 and the backup-alert correction into v1.1 | Owner |
| 2026-11-26 | Legacy dev's backup PVCs: keep the three in use (its own nightly backups); the two unmounted ones (`db-backup-data`, `db-backup-verification`) inspected read-only and deleted, 6 GiB freed | Owner |
| 2026-11-26 | 950003 image home: Artifactory `m950-learning/psa-moodle` (legacy's project; its pull secret is in all three namespaces); every 950003 image by digest, ops included; Valkey 7.2.16 through the same project | Owner |
| 2026-11-26 | php-fpm metrics sidecar off in 950003: its only image is unmaintained and carries CRITICAL CVEs | Owner |
| 2026-11-26 | Pass A setup approved and done: Artifactory credentials copied from the platform-managed account into the repository secrets; `psa-moodle-deployer` (admin in `950003-dev` only) and its token; GitHub environment `950003-dev` with the owner as required reviewer | Owner |
| 2026-11-30 | **Drill split.** Before test's window: Set A (the CP1 and CP2 rollbacks, new PHP and Postgres unavailable, a failed Helm rollout, an interrupted import, out-of-scope SQL). Before prod's window: the abandonment, backup-pause, cache and session, and HA drills. Recorded with the evidence matrix in §9 (V1507) | Owner |
| 2026-11-30 | The load test gates **prod's** window, not Pass C or test's window: Platform Services is backlogged (prod quota request of 2026-11-25 still waiting) and test's users are a handful of course developers. One email the same day chases the quota and books the test | Owner |
| 2026-12-03 | Test's window brought forward to Thursday 3 December, from the late morning Pacific; test's pre-copy skipped (the window's copy takes about 1.5 minutes) | Owner |
| 2026-12-03 | **Prod's E7 moves into prod's own window** (no prod downtime on 3 December). Test and prod differ by `local_githubsync` until then, which doesn't affect `.mbz` courses (the plugin has no backup or restore code) | Owner |
| 2026-12-03 | Test's window: CP1, CP2 and CP3 go; the backup space fix (`9f80c6f`) built and deployed in the window with only the ops digest changed; **commit** at 22:35Z | Owner |
| 2026-11-30 (recorded 2026-12-06) | Prod's temporary quota (D1) approved and applied: 7 cores, 144 GiB storage, memory unchanged at 32 GiB. Platform Services' condition: both stacks' actual memory fits 32 GiB in the overlap (§11.1) | Platform Services, owner |
| 2026-12-06 | **Prod launches without the formal load test** (§9 "Performance acceptance"); prod's window proposed for Thursday 10 December from 17:00 PT | Owner |
| 2026-12-06 | Block incremental and `wal_compression` proven in dev, then deployed to test with a full backup by hand right after, rather than waiting for the weekly full (§0.14) | Owner |
| 2026-12-06 | Set B step 8: test's copy deleted from dev (S16) | Owner |
| 2026-12-07 | The pair-age fix and the repository space check deployed to test (ops image only, helm rev 8) | Owner |
| 2026-12-07 | Prod's deploy access: `psa-moodle-deployer` in `950003-prod`, and GitHub environment `950003-prod` with the owner as required reviewer | Owner |
| 2026-12-07 | Pass C for prod: S16's one flagged account confirmed; `PUBLIC_WWWROOT=https://learning.gww.gov.bc.ca`; dev's binary logs purged to 1 day on nodes 0, 1 and 3; the fixture's trigger support (`7447ecc`); prod's fixture built and restart-proven in dev | Owner |
| 2026-12-07 | Pass C for prod: `dev-pass-c` on prod's build accepted ("close enough" on timings); the largest `.mbz` restored; dev's binary logs purged in full on all 5 nodes; the return rehearsed (blocks A to E, both go/no-gos) and committed into prod's fixture | Owner |
| 2026-12-07 | Pass C for prod, step 6: prod's fixture deleted (S16); the S12 paired restore of the copy, from a set made on demand | Owner |
| 2026-12-08 | The backup gate fix (`efc52fc`) deployed to test (ops image only, helm rev 9) | Owner |
| 2026-12-08 | Prod's window starts at 15:00 PT, not K2's 17:00, with a notice to learners; latest abort: not at CP3 by 19:00 PT | Owner |
| 2026-12-08 | **Prod's window moves to Wednesday 9 December from 15:00 PT, with the four remaining drills deferred** (§9): the backup-pause and Valkey drills run on prod's copy in dev during prod's bail-out window; abandonment and Pass B-HA wait | Owner |
| 2026-12-08 | Prod's window checklist approved as one set; each deploy gate and CP stays the owner's | Owner |
| 2026-12-09 | Prod's window: CP1, CP2 and CP3 go; **commit** at 16:29 PT; both Routes opened; the commit point's recovery set (`20261209-230651F` with `rp-set-20261209T230752Z-1`) verified off-site | Owner |
| 2026-12-14 | **H1:** ship the psaelmsync Postgres fix inside prod's bail-out window as a recorded hotfix (S7), not by closing the window early; link the 3,029 unlinked accounts with `link-oauth2-logins.php` | Owner |
| 2026-12-15 | **Prod's bail-out window closed at 10:13 PT**, a day early (planned: after 16 December), after that day's clean §13.5 checks; the return to legacy (§14) ends; legacy prod stays frozen until §12 | Owner |
| 2026-12-15 | §12 steps 1 to 3: archives confirmed readable; legacy's unreferenced files archived privately (test 1.56 GiB, prod 5.84 GiB, verified); legacy dev, test and prod scaled to 0, Galera last. Legacy dev deleted by name (§0.14) | Owner |
| 2026-12-15 | `maintenance-message` stays in test and prod as psa-moodle's own fence page (`FENCE_SERVICE`, the `fenced` profile), and is recreated in dev for the 4.5.17 rehearsal | Owner |
| 2026-12-16 | After a clean night at 0: legacy test and prod deleted by name from the reviewed lists, PVCs last (§12 step 4; §0.14) | Owner |
| 2026-12-17 | Moodle 4.5.17 with `mod_hvp` 1.28.5 on test (10:00 to 10:40 PT) and prod (16:08 to 16:31 PT), each a window with maintenance mode; one build for both, so test is on prod's build again (moodle-security-update-4.5.17.md) | Owner |
| 2026-12-21 | Prod's copy in dev stays until the PHP 8.3.38 dev check on it, then S16 deletes it. The deferred backup-pause and Valkey drills move to January's PostgreSQL 17 and Moodle 5.3 rehearsal, on a fresh copy | Owner |
| 2026-12-21 | Test's pgBackRest repository grows from 3 to 6 GiB (`326529e`) after its weekly peak reached 80%. The resize was proven in dev first (8 to 9 GiB), and test's deploy ran without maintenance mode because only the volume's size changed | Owner |
| 2026-12-21 | PHP 8.3.38 to test (14:54 PT) and prod (15:24 PT) without maintenance mode, a day early, after the dev check: a rolling restart of php and cron with no database change (moodle-security-update-4.5.17.md §4) | Owner |
| 2026-12-22 | H1 becomes psaelmsync commit `071eb19` on prod's own 1.7.4 (upstream's `production` branch), with no version change; target `release-4.5.17-h1`, the same tree (`5126640f…`) as test and prod run, so nothing is built or deployed for it. The planned release of upstream `main` with H1 ported is dropped: its `d089da0` (6 Aug) holds the sync's high-water mark at a failed record, which would re-send emails every run; the mark must always advance. Upstream's later changes are dealt with properly in the new year (moodle-security-update-4.5.17.md §2, §7) | Owner |
| 2026-12-23 | S16: prod's copy deleted from dev, 11:48 to 11:51 PT, as test's on 2026-12-06. The release was uninstalled and Crunchy removed its cluster and volumes; the kept moodledata backup volume, the two kept Secrets and the known-gaps ConfigMap were deleted by hand. Left on purpose: the GitHub deploy account, the ELM mock and its NetworkPolicy, and the maintenance message (no data). Dev's storage quota went from 24 GiB to 0. Dated in the owner's private Set C log | Owner |
| 2026-12-23 | The php and cron images pin the redis extension (phpredis, Valkey's client) to 6.3.0, the version test and prod run (`db47fd4`): PECL's 6.4.0 fails to build, so no image could be built until it was pinned. Nothing was deployed | Owner |
| 2026-12-23 | Prod's temporary quota (D1) returned: 7 → 4 cores, 144 → 96 GiB, memory unchanged at 32 GiB. Submitted in the Product Registry at about 16:05 PT, auto-approved and applied by 16:07 PT; prod uses 2.25 cores and 39 GiB, about 2.8 cores at its busiest; no pod restarted | Owner |
| 2026-12-23 | ad4087 (Gold) released by the owner (psa-moodle never ran there). a58ce1 kept for now for experiments expected shortly; its retirement waits (§12 step 8) | Owner |

**Phase 0 findings (2026-11-18):** see [replatform-950003-phase0-findings.md](replatform-950003-phase0-findings.md).
The facts that change the plan are folded into §5 and §6.

## 17. References
- **Reviews:** [replatform-950003-review.md](replatform-950003-review.md) (v0.1, R1–R12),
  [replatform-950003-rollback-review.md](replatform-950003-rollback-review.md) (v0.3, RB01–RB14) and
  [replatform-950003-v04-review.md](replatform-950003-v04-review.md) (v0.4, DR01–DR09),
  [replatform-950003-v05-review.md](replatform-950003-v05-review.md) (v0.5, V501–V508),
  [replatform-950003-v06-review.md](replatform-950003-v06-review.md) (v0.6, V601–V605),
  [replatform-950003-v07-review.md](replatform-950003-v07-review.md) (v0.7, V701–V705) and
  [replatform-950003-v08-review.md](replatform-950003-v08-review.md) (v0.8, V801–V806).
- **Helm:** [three-way merge](https://helm.sh/docs/faq/changes_since_helm2/#improved-upgrade-strategy-3-way-strategic-merge-patches)
  (an upgrade can restore replicas scaled to 0 outside Helm)
- **Quota draft:** [quota-request-950003-prod-temporary.md](quota-request-950003-prod-temporary.md)
- **Kubernetes:** [NetworkPolicies are additive](https://kubernetes.io/docs/concepts/services-networking/network-policies/#the-two-sorts-of-pod-isolation);
  [quota scopes](https://kubernetes.io/docs/concepts/policy/resource-quotas/#quota-scopes) (`Terminating` needs a pod-level
  `activeDeadlineSeconds`); [CronJob concurrency policy](https://kubernetes.io/docs/concepts/workloads/controllers/cron-jobs/#concurrency-policy)
  (`Forbid` covers only Jobs of the same CronJob)
- **Phase 0:** [replatform-950003-phase0-findings.md](replatform-950003-phase0-findings.md)
- **Moodle:** [Administration via command line, Maintenance mode (4.5)](https://docs.moodle.org/405/en/Administration_via_command_line#Maintenance_mode);
  `MOODLE_405_STABLE` source: [`lib/filestorage/file_system_filedir.php`](https://github.com/moodle/moodle/blob/MOODLE_405_STABLE/lib/filestorage/file_system_filedir.php)
  (`remove_file()`, `recover_file()`, `empty_trash()`, `add_file_from_path()`),
  [`lib/filestorage/file_storage.php`](https://github.com/moodle/moodle/blob/MOODLE_405_STABLE/lib/filestorage/file_storage.php)
  (`cron()`, `$CFG->fileslastcleanup`, `create_file_from_storedfile()`), `lib/db/tasks.php` (`file_trash_cleanup_task`,
  every 6 hours), [`lib/classes/encryption.php`](https://github.com/moodle/moodle/blob/MOODLE_405_STABLE/lib/classes/encryption.php)
  (`get_key()`, `nokeygeneration`), [`lib/setup.php`](https://github.com/moodle/moodle/blob/MOODLE_405_STABLE/lib/setup.php)
  (the `climaintenance.html` check comes before `setup_DB()`) and
  [`lib/classes/cron.php`](https://github.com/moodle/moodle/blob/MOODLE_405_STABLE/lib/classes/cron.php)
  (`run_main_process()` stops in CLI maintenance)
- **MariaDB:** [RENAME TABLE](https://mariadb.com/docs/server/reference/sql-statements/data-definition/rename-table) (tables
  with triggers can't change database);
  [mariadb-dump options](https://mariadb.com/docs/server/clients-and-utilities/backup-restore-and-import-clients/mariadb-dump)
  (`--databases` adds `CREATE DATABASE` and `USE`)
- **PostgreSQL 15:** [statistics](https://www.postgresql.org/docs/15/monitoring-stats.html),
  [collation](https://www.postgresql.org/docs/15/collation.html),
  [continuous archiving and point-in-time recovery](https://www.postgresql.org/docs/15/continuous-archiving.html),
  [`pg_create_restore_point()`](https://www.postgresql.org/docs/15/functions-admin.html#FUNCTIONS-ADMIN-BACKUP),
  [recovery targets](https://www.postgresql.org/docs/15/runtime-config-wal.html#RUNTIME-CONFIG-WAL-RECOVERY-TARGET)
- **pgBackRest:** [restore options](https://pgbackrest.org/command.html#command-restore) (`--type=name`, `--set`,
  `--target-timeline`)
- **rsync:** [`--link-dest`](https://rsync.samba.org/ftp/rsync/rsync.1.html) (files are hard-linked only when their
  preserved attributes match)
- **Crunchy:** [administrative tasks](https://access.crunchydata.com/documentation/postgres-operator/latest/tutorials/cluster-management/administrative-tasks)
  (`spec.shutdown`)
- **Platform docs** (`../platform-developer-docs/src/docs/`):
  - `automation-and-resiliency/request-quota-adjustment-for-openshift-project-set.md` (Example 3)
  - `automation-and-resiliency/namespace-recovery-and-responsibilities.md`
  - `automation-and-resiliency/netapp-backup-restore.md`
  - `platform-automation/pruning.md`
  - `platform-architecture-reference/openshift-network-policies.md`
  - `platform-architecture-reference/platform-storage.md` (only block volumes support snapshots; `netapp-file-backup` is
    backed up by OCIO)
  - `database-and-api-management/postgres-how-to.md`, `database-backup-best-practices.md`
- **This repository:** `CLAUDE.md`; `README.md` ("Environment roles: read this first"); `chart/psa-moodle/templates/`;
  `Containerfile.php`, `Containerfile.web`; `config/moodle/config.openshift.php`; `.github/workflows/deploy.yml`;
  `scripts/ops/`; `docs/phase3-deploy.md` to `docs/phase6-backups.md`; `docs/poc-deploy-runbook.md`.
- **Legacy:** `../moodle-nginx/README.md`; `.github/workflows/build.yml`, `scheduled-rebuild.yml`, `cleanup.yml`;
  `openshift/scripts/utils/maintenance-mode.sh`; `config/moodle/enable-maintenance-mode.sh`.
- **Private, not in git:** the prod mojibake runbook and baselines, the Phase 0 raw outputs and security notes, and (later)
  the recovery packages, all under `~/Moodle/private-backups/`.
