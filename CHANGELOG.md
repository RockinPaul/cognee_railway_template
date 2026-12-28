# Changelog

## 2026-12-28 — cognee-mcp 1.0.1 behind the same token

- `cognee-mcp` moves from `main-c78a56f` (0.5.9) to `main-8cbd05c` (1.0.1), the same upstream release
  as the API (1.6.19, unchanged). This ends the hold described in the 2026-12-27 entry.
- cognee-mcp 1.0 answers only callers with a credential of the cognee API. The gate now replaces the
  client's `MCP_AUTH_TOKEN` with an API key named `railway-mcp-gate`, which the entrypoint creates on
  its first start for the API's default user and reads back afterwards. No new variable is needed.
- `cognee-mcp` opens its port only after the API answers and accepts that key, so a green MCP
  healthcheck now also proves the connection to the API.

### Upgrading an existing deployment

1. **Tool arguments change.** Datasets are chosen by UUID: `remember(dataset_id=…)` replaces
   `dataset_name`, `recall`/`code_search(dataset_ids=…)` replace `datasets`, `forget(dataset_id=…)`
   replaces `dataset`. Old arguments are refused with "Unexpected keyword argument"; calls without a
   dataset are unaffected. `list_datasets` shows the ids. To start a new named dataset, call
   `create_dataset` through `call_tool` first. Update prompts and scripts that name one.
2. Deployments older than 2026-12-27: upgrade `cognee-api` to 1.6.19 first and follow that entry.
3. Redeploy `cognee-mcp` from this repository's `main`. Endpoint, token and client configuration stay.
4. If you turned on `REQUIRE_AUTHENTICATION` on the API, set `COGNEE_API_KEY` on `cognee-mcp` before
   redeploying. Without it the new container refuses to start and the old one keeps serving.

To go back, redeploy the previous MCP build. The API key it leaves behind is unused and can be
deleted (`GET` and `DELETE /api/v1/auth/api-keys`).

### Rehearsal scope

On Railway, 2026-12-28, in scratch projects only, with an OpenAI-compatible stub service for the LLM
and the 3072-dimensional embeddings:

- **Upgrade path.** A one-click copy of the previous template (API 1.6.19, MCP 0.5.9) had two datasets
  cognified through the API and a memory written through MCP. Both services were then connected to
  this change. The entrypoint logged the created key, both healthchecks passed, and `recall` retrieved the
  old memory. `remember` wrote to the default dataset and, by UUID, to an old one.
- **Fresh install.** `cognee-mcp` waited for the API's first start, created its key, and `remember`,
  `recall`, `list_datasets` and `forget` worked.
- **The gate**, on both copies: no token, a wrong token, lowercase `bearer`, and the API key itself in
  place of the token all got 401; the token got 200.
- **The key.** After another redeploy the same single key was reused. With the key deleted, MCP
  answered 401 until the next restart created a new one. That restart ran `TRANSPORT_MODE=sse`, and
  `/sse` answered 200 with the token and 401 without.
- **A 1.6.11 store in real use** was also upgraded, first on a copy, with its real models. All graph
  nodes, edges and source references were converted, and a set of passage searches returned the same
  results in the same order. Restoring the pre-upgrade database dump and running 1.6.11 on it again
  worked as well.
- An API that requires authentication, a wrong `COGNEE_API_KEY`, hashed keys (`HASH_API_KEY=true`) and an
  API that is still starting were checked against a fake API, not on Railway.

## 2026-12-27 — cognee API 1.6.19; MCP stays at main-c78a56f

- Advances the API from 1.6.11 to 1.6.19 (eight upstream releases). Provider, embedding and storage
  defaults stay unchanged; no variable was added, renamed or made required.
- **The MCP build does not move.** `cognee-mcp` stays at `main-c78a56f` (cognee-mcp 0.5.9). From
  cognee-mcp 1.0.0 the http transport answers only callers that present their own credential of the
  cognee API and checks it with the API on every request, also when the API has authentication off.
  This template gives all clients one shared `MCP_AUTH_TOKEN` and runs the API without accounts, so
  a newer MCP build would answer 401 to every client. MCP 0.5.9 was tested against API 1.6.19 (see
  the rehearsal below).
