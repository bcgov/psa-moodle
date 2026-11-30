# Review of replatform 950003 DRAFT v1.5

- **Reviewed:** [replatform-950003-runbook.md](replatform-950003-runbook.md), v1.3–v1.5 together, at commit `7370097f1d443ee05319239e0896758888536670`.
- **Date:** 2026-11-30.
- **Reviewer:** Codex, independent of the runbook's author. The v1.3 self-review is evidence to check, not an independent approval.
- **Disposition:** **Not ready to authorize test's window at this commit. Resolve V1501–V1506 and complete the agreed pre-test evidence below.** Friday 4 December remains a conditional earliest date, not a commitment. These findings do not require reversing the Postgres-session/single-Valkey decisions or moving the load test back ahead of test. Prod remains gated on its own Pass C, the deferred drills, performance acceptance, quota and test's completed bail-out window; Thursday 10 December is also conditional.

There is **one blocker, five major findings and two minor findings**. The six findings affecting test come first.
“Both” below means test's window and prod's window, including the recovery procedures each must have before opening.

## Findings

References are to the reviewed commit. Recorded dev results are distinguished from checks performed for this review.

| ID | Severity | Section and step | Concrete failure scenario | Suggested change | Blocks which window? |
|---|---|---|---|---|---|
| V1501 | blocker | §14.3 abort; §14 abandonment cleanup; `bailout-import.sh:25`, `legacy-cleanup.sh:29`, `:85` | `--abort` drops `moodle_bailout` without proving ownership or disuse. An import retry can also reuse an old matching checksum record. Cleanup progress is keyed only by namespace, despite the new `CAPTURE` parameter: a later return can inherit completed switch/checksum steps from an earlier attempt. After a successful return, the supposedly disposable database is live. Moving dev back to `moodle` removes today's trigger, not the defect. | Add a shared, fail-closed destructive-operation guard, with run-scoped ownership and a committed-return state. Recheck all consumers, backup target and connections immediately before import/retry/drop; never infer disposability from the name, maintenance, or zero connections alone. Details under answer 4. | **Both; also before Set A's interrupted-import drill and Pass C** |
| V1502 | major | S12; §0.13 off-site claim; §13.3/§14.8; `offsite-copy.sh:27–38`, `:46–57` | The remote measurement pipelines mask `tar` failures, and the download explicitly ignores `oc exec` failure. **Local synthetic reproduction: requesting one existing artifact and one nonexistent artifact returns 0**, despite remote tar errors. The size/count checks compare against the same incomplete source stream. Also, line 38 tests the final file-count comparison independently of the size condition and can reuse `gotfiles` from a previous attempt/chunk. SHA-256 is generated locally, not compared with the source; only filedir content gets an independent content check. | Require successful remote enumeration and tar creation; reset per-attempt variables and join every condition with `&&`. Check the extracted copy against an independently obtained source manifest covering the required database artifacts, inventories, `secret/`, `lang/` and files. A missing required artifact must fail, including when the resulting tar is otherwise valid. | **Both** |
| V1503 | major | §13.4; §14.6 undo/cleanup; `bailout-unswitch.sh:26–39`, `bailout-switch.sh:58–67`, `which-db.sh:14–20`, `state-restore.sh:117–145` | Unswitch ignores **every** state-restore error, including a failed ConfigMap read/patch, then proves only PHP and cron and revokes the grant. It can report success while the backup still targets `moodle_bailout` or another consumer remains changed. Switch's backup substitution can be a no-op without failing. PHP proof stops waiting after 300 seconds but does not fail if terminating pods remain. Separately, state-restore can skip unavailable legacy maintenance and still proceed to cron/Routes and exit successfully after `--apply`. | Treat only the documented dry-run difference status as nonfatal; fail on apply/read errors. Require read-back equality for every inventoried consumer and the backup target, rollout completion, and no unresolved terminating pods before success/revocation. State restore must stop before reopening ingress/cron if a required maintenance/readiness step is unresolved; require its post-apply comparison. Use local failure mocks and the already planned dev rollback/Pass C checks. | **Both** |
| V1504 | major | §9 Pass C; §14.2–14.8; `local-pipeline.sh:280`, switch/proof/state helpers; `return-files-job.yaml` | Pass C requires returning test/prod data into distinctly named fixture pods in dev, but `reverse-version-check` always reads `deploy/php`; switch/proof/maintenance helpers likewise select legacy dev's PHP/cron, and the return Job writes `moodle-data`. `LEGACY_NS=950003-dev` does not select the fixture. Using the instructions unchanged either compares test's `2024100711.03` with dev's `2024100715` and stops, or operates on legacy dev rather than the fixture. `ENV_CONSUMERS` alone does not fix the other hard-coded targets. | Before Pass C, provide an explicit fixture target bundle or reviewed fixture-specific command sheet covering workloads, selectors, database/account, PVCs, backup, Routes and captures. Make proofs use those same targets and demonstrate legacy dev unchanged. Correct §14.7's literal `mdl_sessions`: the returned legacy schema has no prefix, so its table is `moodle_bailout.sessions`. | **Both, through each target's required Pass C** |
| V1505 | major | S6/S12; §14.8 and §15 returned-site backup acceptance | The new fact about legacy backups does **not** invalidate a separately checked cutover dump. It does invalidate treating “the retargeted backup job completed/verified” as sufficient recovery evidence after a return. Retargeting changes the database name, not the pipeline-status or locking defects. Once returned legacy accepts writes, the frozen pre-cutover dump also cannot protect those writes. | Make §14.8 require an independently checked, consistent dump of the returned database, paired files and off-site verification, or a repaired backup job proven in dev. Specify reliable subsequent backups while the returned site is live. Apply the same independent checks to the fresh backups before E7 and cutover; exclude incomplete weekly artifacts from usable recovery evidence. | **Both: the return must be supportable when the window opens** |
| V1506 | major | §0.12 V1302; single-Valkey recovery; §9 deferred faults | Mapping both cache modes to Valkey fixes loss-on-restart, but liveness pings run **inside Valkey's pod**. PHP can lose connectivity while Valkey remains healthy and retains data; changes made through Moodle's dummy store then lose their invalidations. Reconnection can serve stale entries. A transient hang that recovers before liveness restarts it has the same limitation. The self-review explicitly recommended a purge after a partition; that recovery instruction is absent from the runbook. Thus “nothing invalidated while it was away can be served stale” remains too broad. | Keep single Valkey. Before test, document and operationalize clearing the cache after an incident where application connectivity was lost but cache contents survived; identify how the operator detects and completes that recovery. Narrow the guarantee to the cases actually proved. Include retained-cache connectivity loss in the already deferred pre-prod cache drills. | **Both for the recovery instruction; the fault drill remains pre-prod** |
| V1507 | minor | §9 Pass B/exit gate; decision log; weekly plan Set A | The owner has settled the drill split, but the weekly plan still says “owner to confirm” and §9 still requires every listed exercise in each of two clean runs. Window 1 and run 2 found and repaired defects; they are not two clean executions of that entire matrix. Run 2's “Pass B passed” is broader than its recorded evidence. | Record the accepted split in §9 and the decision log, with a short evidence matrix: completed, pre-test, pre-prod, and which patched paths were re-proved. Carry forward valid results; do not retrospectively label unrun fault tests passed. Correct the nightly-soak calendar as discussed below. | Neither independently; the actual pre-test/pre-prod evidence remains a gate |
| V1508 | minor | `build-exact.yml`; `image-scan.yml:43`; weekly plan S0 | `image-scan` runs ordinary `make build`, which fetches moving Moodle/plugin branches. `build-exact` uses the pinned legacy tree and emits separate digests. A green ordinary-image scan therefore does not certify the exact images selected for cutover, even though they share runtime recipes. | Record and scan the actual promoted PHP/web/cron/ops digests and pinned Valkey image. Link those results to the deployment manifest and tested chart/scripts commit. No specific exploitable vulnerability in those artifacts was established by this desk review. | Neither independently |

