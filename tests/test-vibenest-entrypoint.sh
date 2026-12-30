#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' 0 HUP INT TERM

STUB="$TMP/upstream-entrypoint.sh"
cat > "$STUB" <<'STUB_EOF'
#!/bin/sh
set -eu
: "${CAPTURE_FILE:?CAPTURE_FILE is required}"
printf '%s\n' "${XUI_PORT-}" "${XUI_DB_TYPE-}" "${XUI_DB_DSN-}" > "$CAPTURE_FILE"
STUB_EOF
chmod +x "$STUB"

# Keep the production entrypoint unchanged while redirecting its final exec to
# a capture stub. Values are written only to a temporary file, never CI logs.
sed "s|/app/DockerEntrypoint.sh|$STUB|" "$ROOT/vibenest-entrypoint.sh" > "$TMP/entrypoint.sh"
chmod +x "$TMP/entrypoint.sh"

run_case() {
    name=$1
    shift
    CAPTURE_FILE="$TMP/$name" env -i PATH="$PATH" CAPTURE_FILE="$TMP/$name" "$@" "$TMP/entrypoint.sh"
}

assert_line() {
    file=$1
    line=$2
    expected=$3
    actual=$(sed -n "${line}p" "$file")
    if [ "$actual" != "$expected" ]; then
        echo "FAIL: $file line $line did not match expected value" >&2
        exit 1
    fi
}

run_case defaults
assert_line "$TMP/defaults" 1 "8080"
assert_line "$TMP/defaults" 2 ""
assert_line "$TMP/defaults" 3 ""

run_case managed-postgres PORT=3000 DATABASE_URL='postgresql://ci-user@db.invalid/app?sslmode=require'
assert_line "$TMP/managed-postgres" 1 "3000"
assert_line "$TMP/managed-postgres" 2 "postgres"
assert_line "$TMP/managed-postgres" 3 'postgresql://ci-user@db.invalid/app?sslmode=require'

run_case explicit-port PORT=3000 XUI_PORT=8443
assert_line "$TMP/explicit-port" 1 "8443"

if run_case invalid-port PORT=70000 2>/dev/null; then
    echo "FAIL: out-of-range PORT was accepted" >&2
    exit 1
fi

run_case explicit-dsn-default-type XUI_DB_DSN='postgres://explicit@db.invalid/xui'
assert_line "$TMP/explicit-dsn-default-type" 2 "postgres"
assert_line "$TMP/explicit-dsn-default-type" 3 'postgres://explicit@db.invalid/xui'

run_case explicit-database DATABASE_URL='postgres://ignored@db.invalid/app' XUI_DB_DSN='postgres://explicit@db.invalid/xui' XUI_DB_TYPE=sqlite
assert_line "$TMP/explicit-database" 1 "8080"
assert_line "$TMP/explicit-database" 2 "sqlite"
assert_line "$TMP/explicit-database" 3 'postgres://explicit@db.invalid/xui'

echo "VibeNest entrypoint tests passed."