- Three Alembic revisions (`3cb1c5e71f26` to `5c66d4335e22`: a refresh-token table and two OMP
  stores) and five data migrations run on the API's first start:
  - `postgres_graph_kg_tables` converts the Postgres graph from `graph_node`, `graph_edge` and
    their source-reference tables to the `kg_*` tables, then drops the old tables.
  - `pgvector_bit_indexes` builds a 1-bit HNSW index for every vector collection and drops its
    full-precision index. A search takes three times the wanted hits from the 1-bit index and
    orders them by exact distance.
  - `remove_edge_text_vectors` deletes the `EdgeType_relationship_name` collection, which search no
    longer reads. It cannot be rebuilt without embedding every edge again.
  - `drop_name_keyed_dlt_staging` hands dlt staging over to dataset ids, and
    `drop_stale_chunk_evidence` deletes evidence rows for chunks the graph no longer holds. Both
    had nothing to do in the rehearsal.
- Security fixes in range: the web scraper connects only to addresses it has checked, Playwright
  requests included (1.6.14); auth tokens and API keys are kept out of logs (1.6.16); a clone token
  is kept out of error messages (1.6.13).
- Chunks default to at most 2048 tokens (1.6.17) unless `DEFAULT_CHUNK_SIZE` is set; before, the
  size came from the model's limits. Existing chunks are not cut again.
- The 1.6.12 restriction on databases kept on object stores does not apply: this template keeps
  everything in Postgres.

### Upgrading an existing deployment

1. Take a logical backup of Postgres (and copy `/cognee-storage` out of the API container if you
   need the raw files). The graph conversion drops the old tables and an older API cannot start on
   the new Alembic head, so a rollback is a restore.
2. Redeploy `cognee-api` from this repository's `main`. `cognee-mcp` is unchanged; redeploying it is
   harmless.
3. The API's first start runs the migrations above before it listens. On a large database, raise
   the service's healthcheck timeout (300 seconds by default) before redeploying, so the deployment
   is not failed while the graph conversion and the index rebuild are still running.

### Rehearsal scope

On Railway, 2026-12-27, in scratch projects only, with an OpenAI-compatible stub service for the LLM
and the 3072-dimensional embeddings:

- **Upgrade path.** A one-click copy of the 1.6.11 template had two datasets added and cognified
  through the API (three documents, one shared by both) and a memory written through MCP `remember`
  into a third: 24 graph nodes, 37 edges, pgvector 0.8.7, eight full-precision HNSW indexes. Both
  services were then connected to the update branch. The API logged the three Alembic upgrades and
  all five data migrations (`Converted schema 'public': nodes 24, edges 37, node source refs 30,
  edge source refs 42`), both healthchecks ran and passed, and `/health` reported `1.6.19`.
  Afterwards the database held only `kg_*` graph tables, seven `*_vector_bit_hnsw` indexes and no
  `EdgeType_relationship_name` table. All three datasets and their documents were listed, and
  CHUNKS and GRAPH_COMPLETION searches answered from the old data. Through the MCP gate (anonymous
  401, token 200, the same six tools) `recall` found the pre-upgrade memory, `remember` wrote to a
  new dataset and to an old one, both were recalled, and `forget` deleted a dataset.
- **Fresh install.** A second copy had its database dropped and recreated and the API redeployed at
  this change. It logged `Fresh database: building the schema from the migration chain`, passed its
  healthcheck, and MCP `remember` then `recall` and an API GRAPH_COMPLETION search worked. The
  other copy's token got 401.
- Rollback by backup restore was not repeated.

## 2026-12-03 — MCP behind a bearer token; the API is private

**Security fix.** Until now the MCP endpoint accepted anonymous calls and the API's public domain
answered anonymous requests (`REQUIRE_AUTHENTICATION=false`): anyone who found either URL could read
and write every memory, for example with `GET /api/v1/datasets` on the API domain or an MCP
`recall`/`remember`.

- `cognee-mcp` now runs Caddy 2.11.9 in front of the MCP server. Caddy is the only listener on
  `PORT` and forwards a request only when it carries `Authorization: Bearer MCP_AUTH_TOKEN`
  (exact match: the word `Bearer`, one space, the token); anything else gets 401. The MCP server
  listens on `127.0.0.1:8001` and never receives the token. `GET /health` stays open for Railway's
  healthcheck: the MCP server answers it with a constant `{"status":"ok"}`, and Caddy proxies it, so
  a dead server still fails the check.
