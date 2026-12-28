# Cognee Railway Deployment Template

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/cognee-ai-memory-p-1?referralCode=YqmMB-&utm_medium=integration&utm_source=template&utm_campaign=cognee)

Railway template for [cognee](https://github.com/topoteretes/cognee), the AI memory engine. It deploys:

- `cognee-api`: the cognee backend, from the upstream image `cognee/cognee:1.6.19`. Private: it has no public domain.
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
`Bearer MCP_AUTH_TOKEN`, and replaces that token first, so the MCP server never sees it.
The MCP server listens on `127.0.0.1:8001`, unreachable from outside the container. The one open
path is `GET /health`, which the MCP server answers with a constant `{"status":"ok"}`; Railway's
healthcheck uses it, and a dead MCP server fails it. Responses stream unbuffered, so Streamable
HTTP's SSE replies, the `GET /mcp` stream and the `Mcp-Session-Id` header pass through unchanged.

The entrypoint refuses to start if `MCP_AUTH_TOKEN` is empty, shorter than 32 characters, or
contains anything other than `A-Z`, `a-z`, `0-9`, `_` and `-`; it passes the token to Caddy through
the environment, never on a command line. If either process exits, the container exits non-zero
and Railway restarts it.

From 1.0.0 cognee-mcp answers only callers that present a credential of the cognee API, and checks
it with the API on every request. The gate supplies one: on its first start the entrypoint creates an
API key named `railway-mcp-gate` for the API's default user, which owns everything this template
stores, and it reads the same key back on later starts. All MCP clients therefore act as that one
user. If you delete the key, MCP answers 401 until `cognee-mcp` restarts and creates a new one.

To rotate the token, change `MCP_AUTH_TOKEN` on `cognee-mcp` (for example to the output of
`openssl rand -hex 32`), let it redeploy, and update every client.

### The REST API is private

`cognee-api` has no public domain: `cognee-mcp` reaches it over Railway's private network, and it
runs with `REQUIRE_AUTHENTICATION=false`, so anything that can reach it can read and write every
dataset. If you need REST from outside Railway, add a domain **and** set
`REQUIRE_AUTHENTICATION=true` on `cognee-api` in the same change. The gate can then no longer create
its own key: set `COGNEE_API_KEY` on `cognee-mcp` to an API key of the account MCP should act as.
Without it `cognee-mcp` refuses to start and says so in its log. To use a login token instead, also
set `COGNEE_API_AUTH_SCHEME=bearer`, and a stable random `FASTAPI_USERS_JWT_SECRET` on the API so
tokens stay valid across replacement.

**The API key does not authenticate MCP callers.** The gate presents it for everyone it lets
through; `MCP_AUTH_TOKEN` is what decides who that is.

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

API 1.6.19 and MCP `main-8cbd05c` (cognee-mcp 1.0.1, built from the v1.6.19 release commit) were
tested as a pair; in API mode the MCP server sends every call to `cognee-api`.

**Moving from cognee-mcp 0.5.9 to 1.0.1.** Endpoint, `MCP_AUTH_TOKEN` and client headers stay the
same, and stored memory is untouched. What changes for MCP clients are the tool arguments:

- Datasets are chosen by UUID, not by name. `remember` takes `dataset_id` instead of `dataset_name`,
  `recall` and `code_search` take `dataset_ids` instead of `datasets`, and `forget` takes `dataset_id`
  instead of `dataset`. A call with an old argument fails with "Unexpected keyword argument". The new
  `list_datasets` tool shows the ids. Calls without a dataset work as before.
- `remember` no longer creates a dataset from a name. Call `create_dataset` through `call_tool`
  (`{"name": "create_dataset", "arguments": {"name": "my_project"}}`) and pass the UUID it returns.
- New tools: `list_datasets`, `improve`, `create_session` and `remember_turn`.

Update saved prompts, agent instructions and scripts that name a dataset. If you redeploy both
services, let `cognee-api` finish first: `cognee-mcp` answers only once the API is up.

Moving from 1.6.11 to 1.6.19 runs three Alembic revisions (`3cb1c5e71f26` to `5c66d4335e22`) and
five data migrations on the API's first start. `postgres_graph_kg_tables` converts the Postgres
graph from the `graph_node` / `graph_edge` tables to the `kg_*` tables and then drops the old ones.
`pgvector_bit_indexes` gives every vector collection a 1-bit HNSW index and drops its full-precision
one. `remove_edge_text_vectors` deletes the `EdgeType_relationship_name` collection, which search no
longer reads and which cannot be rebuilt without embedding every edge again.
`drop_name_keyed_dlt_staging` and `drop_stale_chunk_evidence` tidy up staging and evidence rows.
The migrations run before the server listens, so on a large database raise the service's
healthcheck timeout (300 seconds by default) before redeploying. None of this can be undone by
redeploying the old image.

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
1.6.6 API against 1.6.8's with `Can't locate revision identified by 'e3f1a9c5b7d2'`; 1.6.11 moved
the Alembic head to `3cb1c5e71f26`, 1.6.19 to `5c66d4335e22`). Rollback means restoring the untouched
pre-upgrade logical database backup, restoring the raw-file archive if needed, and running both
old images; do not run invented reverse SQL migrations. Coordinate writes while taking/restoring
the backup. The tested logical restore used `pg_restore --clean --if-exists` into a separate fresh
test database, never a live database. See [CHANGELOG.md](CHANGELOG.md) for the rehearsal boundary.

The 1.6.11 → 1.6.19 upgrade was rehearsed on Railway on 2026-12-27: a one-click deploy of the
1.6.11 template with three datasets cognified (a document shared by two of them, one memory written
through MCP `remember`), then both services moved to this release on the same database. The graph
conversion reported 24 nodes and 37 edges; datasets, documents and CHUNKS and GRAPH_COMPLETION
searches survived; and through the MCP gate `recall` found the old memory, `remember` wrote to a
new and to an old dataset, and `forget` deleted a dataset. A second copy had its database emptied
and booted 1.6.19 as a first install. The LLM and embeddings again came from a stub service.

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
- `mcp/Caddyfile`, `mcp/entrypoint.sh`, `mcp/api_key.py`: the bearer-token gate, the two-process entrypoint, and the API key the gate presents
- `railway.toml`: legacy Config-as-Code kept for pre-deprecation deployers until 2026-12-01
- `RAILWAY_SETUP.md`: how the Railway project and template are wired, for maintainers
- `TEMPLATE_OVERVIEW.md`: the marketplace description
- `CHANGELOG.md`: what changed and how to upgrade an existing deployment
