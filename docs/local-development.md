# Local development

PSA Moodle runs locally under Podman, with the same images as on OpenShift and a local configuration variant. This
page covers building the images, running the stack and updating it. For what the stack is, see the
[README](../README.md).

## Requirements

- GNU Make.
- Podman, with `podman compose` available. If you use the standalone `podman-compose`, pass `COMPOSE=podman-compose` to
  Make. On macOS, `podman compose` hands off to docker-compose unless `podman-compose` is installed or `DOCKER_HOST`
  points at Podman's socket.
- Network access during builds, to fetch base images, Moodle, its add-ons and the theme.
- Helm, for `make chart-check` only.

## First run

From the repository root:

```sh
make build      # php first (it clones Moodle and the add-ons), then web, cron and ops
make up         # start the database, cache, php, web and cron
make ps         # wait until the database and php are healthy

make install    # once per fresh database: Moodle's CLI installer
```

Open <http://localhost:8080>. The local login is `admin` with the password `Admin-1234!`. These are development
credentials only. The installer also accepts `ADMIN_USER`, `ADMIN_PASS` and `ADMIN_EMAIL` overrides.

Builds default to `linux/amd64` to match OpenShift. For faster native builds on Apple Silicon, use
`make build PLATFORM=linux/arm64`.

## What runs

| Service | Image | Notes |
|---|---|---|
| `db` | PostgreSQL 15 (Alpine) | Data in the `pgdata` volume |
| `cache` | Valkey 7.2 (Alpine) | Configured from `config/valkey/valkey.conf` |
| `php` | `localhost/psa-moodle-php:dev` | PHP-FPM with Moodle and its add-ons |
| `web` | `localhost/psa-moodle-web:dev` | nginx on port 8080 |
| `cron` | `localhost/psa-moodle-cron:dev` | Runs Moodle's cron in a loop |

The database and Valkey volumes persist between runs. Moodle's files live in the ignored `moodledata/` folder.

## Make targets

| Command | Purpose |
|---|---|
| `make help` | List every target |
| `make up` / `make down` | Start or stop the stack, keeping its data |
| `make logs` / `make ps` | Follow the logs, or list the services |
| `make shell-php` / `make shell-web` | A shell in the php or web container |
| `make moodle-shell` | A PHP REPL inside the php container |
| `make psql` / `make valkey` | The local database's or cache's CLI |
| `make purge-cache` | Purge Moodle's caches |
| `make upgrade` | Moodle's CLI upgrade, after rebuilding the images with new code |
| `make chart-check` | Lint and render the Helm chart's dev and test profiles locally (no cluster) |
| `make clean` | **Delete the local database and cache volumes and `moodledata/`** |

## Images and configuration

- [Containerfile.php](../Containerfile.php) fetches Moodle from `MOODLE_405_STABLE` and the add-ons from their
  repositories, and assembles the application tree.
- The web and cron images copy that tree from the php image, so all three carry the same code.
- `make build` fetches moving branches, so a rebuild can also change Moodle, add-on or theme code.
- The images that run on OpenShift are built from exact, pinned commits instead (see the README's
  [Images](../README.md#images)).
- Moodle's configuration comes in two variants under [config/moodle](../config/moodle/):
  - `local`, the default, for this stack;
  - `openshift` (`MOODLE_CONFIG_VARIANT=openshift`) for cluster images.

**The PHP and nginx versions are pinned.** The PHP-FPM and cron images pin PHP's base image by version and digest, and
the web image pins nginx the same way.
- Change the php and cron pins together.
- A rebuild never moves a pin, and changing a Containerfile doesn't update running containers.

To update a running local stack:

```sh
make build
podman compose up -d --force-recreate php web cron
podman compose exec -T php php -v
podman compose exec -T cron php -v
```

## A runtime-only patch

[Containerfile.runtime-patch](../Containerfile.runtime-patch) builds a runtime-only patch: a new PHP runtime under an
image that is already deployed, keeping its application code and configuration.
- It takes `DEPLOYED_IMAGE` and `RUNTIME_IMAGE`.
- Build the php and cron patch images separately, each from its updated runtime, with the deployed php image's digest
  as the application source.
- Check the code hashes, the extensions and startup before rolling it out.

Normal releases go through the build and deploy workflows instead.

## Running from registry images

`make push VERSION=<version>` builds and pushes two image variants: the local one, tagged `<version>-local`, and the
OpenShift one. `make smoke-registry TAG=<version>-local` then pulls the local variant and runs the stack from it,
using [compose.registry.yaml](../compose.registry.yaml). Run `make install` afterwards, as for a local build.

The registry paths in the Makefile and `compose.registry.yaml` are still the proof of concept's. Update them before
using either target.