- New variable `MCP_AUTH_TOKEN` on `cognee-mcp`, generated per deployment (`${{secret(48)}}`). The
  entrypoint refuses to start if it is empty, shorter than 32 characters, or contains anything but
  `A-Z a-z 0-9 _ -`, and keeps it out of every command line. If either process exits, the container
  exits non-zero and Railway restarts it.
- The template no longer gives `cognee-api` a public domain. `cognee-mcp` reaches it over the
  private network as before (`API_URL`). If you need REST from outside Railway, add a domain **and**
  set `REQUIRE_AUTHENTICATION=true` on `cognee-api`; see the README for the MCP backend credential
  that then needs.
- MCP clients must send the header. See the README for Claude Code, OpenCode and a `curl` check.

### Upgrading an existing deployment

Do these in order. The update only changes `cognee-mcp`; the API image is unchanged.

1. **Before redeploying, add `MCP_AUTH_TOKEN` to `cognee-mcp`** (Variables → New Variable). Enter
   `${{secret(48)}}`, which Railway replaces with a random 48-character value when it saves the
   variable, or any 32+ characters of `A-Z a-z 0-9 _ -` such as the output of
   `openssl rand -hex 32`. Without it the new MCP container refuses to start: the deployment fails
   its healthcheck and Railway keeps the old, open one serving.
2. **Redeploy `cognee-mcp` from this repository's `main`** (accept the template update, or redeploy
   the service). From then on, clients without the header get 401.
3. **Add the header to every MCP client**: `Authorization: Bearer YOUR-MCP-TOKEN`.
4. **Delete `cognee-api`'s public domain** (`cognee-api` → Settings → Networking → delete the
   `*.up.railway.app` domain). MCP keeps working; it never used that domain. Keep a domain only if
   you also set `REQUIRE_AUTHENTICATION=true`.

Stored memory is untouched: the gate sits in front of the same MCP server, API and database.

### Rehearsal scope

On Railway, 2026-12-03, in scratch projects only, with an OpenAI-compatible stub service for the LLM
and 3072-dimensional embeddings:

- **Upgrade path.** A one-click copy of the previous template (open MCP, public API domain) had a
  memory written through MCP, and an anonymous `GET /api/v1/datasets` on its API domain listed it.
  `MCP_AUTH_TOKEN` was then set and `cognee-mcp` switched to this change; the build log showed
  `Starting Healthcheck` and `Healthcheck succeeded`. Anonymous, wrong-token, lowercase `bearer`,
  token-without-scheme, token-in-query-string and token prefix/suffix requests all got 401, on
  `POST`, `GET`, `DELETE` and `OPTIONS /mcp`, `/sse`, `/docs`, `POST /health` and path tricks such as
  `/health/../mcp`. With the token: `initialize` 200 with an `Mcp-Session-Id`, `tools/list` (6 tools),
  the `GET /mcp` SSE stream opened at once and stayed open, and a session id without the token got
  401. The memory written before the switch was recalled, and a new `remember` → `recall` worked.
  After deleting the API domain it answered Railway's 404 and the project had no other public
  domain or TCP proxy.
- **Fresh install.** A one-click copy of the updated template had no API domain and a generated
  48-character `MCP_AUTH_TOKEN`; with this change as the first boot, its own token got 200, the
  upgraded copy's token 401, and `recall` reached the private API.
- **Missing token.** Redeploying the gated MCP without `MCP_AUTH_TOKEN` logged the refusal, failed
  its healthcheck, and left the previous deployment serving. Setting the variable to
  `${{secret(48)}}` stored a random 48-character value.
- **Process checks.** In the running container the token appeared in no process's arguments, and the
  MCP server's environment did not contain it; only Caddy listened on `8080`, the MCP server on
  `127.0.0.1:8001`. Killing the MCP server made the container exit with status 137 and restart.

## 2026-12-02 — cognee 1.6.11 and MCP main-c78a56f

