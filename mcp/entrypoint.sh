#!/bin/bash
# Start cognee-mcp on loopback and Caddy in front of it with a bearer token, and supervise both.
#
# Caddy is the gate: it is the only listener on PORT, and it forwards a request only when it carries
# "Authorization: Bearer $MCP_AUTH_TOKEN" (the health probe excepted, see the Caddyfile). It then
# replaces that token with a key of the cognee API, the only credential cognee-mcp accepts.
set -euo pipefail

# Fail closed: without a usable token the MCP endpoint would serve anyone.
token="${MCP_AUTH_TOKEN:-}"
if [ "${#token}" -lt 32 ]; then
  echo "MCP_AUTH_TOKEN is empty or shorter than 32 characters; refusing to serve MCP without" >&2
  echo "  authentication. The template generates one; on an older deployment add it to cognee-mcp" >&2
  echo "  (32+ characters of A-Z a-z 0-9 _ -, e.g. the output of 'openssl rand -hex 32') and redeploy." >&2
  exit 1
fi
# Caddy's header matcher treats a leading or trailing "*" as a wildcard and a quote breaks the
# config, so allow only characters that are literal there. ${{secret(48)}} satisfies this.
case "${token}" in
  *[!A-Za-z0-9_-]*)
    echo "MCP_AUTH_TOKEN may contain only A-Z, a-z, 0-9, '_' and '-'; refusing to start" >&2
    exit 1
    ;;
esac
unset token

export PORT="${PORT:-8080}"
export MCP_INTERNAL_PORT="${MCP_INTERNAL_PORT:-8001}"
if [ "${MCP_INTERNAL_PORT}" = "${PORT}" ]; then
  echo "MCP_INTERNAL_PORT must differ from PORT (${PORT}), which belongs to the gate" >&2
  exit 1
fi
# The gate needs an HTTP transport behind it; stdio would leave Caddy answering 502.
export TRANSPORT_MODE="${TRANSPORT_MODE:-http}"
case "${TRANSPORT_MODE}" in
  http|sse) ;;
  *)
    echo "TRANSPORT_MODE must be http or sse behind the gate, not '${TRANSPORT_MODE}'" >&2
    exit 1
    ;;
esac

# Caddy runs unprivileged with admin and automatic HTTPS off; give it a writable home anyway.
export XDG_CONFIG_HOME=/tmp/caddy XDG_DATA_HOME=/tmp/caddy
if [ -z "${API_URL:-}" ]; then
  echo "API_URL is empty; set it to the private URL of cognee-api, http://cognee-api.railway.internal:8080" >&2
  exit 1
fi
# How the gate's key is presented to the API; both cognee-mcp and the key step read it.
export COGNEE_API_AUTH_SCHEME="${COGNEE_API_AUTH_SCHEME:-x-api-key}"

# A bad config fails the deploy here, not later.
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null

# cognee-mcp: upstream's entrypoint, bound to loopback. Arguments given here come last and win over
# its own --host 0.0.0.0 --port HTTP_PORT. It never receives the token.
export HTTP_PORT="${MCP_INTERNAL_PORT}"
env -u MCP_AUTH_TOKEN /app/entrypoint.sh --host 127.0.0.1 --port "${MCP_INTERNAL_PORT}" &
MCP_PID=$!

# The key cognee-mcp accepts and checks with the API on every request. This waits for the API, so
# the gate opens, and the healthcheck passes, only once the whole chain works.
GATE_API_KEY="$(env -u MCP_AUTH_TOKEN python -I /railway-api-key.py)"
export GATE_API_KEY

# Caddy reads the token and the key from its environment, never from argv.
caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
CADDY_PID=$!
echo "cognee-mcp: ${TRANSPORT_MODE} on 127.0.0.1:${MCP_INTERNAL_PORT}, bearer-token gate on [::]:${PORT}"

shutdown() {
  kill -TERM "${MCP_PID}" "${CADDY_PID}" 2>/dev/null || true
  wait "${MCP_PID}" 2>/dev/null || true
  wait "${CADDY_PID}" 2>/dev/null || true
  exit 0
}
trap shutdown TERM INT

# Either process exiting takes the container down so Railway restarts it, instead of a gate that
# keeps answering 502 for a dead MCP server.
set +e
wait -n "${MCP_PID}" "${CADDY_PID}"
status=$?
echo "cognee-mcp: a supervised process exited (status ${status}); shutting down" >&2
kill "${MCP_PID}" "${CADDY_PID}" 2>/dev/null || true
# Never exit 0 here: the restart policy is ON_FAILURE, which does not restart a clean exit.
if [ "${status}" -eq 0 ]; then status=1; fi
exit "${status}"
