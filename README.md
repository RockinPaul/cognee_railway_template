# Cognee Railway Deployment Template

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/cognee-ai-memory-p-1?referralCode=YqmMB-&utm_medium=integration&utm_source=template&utm_campaign=cognee)

Railway template for [cognee](https://github.com/topoteretes/cognee), the AI memory engine. It deploys:

- `cognee-api`: the cognee backend, from the upstream image `cognee/cognee:1.6.11`. Private: it has no public domain.
- `cognee-mcp`: the cognee MCP server in API mode, public with Streamable HTTP at `/mcp`, behind a bearer-token gate
- `Postgres`: one managed Postgres with pgvector for relational, graph, and vector storage

This repo holds only what Railway needs: thin Dockerfiles over the upstream images, the MCP gate (`mcp/`), and docs. Cognee itself is not vendored here.

## Connect an MCP client

After deploy, open the `cognee-mcp` service and copy two things:

- its public domain: the endpoint is `https://YOUR-MCP-DOMAIN.up.railway.app/mcp`
- Variables → `MCP_AUTH_TOKEN`: a 48-character token generated for your deployment

Every request must carry the header `Authorization: Bearer YOUR-MCP-TOKEN` (the word `Bearer`, one
space, then the token). Without it, or with a wrong token, the endpoint answers 401.

Claude Code:

```bash
claude mcp add --transport http cognee https://YOUR-MCP-DOMAIN.up.railway.app/mcp \
  --header "Authorization: Bearer YOUR-MCP-TOKEN"
```

OpenCode, reading the token from the `COGNEE_MCP_TOKEN` environment variable:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "cognee": {
      "type": "remote",
      "url": "https://YOUR-MCP-DOMAIN.up.railway.app/mcp",
      "enabled": true,
      "headers": { "Authorization": "Bearer {env:COGNEE_MCP_TOKEN}" }
    }
  }
}
```

Other clients that speak Streamable HTTP take the same URL plus a headers map, usually
`"headers": { "Authorization": "Bearer YOUR-MCP-TOKEN" }`. Check by hand:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://YOUR-MCP-DOMAIN.up.railway.app/mcp \
  -H "Authorization: Bearer $COGNEE_MCP_TOKEN" -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"1"}}}'
# 200 with the token, 401 without it
```

Prefer the legacy SSE transport? Set `TRANSPORT_MODE=sse` on `cognee-mcp` and use `/sse` instead,
with the same header.

### How the gate works

Caddy 2.11.9 runs inside the `cognee-mcp` container as the only listener on `PORT` (8080). It
forwards a request to the MCP server only when the `Authorization` header is exactly
`Bearer MCP_AUTH_TOKEN`, and strips the header first, so the MCP server never sees the token.
The MCP server listens on `127.0.0.1:8001`, unreachable from outside the container. The one open
path is `GET /health`, which the MCP server answers with a constant `{"status":"ok"}`; Railway's
healthcheck uses it, and a dead MCP server fails it. Responses stream unbuffered, so Streamable
HTTP's SSE replies, the `GET /mcp` stream and the `Mcp-Session-Id` header pass through unchanged.

The entrypoint refuses to start if `MCP_AUTH_TOKEN` is empty, shorter than 32 characters, or
contains anything other than `A-Z`, `a-z`, `0-9`, `_` and `-`; it passes the token to Caddy through
the environment, never on a command line. If either process exits, the container exits non-zero
and Railway restarts it.

To rotate the token, change `MCP_AUTH_TOKEN` on `cognee-mcp` (for example to the output of
`openssl rand -hex 32`), let it redeploy, and update every client.

### The REST API is private

