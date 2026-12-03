# PSA Moodle

PSA Moodle is the BC Public Service's learning site, built on Moodle 4.5. It runs on the BC Gov Private Cloud
(OpenShift Silver) in the `950003` namespaces.

This repository holds everything that builds and runs it:
- the container images;
- the Helm chart;
- the build and deploy workflows;
- the operations scripts;
- the documentation.

## Environment roles: read this first

Three environments serve PSA Moodle. Two of them are production.

| Environment | Who relies on it | Treat it as |
|---|---|---|
| `950003-prod` | Learners across the BC Public Service | **Production** |
| `950003-test` | Course developers and instructional designers, who build courses here and move them to prod as `.mbz` course backups | **Production** |
| `950003-dev` | Nobody. It is ephemeral and can be wiped at any time. | The only place for experiments |

These rules apply to test and prod, and to any namespace that later takes over either role:

- **No experiments.** Load tests, restore and failover drills, deliberate-corruption tests, untried scripts and configuration changes are proven in dev or locally first, never in test or prod.
- **No change without preparation.** Each change needs a fresh verified backup of the database and moodledata, a window agreed with the people who use the environment, maintenance mode, a go/no-go check before users return, and a written rollback.
- **The same Moodle in both.** Test and prod run the identical Moodle build and plugin set. Courses move from test to prod as `.mbz` backups, and Moodle cannot restore a backup made on a newer version.
- **Test's data is not disposable.** Its database, files and configuration are never reset, refreshed from prod or overwritten without the course developers' agreement.
- **Reading is fine.** Read-only inspection of test and prod needs no window.

## Architecture

```mermaid
flowchart LR
  user([Browser]) --> route[OpenShift Route]
  route --> web["web<br/>nginx"]
  web --> php["php<br/>PHP-FPM + Moodle"]
  cron["cron<br/>Moodle's scheduled tasks"]
  php --> pg[("Postgres<br/>database + sessions")]
  php --> valkey[("Valkey<br/>application cache")]
  php --> md[("moodledata<br/>files")]
  cron --> pg
  cron --> valkey
  cron --> md
  pg --> repo[("pgBackRest<br/>repository")]
  md -.->|nightly, 02:30| sets[("moodledata<br/>backup sets")]
```

**The application code is in the images, not on shared storage.** Moodle, its add-ons and the PSA theme are built into
the php image, and the web and cron images copy the same tree. The shared volume holds Moodle's files only.

| Component | What it is |
|---|---|
| **web** | nginx (unprivileged). Serves static files from its own copy of the code, and passes PHP requests to php |
| **php** | PHP-FPM 8.3 with Moodle 4.5, its add-ons and the theme |
| **cron** | One Deployment that runs Moodle's `cron.php` in a loop |
| **Postgres** | Crunchy Postgres 15, managed by the Crunchy operator. It holds Moodle's database and its sessions (Moodle's database session handler) |
| **Valkey** | Moodle's application cache, with no persistence |
| **moodledata** | A shared (RWX) file volume holding Moodle's files |
| **Route** | The site's hostname. It can be limited to listed addresses while a site is under review |

**How big each environment is:**

| | prod | test | dev |
|---|---|---|---|
| web and php pods | 3 each | 2 each | sized per exercise |
| Postgres instances | 3 | 2 | sized per exercise |

**Backups:**
- **The database:** pgBackRest takes a weekly full, a daily differential and an hourly incremental backup. It keeps
  8 days of point-in-time recovery, on backup storage.
- **The files:** a nightly moodledata backup runs at 02:30 Pacific. It pauses Moodle's writers briefly, then records a
  set of files that matches a database restore point. Seven sets are kept.
- **Checks and alerts:**
  - a daily integrity check confirms the backups are recent and the repository is healthy;
  - a daily check alerts if the newest matching database and file pair gets too old;
  - alerts go by email through the government SMTP relay.

**The network:**
- Every pod's incoming and outgoing traffic is denied unless a NetworkPolicy allows it.
- The **outbound guard**, the chart's `moodle.outbound` setting, can switch off everything the site sends outward: email,
  the ELM completion sync, web services and GitHub sync.
- While the guard is on, only named reviewer accounts are site admins. So a copy of real data can run without
  contacting anyone.

### Images

Four images, all built from this repository:

