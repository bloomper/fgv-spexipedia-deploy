# fgv-spexipedia-deploy

Docker Compose for Spexipedia, FGV's encyclopedia of the Chalmers spex: the API (`fgv-spexipedia-server`), the web
(`fgv-spexipedia-web`), MySQL and `spexipedia-media`, an nginx that serves the images. It runs next to
`fgv-infra-deploy` (Keycloak, Umami, the shared network `fgv-<env>`) and the other applications' deploy repositories.

```
Browser ──https──▶ Cloudflare (CDN) ──tunnel──▶ spexipedia-web:3000
                                             └─▶ spexipedia-media:80   (/media/*)

spexipedia-web ──▶ spexipedia-api ──▶ spexipedia-mysql
spexipedia-api ──▶ keycloak-server, spexregister-api, spexgram-api, spexify-api, spexflix-api, archive-api  (fgv network)
spexregister-api, revival-api, spexify-api, spexflix-api, archive-api, spexgram-api ──▶ spexipedia-api      (fgv network)
```

Spexipedia is public: visitors read published pages without logging in, so there is no Cloudflare Access in front of
it in production. Staging may restrict `WEB_HOST` with Access (see *Staging*); `API_HOST` never has Access. The web reaches the API over the shared network. The API is also exposed on its own hostname, `API_HOST`, in full:
GraphQL (`/api/graphql`, public queries answer without a token), the MCP endpoint for AI assistants (`/api/mcp`, which
accepts only tokens of Keycloak's `fgv-spexipedia-mcp`), uploads and the other endpoints, so that other applications
can use it. The API itself enforces authentication per endpoint.

## 1. Before you start

- `fgv-infra-deploy` is running for the same environment, with `SPEXIPEDIA_NAME`, `SPEXIPEDIA_WEB_HOST` and
  `SPEXIPEDIA_API_HOST` in its `.env`, and its `bin/init-secrets.sh` and `bin/configure-keycloak.sh` have run (they
  make the clients `fgv-spexipedia`, `fgv-spexipedia-mcp` and `fgv-spexipedia-service`, and the secrets).
- Check this repository out next to `fgv-infra-deploy` and `spexregister-deploy`.

## 2. Configure

```shell
cp staging.env.example .env        # or production.env.example
bin/init-secrets.sh                # copies the client secrets, generates the rest
nano secrets/cloudflared.env       # staging only: TUNNEL_TOKEN=<token>
mkdir -p data/api/log_data data/media data/uploads data/imports
sudo chown -R 1000:1000 data
```

`bin/init-secrets.sh` copies `fgv-spexipedia` and `fgv-spexipedia-service` from
`fgv-infra-deploy/secrets/clients/`, next to this checkout or one level further up (set `INFRA_DEPLOY` for other
layouts). You can run it again safely.

| Variable | Meaning |
|----------|---------|
| `WEB_HOST` | Spexipedia's hostname; the images are under `/media/` on it |
| `KEYCLOAK_HOST`, `KEYCLOAK_REALM` | The FGV realm |
| `API_IMAGE`, `WEB_IMAGE` | The images to run |
| `*_GRAPHQL_URL` | The other applications' APIs on the shared network, which Spexipedia asks for people (Spexregister), photos (Spexgram) and links (Spexify, Spexflix, Spexarkivet). Each may be missing; its parts of the pages are then left out |
| `*_WEB_URL` | The other applications' addresses, for the application switcher and links |
| `SPEXGRAM_MEDIA_ORIGIN` | `https://` and Spexgram's `MEDIA_HOST`: the pages' Content Security Policy allows its photos and videos; without it, Spexgram's videos do not play |
| `SPEXFLIX_MEDIA_ORIGIN`, `SPEXIFY_MEDIA_ORIGIN`, `ARCHIVE_MEDIA_ORIGIN` | `https://` and Spexflix's `MEDIA_HOST`, Spexify's `API_HOST` and Spexarkivet's `API_HOST`: the Content Security Policy allows the videos, audio and previews that sections of spex pages show (spec 4.2.1). Spexflix's `spexflix-media` must also allow this web's origin (its `SPEXIPEDIA_WEB_URL`) |
| `MEDIA_DIR`                       | The host's folder for the images (default `./data/media`); see *Media on another disk* |
| `API_IMPORT_SAMPLE_DATA` | `true` replaces everything with sample data at every start (refused in `production`) |
| `UMAMI_WEBSITE_ID` | The website's id in Umami (see `fgv-infra-deploy`, *Umami*); empty sends nothing |

## 3. Start

```shell
docker compose up -d
docker compose logs -f spexipedia-api
```

**Sample data comes first.** Spexipedia is the source of spex, categories and tasks. Start it before
`spexregister-deploy`: Spexregister's sample import waits for Spexipedia's change feed. The sample users and their roles
are `fgv-infra-deploy`'s (`bin/seed-users.sh`), so the sample data needs no Keycloak admin client.

**Change recipients.** After a change to base data Spexipedia tells the applications that copy it, as
`fgv-spexipedia-service`. The sample data adds them all; otherwise, in staging and production, run
`bin/seed-recipients.sh` once after the first start. It adds Spexregister, Spexify, Spexflix, Spexgram and Spexarkivet
(service account `fgv-<application>-service`, notify address `http://<application>-api:8080/api/sync/notify`) and
leaves those that exist as they are, so it can be run again. Change or add others under *Administration → Mottagare av
ändringar*. Each also pulls the feed itself every five minutes.

## Staging

`compose.tunnel.yaml` adds `cloudflared`. In the tunnel's public hostnames, route `WEB_HOST` with path `^/media/` to
`http://spexipedia-media:80` first, and `WEB_HOST` to `http://spexipedia-web:3000`. The path is a regular expression
that may match anywhere in the path, so it must start with `^`: `/media/*` also matches the web's fonts under
`/_next/static/media/`, which nginx then refuses. Cache `/media/*` at Cloudflare; the addresses never change for a
file. Route `API_HOST` (no path) to `http://spexipedia-api:8080`, uncached.

Restrict who can reach staging with Cloudflare Access, as `spexregister-deploy`'s README describes (*Cloudflare
Access*): an application for `WEB_HOST`, with an *Allow* policy for the testers. Leave `API_HOST` unprotected, as the
other applications do: other applications and MCP clients (`/api/mcp`, `/.well-known/oauth-protected-resource/*`)
can't complete an Access login, and the API already requires a Keycloak token for everything but public queries.
Production has no Access.

