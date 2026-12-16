# updater

Automatic updater for Docker Compose apps running inside Proxmox LXC containers.

It runs on the Proxmox host, finds every running LXC container that has an updater config file,
compares the image tag in use with the GitHub releases of the project and updates the container
one release at a time, only when the release notes say the update is safe. If the new version does
not start or fails the health check, it rolls back the compose file and the database.
Everything that needs a human goes to Slack.

> Status: tested end to end on a Proxmox lab (3 LXC containers, run by the systemd service): successful update,
> block on release notes, update followed by a block, rollback after a failed health check, GitHub `v` tag
> with a Docker tag without `v`. Not yet in production.

## How it works

For each running LXC container (`pct list`):

1. **Config**: reads `CONFIG_FILE` inside the container and validates it with Zod. `active: false` skips the container.
2. **Current version**: tag of the image running for the configured service (`docker compose images <service>`).
   It must be a stable semver tag (`1.4.2` or `v1.4.2`, not `latest`) and match the tag in `docker-compose.yml`.
3. **New releases**: `gh release list` for the configured repo, without drafts, prereleases and non-semver tags,
   sorted oldest first. Every intermediate release is checked, none is skipped.
4. For each release, in order:
   - **image ready?** `docker manifest inspect` on Docker Hub; if the image is not there yet (CI still running) it stops and retries at the next run;
     the image tag follows the style of the running one (`v12.7.0` release → `12.7.0` image if the running tag has no leading `v`);
   - **release notes**: a regex looks for breaking changes / manual steps; if it finds nothing, a Cloudflare Workers AI
     model (`llama-3.3-70b-instruct-fp8-fast`, JSON mode) decides. Empty or very long notes, API errors and invalid
     answers count as unsafe. Unsafe → Slack message with the reason, and stop. Each answer is cached per release in `db.sqlite`;
   - **backup**: SQLite database with `.backup` (if `db.needsDump`, installing `sqlite3` with apt if missing) and `docker-compose.yml.bak`;
   - **update**: changes only the image tag in `docker-compose.yml` (comments and formatting stay), validates it with `docker compose config -q`, runs `docker compose up -d`;
   - **health check**: `curl` on the health endpoint from inside the container, 5 attempts;
   - **rollback** if `up -d` or the health check fails: stops the service, restores compose file and database, restarts, notifies Slack.
5. At the end, a Slack message with the versions it updated from and to.

An error in one container (invalid config, failed command…) is reported to Slack and does not stop the others.

## Requirements

**Proxmox host** (the updater runs here, as root, because it needs `pct`):

- `curl`, `unzip`, `gh` (authenticated), `bun`: installed by `scripts/check_dependencies_root.sh`

**Each managed LXC container**:

- Docker with the Compose plugin, `curl`
- the compose project in the home directory of root, in a file named `docker-compose.yml`
- the app image on **Docker Hub** (no other registries), pinned to a semver tag
- a health endpoint reachable on `localhost` from the container
- the config file at the path set in `CONFIG_FILE`
- with a SQLite database: Debian/Ubuntu (`sqlite3` is installed automatically with apt if missing)

## Setup

On the Proxmox host, as root:

```bash
bash scripts/check_dependencies_root.sh
```

```bash
bun install --frozen-lockfile
```

```bash
cp .env.example .env
```

Then fill in `.env`:

| Variable | Description |
| --- | --- |
| `NODE_ENV` | `development` enables Slack client debug logs |
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare account ID (32 hex characters) that runs the Workers AI model |
| `CLOUDFLARE_AI_TOKEN` | Cloudflare API token with the `Workers AI - Read` and `Workers AI - Edit` permissions |
| `SLACK_TOKEN` | Slack bot token |
| `SLACK_CHANNEL` | Slack channel for the notifications |
| `CONFIG_FILE` | absolute path of the config file **inside the containers**, e.g. `/etc/updater/config.json` |

`gh` must be authenticated for root: either `gh auth login` (the dependency script asks for it) or a
`GH_TOKEN` environment variable.

## Container config

Example of `CONFIG_FILE` inside a container:

```json
{
  "active": true,
  "repo": {
    "name": "owner/app",
    "health": { "port": 3000, "path": "/health" },
    "compose": { "service_name": "app" },
    "db": { "type": "sqlite", "needsDump": true, "file": "/root/data/app.sqlite" }
  }
}
```

| Field | Description |
| --- | --- |
| `active` | `false` = the updater skips the container |
| `repo.name` | GitHub repository `owner/name` whose releases are followed |
| `repo.health.port` / `path` | health endpoint of the app, called as `http://localhost:<port><path>` inside the container |
| `repo.compose.service_name` | service in `docker-compose.yml` that runs the app |
| `repo.db` (optional) | SQLite database to back up before each update and restore on rollback; `file` is an absolute path inside the LXC container |

Values that end up in shell commands (paths, service name, health path) only accept safe characters:
an invalid config is reported to Slack and the container is skipped.

## Run

```bash
bun run index.ts
```

Run it as root on the Proxmox host. Each run checks all containers once and exits.

### Run periodically with systemd

`systemd/updater.service` runs the updater once (as root, from `/root/Updater`); `systemd/updater.timer`
starts it every day at 00:00 plus a random delay up to 15 minutes, and once at boot if a run was missed.
A new run never starts while the previous one is still going.

Install or update them with one command (as root, after the dependency script and with `.env` filled in).
It runs `bun install`, writes the units with the real paths of the repo and of `bun`, reloads systemd,
checks the units, enables the timer at boot and restarts it. Run it again after every update of the repo.

```bash
bash scripts/setup_systemd.sh
```

Useful commands:

```bash
systemctl list-timers updater.timer
```

```bash
systemctl start updater.service
```

```bash
journalctl -u updater.service -n 100
```

Check the release-notes analysis with fake notes (real Workers AI calls, no Slack or Proxmox needed):

```bash
bun scripts/test-ai.ts
```

Type check:

```bash
bun check
```

## Slack notifications

- **Errors** go through `sendError` and are sent **once** per pair (tag, container), remembered in `db.sqlite`
  next to `index.ts`. To get a message again, delete its row from the `errors` table.
- Errors without a release tag (missing config, `latest` tag, invalid compose…) share the key `unknown`:
  only the first one per container is sent.
- **Successful updates** are always sent.

## AI usage

Workers AI is free up to 10,000 neurons per day (reset at 00:00 UTC); one call with average release notes
uses roughly 100-150 neurons. The model is called only when the regex finds nothing, and at most once per
release thanks to the `decisions` table in `db.sqlite`. To ask again for a release, delete its row there.

If the daily limit is reached (Workers AI answers HTTP 429 with error code 3036), the container is not updated
and a Slack message is sent at every run (no dedupe) until the limit resets. Code 3040 (out of capacity) is retried.

## Known limitations

- LXC containers only (no QEMU VMs), one compose service per container config.
- Docker Hub only: image names with a registry host or port are not supported.
- The AI answer is a yes/no with a reason, not a calibrated probability: when in doubt it is told to answer unsafe.
- `db.sqlite` holds the notification state and the AI answers: keep it between runs.
- Errors without a release tag share the key `unknown` per container, so after the first one, other tag-less
  errors of that container are not sent until its row is deleted from the `errors` table.