## Scope and verification

I read `CLAUDE.md`, the requested runbook sections and decisions, both Pass B records, the weekly plan and the supporting
return, backup, configuration, chart, Containerfile and workflow code. Sibling checkouts remained:

- `../moodle-nginx`: `c167656ada8ff45fbb747da8a8b8f5fb91e02a31`;
- `../platform-developer-docs`: `a82ae4ecea85c1c6ee78bd230e7e6a4bc1431008`.

For cache behavior, I also inspected the existing local exact-prod Moodle source (`2024100711.04`), without opening
database dumps or credentials. The owner's statements about dev's reset, legacy backup failures and the two
2026-11-30 decisions are taken as supplied facts, not independently observed cluster state.

**No OpenShift, GitHub, registry or other cluster calls ran.** No commit or push was made. The only repository change
made during this review is this document; the pre-existing untracked file was left untouched. Local checks used
synthetic data and temporary files:

- Six Helm configurations, each under precommit/review/commit/fenced: **24 renders and six lints passed**. Checks
  confirmed the review HTTPS/SMTP distinction, zero fenced application replicas and suspended chart CronJobs,
  ephemeral Recreate Valkey with ping liveness, absent disabled-exporter alerts, and incremental schedules at `:15`.
- Storage matched the advertised release totals: Pass B **17 GiB**, B-HA **23 GiB**, Pass C **23 GiB**; adding the stated
  external volumes gives **31/27/33 GiB** for HA restore/C fixture/C restore. Test renders **15 GiB**, prod **39 GiB**.
  These are storage arithmetic checks, not fresh quota/admission measurements.
