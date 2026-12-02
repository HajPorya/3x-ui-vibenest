#!/bin/sh
set -eu

# VibeNest exposes PORT; upstream 3X-UI reads XUI_PORT.
# Honour an explicit XUI_PORT first, then PORT, then 8080.
XUI_PORT="${XUI_PORT:-${PORT:-8080}}"
case "$XUI_PORT" in
    ''|*[!0-9]*)
        echo "VibeNest entrypoint: XUI_PORT must be an integer from 1 to 65535" >&2
        exit 1
        ;;
esac
if [ "$XUI_PORT" -lt 1 ] || [ "$XUI_PORT" -gt 65535 ]; then
    echo "VibeNest entrypoint: XUI_PORT must be an integer from 1 to 65535" >&2
    exit 1
fi
export XUI_PORT

# VibeNest injects DATABASE_URL for managed PostgreSQL. Upstream expects
# XUI_DB_DSN and XUI_DB_TYPE. Never print the URL: it may contain credentials.
if [ -z "${XUI_DB_DSN:-}" ] && [ -n "${DATABASE_URL:-}" ]; then
    XUI_DB_DSN="$DATABASE_URL"
fi

if [ -n "${XUI_DB_DSN:-}" ]; then
    XUI_DB_TYPE="${XUI_DB_TYPE:-postgres}"
    export XUI_DB_DSN XUI_DB_TYPE
fi

exec /app/DockerEntrypoint.sh "$@"
