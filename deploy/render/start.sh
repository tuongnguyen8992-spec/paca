#!/bin/bash
# Starts every Paca process in one container. If any of them exits, the
# container exits too, so Render restarts it instead of serving a half-dead app.
set -euo pipefail

: "${DATABASE_URL:?DATABASE_URL is required}"
: "${JWT_SECRET:?JWT_SECRET is required}"
: "${ADMIN_PASSWORD:?ADMIN_PASSWORD is required (at least 8 characters)}"
: "${ENCRYPTION_SEED:?ENCRYPTION_SEED is required}"

# Optional: keep Paca in its own database on a shared Postgres server.
# DATABASE_URL points at the server; PACA_DB_NAME is created there if missing.
if [ -n "${PACA_DB_NAME:-}" ]; then
  [[ "$PACA_DB_NAME" =~ ^[a-z][a-z0-9_]*$ ]] || { echo "render: invalid PACA_DB_NAME" >&2; exit 1; }
  exists="$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -tAc "SELECT 1 FROM pg_database WHERE datname='$PACA_DB_NAME'")"
  if [ "$exists" != 1 ]; then
    psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -qc "CREATE DATABASE $PACA_DB_NAME"
    echo "render: created database $PACA_DB_NAME"
  fi
  query=""; case "$DATABASE_URL" in *\?*) query="?${DATABASE_URL#*\?}" ;; esac
  base="${DATABASE_URL%%\?*}"
  export DATABASE_URL="${base%/*}/$PACA_DB_NAME$query"
fi

GATEWAY_PORT="${PORT:-10000}"
export PUBLIC_URL="${PUBLIC_URL:-${RENDER_EXTERNAL_URL:-http://localhost:$GATEWAY_PORT}}"

# Paca needs 64 hex characters; Render generates base64, so derive a stable key.
ENCRYPTION_KEY="$(printf %s "$ENCRYPTION_SEED" | sha256sum | cut -c1-64)"
export ENCRYPTION_KEY
export AI_AGENT_INTERNAL_KEY="${AI_AGENT_INTERNAL_KEY:-$ENCRYPTION_KEY}"
export AI_AGENT_URL="${AI_AGENT_URL:-http://127.0.0.1:9}"
export REDIS_URL="${REDIS_URL:-redis://127.0.0.1:6379/0}"
export COOKIE_SECURE="${COOKIE_SECURE:-true}"

# Without R2 the app still starts; only file uploads fail.
if [ -z "${STORAGE_ENDPOINT:-}" ]; then
  echo "render: no STORAGE_ENDPOINT, file uploads are off"
  export STORAGE_PROVIDER=s3 STORAGE_ENDPOINT=127.0.0.1:9
  export STORAGE_ACCESS_KEY_ID=unset STORAGE_SECRET_ACCESS_KEY=unset
  export PLUGINS_STORE=local
fi
export PLUGINS_STORE="${PLUGINS_STORE:-local}"

export PLUGINS_WASM_DIR=/plugins PLUGINS_FRONTEND_DIR=/var/www/plugins
export PLUGINS_MCP_DIR=/var/www/plugins-mcp PLUGINS_SKILLS_DIR=/var/www/plugins-skills
mkdir -p "$PLUGINS_WASM_DIR" "$PLUGINS_FRONTEND_DIR" "$PLUGINS_MCP_DIR" "$PLUGINS_SKILLS_DIR"
chown -R app:app /plugins /var/www

valkey-server --bind 127.0.0.1 --save "" --appendonly no \
  --maxmemory 48mb --maxmemory-policy noeviction &
# 8080 is taken by the gateway's internal plugin port, so the API uses 8081.
PORT=8081 GOMEMLIMIT="${GOMEMLIMIT:-160MiB}" su-exec app:app /app/api &
(cd /realtime && PORT=3001 NODE_ENV=production API_URL=http://127.0.0.1:8081 \
  CORS_ORIGINS="$PUBLIC_URL" exec su-exec bun:bun bun --smol run src/index.ts) &
SITE_ADDRESS=":$GATEWAY_PORT" API_UPSTREAM=127.0.0.1:8081 WEB_UPSTREAM=127.0.0.1:3000 \
  REALTIME_UPSTREAM=127.0.0.1:3001 AGENT_RUNNER_UPSTREAM=127.0.0.1:9 \
  STORAGE_UPSTREAM=127.0.0.1:9 \
  caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &

wait -n
echo "render: a process exited, stopping the container" >&2
exit 1