- Ten PHP files passed syntax checks. Forty of 42 shell scripts parsed with the laptop's Bash 3.2; the container-run
  `moodledata-copy.sh` and `moodledata-backup.sh` did not. The latter uses modern Bash's `coproc`; this is not evidence
  that the ops image's Bash fails. Four workflows parsed as YAML. **ShellCheck and actionlint were unavailable**;
  their reported earlier results were not reproduced here.
- V1502 ran the actual off-site script against synthetic local files, with `oc` replaced by a strictly local stub.
  It returned 0 for a missing requested artifact. No real cluster client ran.

## Answers to the six questions

### 1. Does anything block test's window this week?

**Yes: V1501–V1506, plus the agreed work still awaiting evidence.** None establishes that Friday is impossible, but
the reviewed commit cannot support a go decision. The minimum outstanding evidence is:

1. The corrected, pinned images/scripts/chart, E7's dev rehearsal and rollback, then E7 on both test and prod with
   fresh independently verified backups. The recorded run 2 stop/install is not the E7 rehearsal.
2. The owner's selected Set A drills: CP1 and CP2 rollbacks, new PHP/Postgres unavailable, failed Helm rollout,
   interrupted import and out-of-scope SQL denied. Prove the captured legacy state and frozen data after each relevant
   exercise; record actual commands and latest-abort durations.
3. Test's Pass C on its own build/data and isolated fixture: full return, paired restore onto empty storage, rejected
   restored cookies, target-page checks and the largest `.mbz` restore. Retain the two-night soak and required ordinary
   backup/rotation/alert evidence; distinguish these from the deferred fault injections.
4. Test's access/deploy gates, verified static fence, recovery package, course-developer notice, capacity, fresh
   database/files recovery sets and the final owner go/no-go.

The calendar needs correction: loading Pass C on Wednesday after 17:00 cannot exercise **Wednesday** 02:30. The next
two pauses are Thursday and Friday; 48 hours of metrics may finish after Friday's proposed 17:00 start. Name the actual
start/end times and move the window if needed. A date is not a substitute for completed evidence.

### 2. Do §0.12/§0.13 and V1201–V1209 hold up?

**Most implementation changes are present; blanket closure of their acceptance tests is not supported.**