### Media on another disk

`MEDIA_DIR` in `.env` moves the images to another disk or a network share, e.g. `MEDIA_DIR=/mnt/media/fgv/spexipedia`.
Without it they lie in `data/media/`. The database, uploads in progress, imports and logs stay on the local disk;
databases don't belong on a network share.

```shell
sudo mkdir -p /mnt/media/fgv/spexipedia
sudo chown -R 1000:1000 /mnt/media/fgv/spexipedia
```

The containers write as UID 1000. An NFS server may refuse `chown` from root; set the owner on the server then.

Use a folder below the mount point, not the mount point itself. Docker doesn't create a missing `MEDIA_DIR`, so the
containers fail to start when the disk isn't mounted instead of writing to the local disk. Docker doesn't try again by
itself, so let it wait for the mount when the host starts, with `sudo systemctl edit docker`:

```ini
[Unit]
RequiresMountsFor=/mnt/media
```

To move an existing deployment: `docker compose down`, copy with `sudo rsync -aH data/media/ <MEDIA_DIR>/`, set
`MEDIA_DIR`, and `docker compose up -d`. Delete the old folder when everything works.

## Memory

Every application shares the host, so the Java processes have memory limits and MySQL is kept small. The API's Java heap
is half of its memory limit and uses the serial garbage collector, which suits small heaps and gives memory back. An
`OutOfMemoryError` ends the process and Docker starts it again, so look for restarts (`docker compose ps`) and raise the
limit if they happen. MySQL runs without the Performance Schema and the binary log (backups use `mysqldump`), which
halves its memory.

| Variable | Default | Purpose |
|---|---|---|
| `API_MEMORY` | `768m` | The API's memory limit |
| `MYSQL_BUFFER_POOL_SIZE` | `128M` | InnoDB's buffer pool; raise it when the database outgrows it |

## Production

Production's reverse proxy does the same: `/media/` on `WEB_HOST` to `spexipedia-media:80`, the rest to
`spexipedia-web:3000`. Public pages may be cached briefly; pages with a session cookie never. On `API_HOST` it routes
everything to `spexipedia-api:8080`, uncached.

## Backups

- `bin/backup-db.sh` backs up the database with restic, encrypted (kept `BACKUP_KEEP_DAYS`, 14).
- `bin/backup-media.sh` copies the images' originals off the host with restic (`RESTIC_REPOSITORY`,
  `RESTIC_PASSWORD_FILE`). The variants are made again from the originals by the maintenance job *Bildstorlekar*.

Schedule both nightly in cron as `fgv-infra-deploy`'s *Backups with restic* describes. To restore the latest dump:

```shell
restic dump --tag spexipedia-db --path /spexipedia-mysql.sql latest spexipedia-mysql.sql | docker compose exec -T spexipedia-mysql \
  sh -c 'MYSQL_PWD=$(cat /run/secrets/MYSQL_ROOT_PASSWORD) mysql -uroot "$MYSQL_DATABASE"'
```

## Moving `spexipedia.fgv.nu` from the MediaWiki

At M5, when the MediaWiki's content has been migrated (`fgv-spexipedia-migration`), point `spexipedia.fgv.nu` at this
deployment. Old addresses (`/<Title>`, `/index.php?title=<Title>`) are answered with permanent redirects from the
redirect table, kept by admins under *Administration → Omdirigeringar*.
