"""Print the cognee API key the gate sends for every MCP client that presents MCP_AUTH_TOKEN.

From 1.0.0 cognee-mcp answers only callers with their own credential of the cognee API. The gate
already decides who may call, so it holds one key of the API's default user, which owns everything
a template deployment stores. The key is created on the first start and read back afterwards.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request

KEY_NAME = "railway-mcp-gate"
MASKED = "************"  # what the API returns instead of a key when it runs with HASH_API_KEY=true
API_URL = os.environ["API_URL"].rstrip("/")


def log(message):
    print(f"cognee-mcp: {message}", file=sys.stderr, flush=True)


def fail(message):
    log(message)
    sys.exit(1)


def call(method, path, headers=None, body=None):
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(API_URL + path, data=data, method=method, headers=headers or {})
    if data is not None:
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, None


def call_when_up(method, path, headers=None):
    """The API migrates its database before it listens, so wait for it as long as that takes."""
    attempt = 0
    while True:
        try:
            status, answer = call(method, path, headers)
            if status < 500:
                return status, answer
            problem = f"HTTP {status}"
        except (OSError, ValueError) as error:
            problem = type(error).__name__
        if attempt % 10 == 0:
            log(f"waiting for the cognee API at {API_URL} ({problem})")
        attempt += 1
        time.sleep(3)


def credential_header(key):
    if os.environ.get("COGNEE_API_AUTH_SCHEME", "").strip().lower() == "x-api-key":
        return {"X-Api-Key": key}
    return {"Authorization": f"Bearer {key}"}


key = os.environ.get("COGNEE_API_KEY", "").strip()
if not key:
    status, keys = call_when_up("GET", "/api/v1/auth/api-keys")
    if status in (401, 403):
        fail("the cognee API requires authentication: set COGNEE_API_KEY on cognee-mcp to one of its API keys")
    if status != 200:
        fail(f"could not list the cognee API's keys (HTTP {status})")
    for entry in keys:
        if entry["name"] != KEY_NAME:
            continue
        if entry["key"] != MASKED:
            key = entry["key"]
            break
        # Only its hash is stored, so it cannot be read back: replace it.
        call("DELETE", f"/api/v1/auth/api-keys/{entry['id']}")
    if not key:
        status, created = call("POST", "/api/v1/auth/api-keys", body={"name": KEY_NAME})
        if status != 200:
            fail(f"could not create a cognee API key for the gate (HTTP {status})")
        key = created["key"]
        log(f"created the cognee API key '{KEY_NAME}'")

status, _ = call_when_up("GET", "/api/v1/users/me", credential_header(key))
if status != 200:
    fail(f"the cognee API refuses the gate's credential (HTTP {status}); check COGNEE_API_KEY and COGNEE_API_AUTH_SCHEME")
print(key)