| Previous finding | Assessment at this commit |
|---|---|
| V1201 | Design decision accepted. Application and session caches both map to Valkey; empty-site local results and live cache-mapping checks are recorded. Real-data outage/eviction/rebuild acceptance is still deferred; retained-cache recovery needs V1506. |
| V1202 | Code fix closes the collision: two-integer `(1347633474, 1)`, with `classid`, `objid`, `objsubid=2`, PID and granted ownership checked. The recorded PG15 lock experiment is appropriate evidence; not rerun here. |
| V1203 | Session clearing exists in paired restore and the cutover/return instructions. Run 2 records rejection of a pre-return cookie. It does **not** establish the distinct saved-before-logout/restore and cutover cookie tests. Correct the legacy table name and retain those Pass C checks. |
| V1204 | Closed for the demonstrated path: `review` retains the guard and cron fence while allowing HTTPS; run 2 records a new non-admin SSO account. HTTPS is intentionally broad, as disclosed. |
| V1205 | Storage plan corrected and reproduced locally. HA/restore are explicit separate states; fresh admitted compute remains to be measured. Old Pass A memory totals must not be reused after increasing PHP/cron requests. |
| V1206 | Scheduling requirement correctly documented, consistent with the local platform docs. An email asking whether a slot is needed is not approval or an exemption. This now gates prod only. |
| V1207 | Workload specification materially improved: rates, independent sessions, assertions, persisted replies and reset. Generator/path validation and achieved throughput remain unproved until the planned test. |
| V1208 | Relative and absolute per-page/browser gates are specified. Budgets still need owner approval and measured results; test retains its target-specific Pass C timings. |
| V1209 | Closed in code and renders: the two PHP-FPM rules are conditional on the exporter. The proposed direct FPM measurements still need collecting during load. |

For **§0.12**, V1301's session mapping, V1303's 2048M PHP limit and larger pod envelopes, V1309's nonfatal installer
cache setup, V1311's backup-marker skip, V1312's PHP-only AJAX matching, V1313's lazy deletion, and V1316's moodledata
opcache exclusion are implemented. The exclusion is installed through both PHP and cron runtime builds. The recorded
local cache test addresses the original V1301/V1316 failure. Memory limits are starting values, not proof that 20
workers fit during concurrent heavy restores. Cache setup's `--check` verifies configuration, not cache availability.

V1302 is only partially closed (V1506). V1304/V1312's corrected error-page limits are honest: ordinary Moodle 404
errors and already-started responses are not universally replaced. V1308's H1 session clearing is documented.
V1305/V1306 are proposed load-harness arrangements, not executed tests; V1314's password wiring exists but “dev only”
is an operational restriction, not an environment check in the template. V1310's broad HTTPS and V1307/V1315's
accepted data/access decisions remain disclosed; this review does not reopen S16.

For **§0.13**, the plugin-version check, `php -r` cron probe, release argument, Bash-compatible optional array,
`CAPTURE`, fenced-pod wait, `mdl_` base-table counts, transactional local PG restore, `:15` schedules and optional
known-gaps mount all exist. Run 2 corroborates the second switch/undo and add-only file copy. The Job uses
`--ignore-existing` and checks destination hashes; it only **prints** durable-directory digests, so the operator must
compare them and explicitly review changed language files. It does not enforce secret equality itself.

“Each item is fixed and tested” needs qualification: some evidence is a render, dry run or local test; §0.13 itself
says updated images/chart were not yet applied. V1502 disproves the complete-copy claim, V1503 limits the handover
proof, and V1504 limits applicability to Pass C. The ConfigMap retry fix is present, but its failure can still be
swallowed by unswitch. Minute separation removes simultaneous schedule starts; it does not guarantee a long-running
backup can never overlap an incremental.

### 3. Does the drill split or load-test move expose test or its three-day bail-out window?

**The load-test move is reasonable for a handful of course developers**, provided Pass C's browser and largest-course
checks remain. It grants no evidence about 1,500 users, production memory/connection headroom or failover under load;
those remain firm pre-prod gates.

**The drill split accepts residual operational risk from test's first day.** Abandonment can be needed on its first
return attempt, and a failed backup pause or cache outage does not wait for prod. Three business days after a Friday
cutover span a weekend and several nightly runs. Run 2's ordinary return and 73-second backup pause do not prove the
deferred failure cases. Its sessions ran the same evening; they do not constitute an overnight soak.

Honor the accepted split without calling test a lossless-return guarantee. Before opening, have the corrected
recovery/cleanup procedures, the independently verified S12 set and an operator response sheet. During the window,
check every night's publication and pause, backup space/age, application errors and daily reverse precheck, including
the weekend. Do not wait for the default three-/five-day pair-age thresholds to discover a missed first backup.
If an unproved abandonment path fails, keep the writer fences and data, resume the new site only when the legacy
fence is proven, and treat the frozen-database last resort as the owner's explicit data-loss decision. Test's real use
is useful soak evidence, but does not replace the deferred controlled drills before prod.