`cognee-api` has no public domain: `cognee-mcp` reaches it over Railway's private network, and it
runs with `REQUIRE_AUTHENTICATION=false`, so anything that can reach it can read and write every
dataset. If you need REST from outside Railway, add a domain **and** set
`REQUIRE_AUTHENTICATION=true` on `cognee-api` in the same change. MCP then needs a backend
credential as well: use `COGNEE_API_KEY` and `COGNEE_API_AUTH_SCHEME=x-api-key` on `cognee-mcp`,
which keeps the key out of process arguments, unlike the entrypoint's `API_TOKEN` CLI argument. If
using JWTs, also set a stable random `FASTAPI_USERS_JWT_SECRET` on the API so tokens remain valid
across replacement.

**A backend credential does not authenticate MCP callers.** The MCP server hands its configured
backend credential to whoever calls it; `MCP_AUTH_TOKEN` at the gate is what decides who that is.

## Variables you must provide

- `LLM_API_KEY`: an OpenRouter key for the LLM.
- `MCP_AUTH_TOKEN` on `cognee-mcp`: nothing to type, the template generates it (`${{secret(48)}}`). MCP clients send it as `Authorization: Bearer YOUR-MCP-TOKEN`.
- `EMBEDDING_API_KEY`: defaults to `${{LLM_API_KEY}}` in the template. Override it only if embeddings use a different key. Do not leave it empty: with `LLM_PROVIDER=custom` cognee does not fall back to the LLM key, and ingestion fails with an embedding connection timeout.

Defaults: LLM `openrouter/openai/gpt-4o-mini`, embeddings `openrouter/openai/text-embedding-3-large` with 3072 dimensions. Single-user mode: `ENABLE_BACKEND_ACCESS_CONTROL=false`, `REQUIRE_AUTHENTICATION=false`.

**Cheaper LLM.** `LLM_MODEL=openrouter/deepseek/deepseek-v4-flash` was tested with this template and cuts output cost by about 70% versus `gpt-4o-mini`. Your notes are the payload sent to the model provider, so check the provider routing and data-retention policy in your OpenRouter account before switching a memory store to it.

Changing `EMBEDDING_MODEL` on a running deployment invalidates every stored vector. Pick it before adding data, or re-add everything after.

## How it fits together

- `cognee-mcp` reaches `cognee-api` over Railway private networking: `API_URL=http://cognee-api.railway.internal:8080`. Only `cognee-mcp` has a public domain.
- Both services read every Postgres setting as `${{Postgres.*}}` references, so no credentials are typed in.
- `GRAPH_DATABASE_PROVIDER=postgres` keeps the whole stack on one database. Upstream labels this adapter demo-grade and recommends a graph-native store such as Neo4j for production workloads.
- There is no volume on `cognee-api`. Uploaded raw files live in the container and are lost on redeploy. Graph, vectors, and metadata persist in Postgres. If you add a volume at `/cognee-storage`, the image runs as uid 1000, so also set `RAILWAY_RUN_UID=0`.

## Upgrading cognee

Upgrade API and MCP together: API 1.6.11 and MCP `main-c78a56f` were tested as a pair. Both are
built from the v1.6.11 release commit, although the MCP package's own lockfile still pins the cognee
library at 1.6.9 (its log says so); in API mode the MCP server sends every call to `cognee-api`.

Moving from 1.6.8 to 1.6.11 runs three new migrations on the API's first start. Alembic adds a
pipeline-run shards table. `postgres_graph_source_ref_tables` moves each graph node's and edge's
source references out of array columns into `graph_node_source_ref` / `graph_edge_source_ref`
tables, in batches; on a large graph this is the slow part of the first start.
`reembed_local_default_embedding_model` does nothing here, because an embedding model is configured.
New vector collections are stored as `halfvec`, which needs pgvector 0.7.0 or newer; existing
collections keep their `vector` column. The template's `postgres-ssl:18` image ships a newer pgvector,
but the extension version is fixed when it is created, so check an old database with
`SELECT extversion FROM pg_extension WHERE extname = 'vector';` and run
`ALTER EXTENSION vector UPDATE;` if it is below 0.7.0.