| Image | Built from |
|---|---|
| `php` | [Containerfile.php](Containerfile.php): Debian with PHP-FPM, Moodle and the add-ons |
| `web` | [Containerfile.web](Containerfile.web): nginx, with the code copied from php |
| `cron` | [Containerfile.cron](Containerfile.cron): PHP's CLI, with the code copied from php |
| `ops` | [Containerfile.ops](Containerfile.ops): the tools for the backup and check jobs |

**The add-ons:**
- `block_course_search`;
- `local_psaelmsync`, which sends course completions to ELM;
- `mod_pathcurator`;
- `mod_hvp`;
- the `theme_bcgovpsa` theme.

**Two builds:**
- **`build-exact`** builds what the `950003` environments run. It takes core and each add-on at commits pinned per
  environment in [exact-code.json](ops/replatform/exact-code.json), and checks the result against a recorded hash of the
  code tree. Its images are deployed by digest.
- **`make build`**, and the `build` workflow, build from moving branches, for local work and CI. That build also
  includes `local_githubsync`, which the `950003` images leave out.

**Patching:**
- Base images (PHP and nginx) are pinned by version and digest, so a patch is a one-line change.
- Dependabot proposes patch updates daily.
- A daily Trivy scan fails on any critical vulnerability that has a fix.

### Deployment

**The [`deploy-950003`](.github/workflows/deploy-950003.yml) workflow is the only way into a `950003` namespace.**
- It runs by hand, and a reviewer must approve each run in the namespace's GitHub environment.
- It deploys images by digest, and every run is fully specified: chart values, profile, hostname and digests.
- It never runs Moodle's `upgrade.php`. It refuses to deploy unless the database's Moodle version matches the image's
  code.
- Profiles set the site's state: from a fenced site with no writers, through a reviewer-only site with outbound off,
  to a live one.

The chart is [chart/psa-moodle](chart/psa-moodle/). Each environment's settings are
`values.yaml` plus `values-950003-<env>.yaml`. Settings that must stay out of git are passed at deploy time from
the GitHub environment: allowed addresses, alert recipients and reviewer accounts.

## Documentation

**Operating the site:**
- [Runbook for the `950003` environments](docs/replatform-950003-runbook.md). The authoritative procedures:
  - the safety rules;
  - backups and recovery sets;
  - cutovers and returns;
  - the decision log.
- [Local development](docs/local-development.md): build and run the stack under Podman.

**How it was built** (earlier guides; some commands are proof-of-concept settings, so check against the current chart):
- [Images and registry](docs/phase2-images.md)
- [First OpenShift deploy](docs/phase3-deploy.md)
- [Operational hardening](docs/phase4-hardening.md)
- [CI/CD](docs/phase5-cicd.md)
- [Backups and restore rehearsal](docs/phase6-backups.md)
- [BC Gov platform alignment review](docs/bcgov-alignment-review.md)

**The previous deployment** (`bcgov/moodle-nginx`), and moving off it:
- [Comparison with the previous deployment](docs/legacy-comparison.md)
- [Discovery findings](docs/replatform-950003-phase0-findings.md)
- The runbook's independent reviews (`docs/replatform-950003-*review.md`)
- The rehearsal records:
  - [Pass B window 1](docs/passb-window-1.md);
  - [Pass B run 2](docs/passb-run-2.md);
  - [the week's plan](docs/plan-week-2026-11-30.md);
  - [test's window, 3 December 2026](docs/test-window-2026-12-03.md), when 950003-test moved to psa-moodle.

**Capacity:**
- [Prod's temporary quota request](docs/quota-request-950003-prod-temporary.md)
- Earlier planning for a separate project set:
  - [quota request](docs/quota-request.md);
  - [evidence](docs/quota-evidence.md);
  - [proof-of-concept request](docs/poc-quota-request.md).

## Repository layout

| Location | Contents |
|---|---|
| `Containerfile.*` | The php, web, cron and ops images, and the runtime-only patch build |
| [config/](config/) | Moodle, nginx, PHP and Valkey configuration |
| [chart/psa-moodle/](chart/psa-moodle/) | The Helm chart and each environment's values |
| [.github/workflows/](.github/workflows/) | Lint, builds, the image scan and deployment |
| [scripts/ops/](scripts/ops/) | The backup, integrity, restore and alert scripts the chart's jobs run |
| [ops/replatform/](ops/replatform/) | The runbook's tools: data conversion, cutover, return, fixtures and their tests |
| [Makefile](Makefile), [compose.yaml](compose.yaml) | The local stack ([Local development](docs/local-development.md)) |
| [docs/](docs/) | The runbook, guides, reviews and records |