### 4. What should guard the return path after run 2?

The guard must protect **normal import/retry as well as both drop paths**:

- Bind an immutable return identifier to cluster/namespace identity, target database, capture checksum and dump
  checksum. Key cleanup progress by that identifier, not just namespace; reject old or mismatched state. Validate
  that `TARGET` and the workload namespace refer to the intended environment/fixture.
- Record handover/reopening durably. Once the returned database has been committed as live, ordinary abort/cleanup
  must refuse it even if maintenance is on or nobody is connected. Retiring that database is a separately planned
  operation with its own backup, not a generic force flag.
- Immediately before destructive SQL, require verified fencing/drain and prove that **all desired templates and
  actual consumers**, including stopped cron/monitor workloads and backup configuration, resolve to a different
  database. Resolve Secret references privately. Check connections on every Galera node; read failures, unknown
  consumers or unresolved terminating pods mean stop. Previously completed checklist marks are not current proof.
- For an abandoned return, prove unswitch and frozen checksums before allowing deletion. For an interrupted import,
  prove this run created the disposable database and never handed it over. Local negative cases should include a
  paused live `moodle_bailout`, stale progress, a failed read and a partially restored consumer.

The owner's completed dev reset is useful preparation; no further dev rename is requested here. Preserve its
evidence. Use the same explicit target configuration for `which-db`, reverse-version checks, the file Job and state
restore. A return's plugin mismatch must stop before handover; test/prod should satisfy E7 rather than rely on run 2's
exceptional post-switch plugin installation.

### 5. Does “fresh verified backup” still hold despite legacy's broken backups?

**Yes for a newly taken, independently verified recovery set; no for legacy's “verified” label alone.** The recorded
forward runs use `--single-transaction` and compare the frozen dump with the source, including all 713 source tables
before the documented conversion exclusions. That is materially stronger evidence than a successful gzip process.

For each E7/cutover backup, require the dump command **and** compression/transport to succeed, archive integrity,
completion footer, expected source table inventory and frozen-source counts/content, then a successful local load
and comparison. Pair it with verified referenced files, accepted gaps, `secret/` and `lang/`, and check the off-site
copy against source checksums. A fresh SHA-256 of incomplete bytes proves neither completeness nor consistency.
The return dump's SQL allowlist is not a backup-completeness test: `bailout-dump-check.sh` checks only the parser's
pipeline status; the import's separate `pipefail` and post-import comparison remain necessary.

Repairing all historical weekly backups is not a prerequisite to test if these independent sets are sound. Mark
the incomplete weekly tier unusable, retain the verified pre-cutover set throughout bail-out, and resolve V1505 so a
successful return does not send subsequent work back onto an unreliable backup regime.

### 6. Anything else before test or prod?

Before **test**, make the one-page window/return checklist concrete: exact artifact digests, captures, targets,
commands, verification and latest-abort time. Refresh the recovery package after E7 so its restart proof corresponds
to the code actually being preserved. Compare Pass C's measured peaks with **test's smaller limits**: Pass C has an
8 GiB PG repository and 6 GiB file-backup volume; test has 3 GiB and 5 GiB. Include the largest-course restore's live
dataroot headroom and ordinary retention growth. Record the new-test-to-legacy-prod `.mbz` course flow. Keep `.03`/`.04`
alignment deferred as already decided until both bail-out windows close.

Before **prod**, finish every deferred abandonment, backup-pause, cache/session and HA drill; the approved load run
with its executable TLS/cookie/redirect path, like-for-like baseline, page budgets and result assertions; measured
worker/connection/WAL/storage headroom; prod's Pass C; quota; and test's signed-off bail-out closure. Prove the load
generator stays on its intended internal path even after Moodle redirects, and give the safe soak configuration
explicit cron/backup settings while outbound integrations remain fenced. Do not infer approval from the platform
backlog or a pending scheduling request. Keep prod's date conditional on those results.
