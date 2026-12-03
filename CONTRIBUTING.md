# Contributing

This repo is the Railway template for cognee, not cognee itself. Product changes go to [topoteretes/cognee](https://github.com/topoteretes/cognee).

## What belongs here

- The two Dockerfiles and the image tags they pin, and the MCP bearer gate in `mcp/`
- Railway deployment docs and the marketplace overview
- `CHANGELOG.md` entries, especially upgrade steps for existing deployers

## Bumping cognee

1. Change the tag in `Dockerfile` to the new `cognee/cognee:<version>`. Check Docker Hub for a matching `cognee/cognee-mcp` tag; if none exists, use the newest `main-<sha>` and update `Dockerfile.mcp`.
2. Read the upstream release notes for schema or variable changes. If existing deployers must act, write it in `CHANGELOG.md`.
3. Deploy the branch to a scratch copy of the template (see `RAILWAY_SETUP.md`) and verify both healthchecks, a 401 on `/mcp` without the token, and a `remember` → `recall` round trip over MCP with it.
4. If template settings or variables change, edit the template in the Railway dashboard before merging.
5. Merge to `main`. Railway notifies deployers.

## Networking policy

Service-to-service traffic uses Railway private domains (`*.railway.internal`). Only `cognee-mcp` has a public domain, and every request to it except `GET /health` needs `Authorization: Bearer MCP_AUTH_TOKEN`. `cognee-api` runs with authentication off, so it must stay private; never give it a domain without also setting `REQUIRE_AUTHENTICATION=true`.