- Advances API 1.6.8 to 1.6.11 and MCP `main-5870f15` to `main-c78a56f`. The MCP build now comes from
  the v1.6.11 release commit itself (its lockfile still pins the cognee library at 1.6.9, which only
  matters outside API mode). Provider, embedding and storage defaults stay unchanged; no variable
  was added, renamed or made required.
- Three migrations run on the API's first start: Alembic `3cb1c5e71f26` (pipeline-run shards),
  `postgres_graph_source_ref_tables` (graph source references move from array columns to their own
  tables, batched) and `reembed_local_default_embedding_model` (a no-op here, since an embedding
  model is configured).
- New pgvector collections are stored as `halfvec`, which needs pgvector 0.7.0 or newer. Existing
  collections keep their `vector` column and are read and searched as before.
- Per-dataset Postgres pools are tighter (`max_overflow` 10, a 360 s wait for a free connection),
  so a burst of concurrent writes fails sooner instead of opening many more connections.
- 1.6.11 refuses, before changing anything, a database last migrated by a release before 1.5 whose
  Postgres graph has documents shared by several datasets; such a database goes through 1.6.10 first.
  Deployments made from this template since 1.5.4 are not affected.

### Upgrading an existing deployment

1. Take a logical backup of Postgres (and copy `/cognee-storage` out of the API container if you
   need the raw files), as for 1.6.8: an older API cannot start on the new Alembic head.
2. Check the pgvector extension version:
   `SELECT extversion FROM pg_extension WHERE extname = 'vector';`. If it is below 0.7.0, run
   `ALTER EXTENSION vector UPDATE;`, or cognee cannot create new collections.
3. Redeploy `cognee-api` and `cognee-mcp` together from this repository's `main`. The API's first
   start runs the migrations above; the source-reference move takes longer on a large graph.

### Rehearsal scope

On Railway, 2026-12-02: one-click deploy of the 1.6.8 template into a scratch project, with an
OpenAI-compatible stub service standing in for the LLM and the 3072-dimensional embeddings. Seven
datasets were added and cognified on 1.6.8 (11 documents, one shared by two datasets; 30 graph
nodes, 32 edges, 37 node and 36 edge source references; pgvector 0.8.7). Both services were then
connected to the update branch. The API logged `Running upgrade e3f1a9c5b7d2 -> 3cb1c5e71f26`,
then `graph_node: ... 37 rows written` and `graph_edge: ... 36 rows written`; both healthchecks
passed and `/health` reported `1.6.11`. Every dataset and document was still listed, per-entity
reference counts were unchanged, CHUNKS and GRAPH_COMPLETION searches answered, MCP `recall`
answered through the API, and a document added afterwards cognified into the new reference tables.
Existing pgvector collections stayed `vector`. Rollback by backup restore was not repeated.

## 2026-11-17 — cognee 1.6.8 and MCP main-5870f15

- Advances API 1.6.6 to 1.6.8 and MCP `main-df2b4fa` to `main-5870f15` together. These are tested
  compatible builds, not the same source commit. Provider, embedding and storage defaults stay unchanged.
- The standard deployment uses Postgres/pgvector, not Ladybug/Kuzu. The flagged Ladybug format
  43→49 conversion therefore does not apply. Its PostgreSQL provenance columns/indexes were already
  present in the old 1.6.6 fixture; the upgrade preserves them rather than introducing them.
- Raw files remain ephemeral without an API volume. Back up Postgres **and** copy `/cognee-storage`
  before replacement if re-ingestion or complete rollback matters; graph/vector/metadata persistence
  is not raw-file persistence. This update adds no storage topology change.
- The 1.6.6 API cannot start on the new Alembic revision `e3f1a9c5b7d2`. Restore a consistent
  pre-upgrade logical backup and the old image pair for rollback; restore raw files as needed.
- API URL/database ingestion opt-ins remain unset. API-mode MCP string uploads are literal text,
  including URLs and DSNs. Use the explicit API source-ingestion route for deliberate fetching;
  never give MCP a credential-bearing DSN. Existing HTTP/database safety checks remain active.
- Corrects the authentication guidance: enabling backend auth and configuring an MCP backend key
  still delegates that key to anonymous MCP callers. Use private MCP exposure or an authenticated
  gateway. `COGNEE_API_KEY` plus the `x-api-key` auth scheme avoids a key in process arguments;
  stable JWT signing configuration is needed if using login tokens across replacement.