A database last migrated by a cognee release before 1.5 whose Postgres graph has documents that
several datasets share is refused by 1.6.11 before anything changes (the API logs which release to
go through): deploy 1.6.10 first, let it migrate, then 1.6.11. Databases that already ran 1.5 or
later, including every deployment of this template since 1.5.4, are not affected.

The standard template uses Postgres for relational/graph data and pgvector for vectors, with
3072-dimensional embeddings. **The Ladybug storage-format change is inapplicable to this layout**;
do not run a Ladybug/Kuzu migration against it. Check any custom backend override separately.

Before applying the pair, take a consistent Postgres backup and retain both old image identities.
For re-ingestion or full rollback, also copy `/cognee-storage` out of the old API container: there is
no API volume by default. Replacing the API loses raw uploaded/text files while Postgres graph,
vectors and metadata remain searchable. A database backup alone does not recover those raw files.

**Image-only downgrade is not supported.** An older API fails against an upgraded schema (the
1.6.6 API against 1.6.8's with `Can't locate revision identified by 'e3f1a9c5b7d2'`; 1.6.11 moves
the Alembic head to `3cb1c5e71f26`). Rollback means restoring the untouched
pre-upgrade logical database backup, restoring the raw-file archive if needed, and running both
old images; do not run invented reverse SQL migrations. Coordinate writes while taking/restoring
the backup. The tested logical restore used `pg_restore --clean --if-exists` into a separate fresh
test database, never a live database. See [CHANGELOG.md](CHANGELOG.md) for the rehearsal boundary.

The 1.6.8 → 1.6.11 upgrade was rehearsed on Railway: a one-click deploy of the 1.6.8 template
with seven datasets cognified (a document shared by two datasets, entities referenced from
several documents), then both services moved to 1.6.11 on the same database. The migrations moved
all 37 node and 36 edge source references into the new tables, datasets, documents and searches
survived, and new documents cognified and were searchable through the API and MCP `recall`. The
LLM and the 3072-dimensional embeddings came from an OpenAI-compatible stub service in the scratch
project, not a paid provider. The 1.6.8 rehearsal before it also covered logical backup/raw-file
restoration with the old images; that was not repeated for 1.6.11.

### Ingestion choices

Leave `ALLOW_HTTP_REQUESTS` and `ALLOW_DATABASE_INGESTION` unset unless the operator deliberately
needs those sources. On `cognee-api`, unset/false refuses direct API URL/repository fetching and
database connection-string ingestion; local server file paths also require their separate opt-in.
Explicit `ALLOW_HTTP_REQUESTS=false` additionally disables outbound connector operations. Explicit
true does not bypass safety checks: private HTTP addresses and Cognee's own database server remain
refused. Model/embedding provider calls still use their configured endpoints.

For source ingestion, submit the HTTP API's explicit `raw_data` payload and set the relevant
opt-in on **the API service**, not only on MCP. API-mode MCP `remember(data=...)` in this pinned build
uploads non-file strings as literal text: URLs and DSNs are stored, not fetched. Enabling the API
opt-ins does not change that upload behavior. **Never hand a credential-bearing DSN to `remember`**;
it would become a document. SDK/direct-mode defaults are not evidence of API-mode behavior.

## Files

- `Dockerfile`: `cognee-api` image
- `Dockerfile.mcp`: `cognee-mcp` image with the Caddy gate, selected on that service by `RAILWAY_DOCKERFILE_PATH=Dockerfile.mcp`
- `mcp/Caddyfile`, `mcp/entrypoint.sh`: the bearer-token gate and the two-process entrypoint
- `railway.toml`: legacy Config-as-Code kept for pre-deprecation deployers until 2026-12-01
- `RAILWAY_SETUP.md`: how the Railway project and template are wired, for maintainers
- `TEMPLATE_OVERVIEW.md`: the marketplace description
- `CHANGELOG.md`: what changed and how to upgrade an existing deployment
