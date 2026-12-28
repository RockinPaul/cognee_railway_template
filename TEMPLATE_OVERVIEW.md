# Deploy and Host Cognee AI Memory Platform with MCP on Railway

Cognee AI Memory Platform with MCP combines a Cognee backend, durable Postgres + pgvector storage,
and an MCP service so AI tools can store, structure, and retrieve memory across sessions. The template
runs API 1.6.19 with MCP 1.0.1, OpenRouter-backed models and Streamable HTTP. The MCP
endpoint is the only public URL, and every MCP request must carry the header
`Authorization: Bearer YOUR-MCP-TOKEN`; the token is `MCP_AUTH_TOKEN`, generated for each deployment
on the `cognee-mcp` service. The backend API has no public domain and is reached only over Railway's
private network.

## About Hosting Cognee AI Memory Platform with MCP

Hosting this template deploys three connected services: `cognee-api` as the backend, `cognee-mcp`
as the MCP layer, and PostgreSQL as the shared relational, graph, and vector store. Inside the MCP
container, Caddy is the only public listener and rejects any request without the bearer token with
401; the MCP server itself listens on loopback. The MCP service reaches the backend over private
networking. The single-user stack supports ingestion, Cognify, search and MCP access; supply an
OpenRouter API key, which embeddings reuse unless `EMBEDDING_API_KEY` is set separately.

## Common Use Cases

- Give AI coding assistants persistent project memory across sessions through MCP
- Build a private knowledge graph and vector memory backend for internal AI workflows
- Store, structure, and retrieve context from documents, notes, and development artifacts

## Dependencies for Cognee AI Memory Platform with MCP Hosting

- An OpenRouter API key for LLM access
- PostgreSQL with pgvector support (provisioned by the template)

### Deployment Dependencies

- [Cognee docs](https://docs.cognee.ai/)
- [Cognee MCP quickstart](https://docs.cognee.ai/cognee-mcp/mcp-quickstart)
- [Railway template docs](https://docs.railway.com/templates/create)
- [OpenCode config schema](https://opencode.ai/config.json)
- [Template repository and client setup](https://github.com/RockinPaul/cognee_railway_template)

### Implementation Details

The template deploys:
- `cognee-api` from the upstream image `cognee/cognee:1.6.19` with a `/health` healthcheck, private
  (no public domain, `REQUIRE_AUTHENTICATION=false`)
- `cognee-mcp` from the upstream `cognee/cognee-mcp` image in API mode, public at `/mcp` behind a
  Caddy 2.11.9 bearer-token gate; only `GET /health` (a constant `{"status":"ok"}`) is open, for
  Railway's healthcheck. The server refuses to start if `MCP_AUTH_TOKEN` is shorter than 32
  characters. cognee-mcp 1.0 also wants a cognee API credential; the gate creates one API key and
  presents it, so clients need only the token
- `Postgres` as the shared persistence layer for relational, graph, and vector data. Upstream cognee labels its Postgres graph adapter demo-grade and recommends a graph-native store such as Neo4j for heavy production workloads; this template favors one database over that.

Copy the token from `cognee-mcp` → Variables → `MCP_AUTH_TOKEN`. Example OpenCode MCP
configuration, reading it from the `COGNEE_MCP_TOKEN` environment variable:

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

Claude Code: `claude mcp add --transport http cognee https://YOUR-MCP-DOMAIN.up.railway.app/mcp --header "Authorization: Bearer YOUR-MCP-TOKEN"`

Need the REST API from outside Railway? Add a domain to `cognee-api` **and** set
`REQUIRE_AUTHENTICATION=true` on it in the same change; then set `COGNEE_API_KEY` on `cognee-mcp`
(see the README). A public API domain with authentication off exposes every dataset.

**Upgrading an older deployment?** If `cognee-mcp` has no `MCP_AUTH_TOKEN` variable, its endpoint
is open to anyone: set the variable before you redeploy it (without it the new MCP server refuses to
start), then add the header to every MCP client. If `cognee-api` has a public domain, delete it.
Steps are in the [changelog](https://github.com/RockinPaul/cognee_railway_template/blob/main/CHANGELOG.md).

### Upgrading the API/MCP pair

From MCP 0.5.9 to 1.0.1 the endpoint and token stay the same, but tools choose datasets by UUID
(`dataset_id`, `dataset_ids`) instead of by name; `list_datasets` shows the ids.

Back up Postgres and retain the old image pair before updating. If raw files are needed for
re-ingestion or rollback, also archive `/cognee-storage` from the old API container: the standard
template has no API volume. Graph, vectors and metadata remain in Postgres, while raw files are
lost on API replacement. The standard graph provider is Postgres, so the Ladybug format change
does not apply. Image-only downgrade fails on a newer Alembic revision; rollback requires restoring
the pre-upgrade database backup and old images, plus raw files when needed. Version 1.6.11 stores
new vector collections as `halfvec` and needs pgvector 0.7.0 or newer; the README shows how to check
an older database. Version 1.6.19 converts the Postgres graph to new tables and replaces the vector
indexes on its first start; neither can be undone by redeploying the old image. See the
[upgrade and rehearsal details](https://github.com/RockinPaul/cognee_railway_template/blob/main/CHANGELOG.md).

Leave `ALLOW_HTTP_REQUESTS` and `ALLOW_DATABASE_INGESTION` unset unless deliberately enabling
source ingestion on the API service. Explicit true still rejects private HTTP targets and Cognee's
own database. API-mode MCP `remember(data=...)` uploads strings as literal text rather than fetching
URLs/databases; never put a credential-bearing DSN in it. Use the HTTP API's explicit `raw_data`
route for source ingestion. No ingestion opt-in, embedding change or storage-topology change is
silently enabled by this update.

The 1.6.11 → 1.6.19 upgrade was rehearsed on Railway: a populated 1.6.11 deployment of this
template moved to the new API on the same database, its graph converted in full, and its datasets,
documents and searches survived, with new writes working through the API and MCP. A first install
on an empty database was checked too. Model and 3072-dimensional embedding replies came from a stub
service; no paid provider was used.

## Why Deploy Cognee AI Memory Platform with MCP on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying Cognee AI Memory Platform with MCP on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.