### Rehearsal scope

Verified populated old API/MCP → target pair on Linux/amd64 with real PostgreSQL/pgvector.
The initial PG17 matrix was supplemented with the actual Railway source image
`ghcr.io/railwayapp-templates/postgres-ssl:18` (resolved to PostgreSQL 18.6 / pgvector 0.8.7).
That PG18 baseline included two users, four datasets/documents, 16 graph nodes and 19 edges,
including a new write through the old API-mode MCP. Upgrade preserved the complete captured
application rows, vectors, eight provenance columns and six GIN indexes exactly. New writes,
API/MCP searches and full replacement passed; database connections negotiated TLS 1.3 with no
SSL-mode overrides, and the database certificate fingerprint persisted.

A separate logical backup restore into a fresh PG18 test volume, plus the baseline raw archive
and old image pair, restored identities/content, login, searches and new old-version writes.
The separate image-only downgrade failed at the newer Alembic revision; no reverse migration was
invented. Unset/false ingestion refusals, explicit local opt-ins and their safety refusals were
tested; API-mode MCP literal-upload and public-transport delegation behavior were verified directly.
An auth-enabled test variant checked 401s and stable JWT/API-key access across replacement without
changing this template's intentionally unauthenticated defaults.

Model and 3072-dimensional embedding responses came from a controlled local stub, not a paid
provider. No live data, Railway deployment/publication or Ladybug migration was used. The mutable
PG18 source tag was resolved for the rehearsal; it is not a claim about the immutable bits of an
older running production container. Docker's inherited image health probes still target port 8000;
the wrapper serves 8080, so verification used the actual `/health`, API and MCP endpoints rather
than treating Docker's health status as proof.

Earlier entries below are dated historical evidence; their `API_TOKEN` instructions only configure
backend access and must not be read as MCP transport authentication.

## 2026-11 — cognee 1.6.6

- `cognee-api` runs `cognee/cognee:1.6.6` (was 1.6.4). `cognee-mcp` runs `cognee/cognee-mcp:main-df2b4fa`, the v1.6.6 release commit (was `main-f154b32`).
- Security fixes since 1.6.4: prompt file reads are confined to their directory; the visualisation permission check is skipped only for the dataset owner; Cypher search types are off by default; certifi 2026.10.19 and refreshed CA bundles in the image.
- Upstream removed the filesystem session cache backend and moved fastembed models to the Hugging Face cache. This template uses neither: it runs on pgvector with an OpenAI-compatible embedding endpoint.

### Upgrading an existing deployment

Nothing to change. **Back up Postgres first**: 1.6.6 adds three Alembic revisions (pipeline run sessions, embedding token usage, and one that drops `run_info` data), so a rollback to 1.6.4 means restoring the backup. If you relied on Cypher search through the API, it is now opt-in upstream.

## 2026-10 — cognee 1.6.4

- `cognee-api` runs `cognee/cognee:1.6.4` (was 1.5.4). `cognee-mcp` runs `cognee/cognee-mcp:main-f154b32`, the v1.6.4 release commit (was `main-e93a4f0`).
- Security fixes since 1.5.4: the default user no longer gets the public `default_password`; token signing secrets no longer fall back to the public `super_secret`; configuration reads and agent connections are scoped to their owner; Alembic no longer logs the database password. 1.6.4 also stops pgvector searches from selecting the vector column.
- Upstream removed the LanceDB compaction settings and `.env` file loading. This template uses neither: it runs on pgvector and sets everything as service variables.

### Upgrading an existing deployment

Your data stays, and in the default single-user setup (`REQUIRE_AUTHENTICATION=false`) there is nothing to change. **Back up Postgres first**: 1.6.4 adds two Alembic revisions (a dataset-listing index and the capability layer), and 1.5.4 cannot start against a database that has them. Verified locally with the template's variables: a 1.5.4 database with a stored memory upgraded in place, kept its graph, recalled the old memory through `/mcp` and stored a new one.

**If you turned authentication on:**

1. Set `FASTAPI_USERS_JWT_SECRET` on `cognee-api` to a long random value. 1.5.4 signed tokens with the public `super_secret`; 1.6.4 generates a secret at each start when the variable is unset, so tokens stop working on every restart (verified: 200 before a restart, 401 after; with the variable set, 200 after).
2. Log in again and put the new token in `API_TOKEN` on `cognee-mcp`. Tokens signed with `super_secret` are no longer accepted.
3. Change the default user's password if it is still `default_password`. Upgrades keep the password the account already has, and `DEFAULT_USER_PASSWORD` sets one only on an account that has none, so it does not replace the old one.

New deploys create the default user without a password (it cannot log in), so a fresh single-user deploy works unchanged.

## 2026-09 — cognee 1.5.4

**Breaking for existing deployments.** Read "Upgrading" below before applying this update.

- `cognee-api` runs the upstream image `cognee/cognee:1.5.4`. Previously this repo vendored a cognee 1.0.1 fork.
- `cognee-mcp` runs `cognee/cognee-mcp:main-e93a4f0` with Streamable HTTP at `/mcp`. Previously SSE at `/sse`.
- Removed: the vendored `cognee/` and `distributed/` trees, `pyproject.toml`, `uv.lock`, `entrypoint.sh`, `railway-template.json`, `railway.api.toml`, `railway.mcp.toml`, `tests/`, `examples/`.
- `railway.toml` stays for services created before Railway deprecated Config-as-Code. Railway stops reading it on 2026-12-01.
- New deploys default to `openrouter/openai/text-embedding-3-large` embeddings (GA, cheaper) instead of the `gemini-embedding-2-preview` model. **Existing deployments keep their embedding model.** Changing `EMBEDDING_MODEL` invalidates stored vectors and requires re-adding all data.
- New deploys set `GRAPH_DATABASE_NAME` and `VECTOR_DB_NAME`. Optional on existing deployments; they only silence a "falling back to the relational database configuration" warning.

### Upgrading an existing deployment

Your data stays. Railway's update rebuilds only `cognee-api` and `cognee-mcp`; it never touches the Postgres service or its volume.

**Back up Postgres first** (Railway → Postgres service → Backups → Create backup). The update is one-way: once 1.5.4 has migrated the database, the old 1.0.1 image cannot start against it (Alembic aborts with "Can't locate revision") and Railway's deployment rollback still reports success while the API answers 502. Rolling back means restoring the backup, then rolling back the deployment.

1. **Graph tables migrate themselves.** cognee 1.5.4 adds four provenance columns and a `graph_metadata` table to its Postgres graph store. Its startup migration chain does this automatically (`postgres_graph_provenance_columns`, idempotent `ALTER TABLE ... ADD COLUMN IF NOT EXISTS`), and the relational schema migrates through Alembic at the same time. Verified on a 1.0.1 database: 429 nodes and 398 edges survived and were searchable afterwards. No SQL to run.

   Prefer a clean start instead? `DROP TABLE IF EXISTS graph_edge, graph_node, graph_metadata;` and re-add your content, or wipe the Postgres volume. Raw files were never persisted, so `cognify` cannot re-run on old data.
2. **`cognee-mcp` service.** The old template built the API image for this service. Set the variables `RAILWAY_DOCKERFILE_PATH=Dockerfile.mcp`, `TRANSPORT_MODE=http`, and `MCP_DISABLE_DNS_REBINDING_PROTECTION=true` (without it Railway's healthcheck gets HTTP 421 and the deploy fails), generate a public domain, and set the healthcheck path to `/health`. Point MCP clients at `https://<mcp-domain>/mcp`. `TRANSPORT_MODE=sse` at `/sse` still works if you prefer it. `MCP_ALLOWED_HOSTS` and `SERVE_URL` can be removed.
3. **`cognee-api` service.** If `EMBEDDING_API_KEY` is empty, set it to your OpenRouter key (or `${{LLM_API_KEY}}`). The old template said an empty value reuses `LLM_API_KEY`; with `LLM_PROVIDER=custom` it does not, and `add`/`cognify` fail with "Embedding connection test timed out". Optionally rename `ENVIRONMENT` to `ENV` and remove `HOST`; the old name is still accepted and `HOST` was never used.
4. Apply the update, then check `/health` on both services.
