#!/usr/bin/env bash
# verify-migrate.sh (0052) — prove `pnpm migrate` (what railway.json actually runs
# as its start command) applies BOTH migrations to an empty database.
#
# This exists because a hand-written migration is invisible to drizzle-kit unless
# it is also registered in drizzle/meta/_journal.json. Applying the .sql directly
# with psql — which verify-corpus.sh does — would pass even when the journal entry
# is missing, and production would then silently skip the corpus tables.
set -euo pipefail

PGBIN="${PGBIN:-$(brew --prefix postgresql@14 2>/dev/null)/bin}"
[ -x "$PGBIN/initdb" ] || PGBIN="$(dirname "$(command -v initdb)")"
PORT="${PORT:-55433}"
DATA="${TMPDIR:-/tmp}/am-migrate-verify-$$"
SOCK="${TMPDIR:-/tmp}"

cd "$(dirname "$0")/.."

cleanup() {
	"$PGBIN/pg_ctl" -D "$DATA" stop -m immediate >/dev/null 2>&1 || true
	rm -rf "$DATA"
}
trap cleanup EXIT

echo "▸ starting a throwaway cluster on :$PORT"
"$PGBIN/initdb" -D "$DATA" -U postgres >/dev/null
"$PGBIN/pg_ctl" -D "$DATA" -o "-p $PORT -k $SOCK -c listen_addresses=''" \
	-l "$DATA/server.log" start >/dev/null
for _ in $(seq 1 30); do
	"$PGBIN/pg_isready" -p "$PORT" -h "$SOCK" >/dev/null 2>&1 && break
	sleep 0.5
done
"$PGBIN/psql" -p "$PORT" -h "$SOCK" -U postgres -q -c "CREATE DATABASE migrate_verify;"

echo "▸ running the real start-command migration step"
export DATABASE_URL="postgresql://postgres@localhost:$PORT/migrate_verify?host=$SOCK"
pnpm migrate

PSQL="$PGBIN/psql -p $PORT -h $SOCK -U postgres -d migrate_verify -t -A -v ON_ERROR_STOP=1"
fail() { echo "  ✗ $1"; exit 1; }

for t in entitlements audit_events contributions cells; do
	n=$($PSQL -c "SELECT to_regclass('public.$t') IS NOT NULL;")
	[ "$n" = "t" ] || fail "table $t was not created — is it in _journal.json?"
	echo "  ✓ $t exists"
done
for v in publishable_reason_by_hour publishable_app_by_reason publishable_deliberation; do
	n=$($PSQL -c "SELECT count(*) FROM pg_views WHERE viewname = '$v';")
	[ "$n" = "1" ] || fail "view $v was not created"
	echo "  ✓ $v exists"
done
n=$($PSQL -c "SELECT count(*) FROM pg_roles WHERE rolname = 'am_corpus';")
[ "$n" = "1" ] || fail "role am_corpus was not created"
echo "  ✓ am_corpus role exists"

# Idempotence: Railway runs `pnpm migrate` on EVERY boot, so a second run must be
# a no-op rather than an error that crash-loops the service.
echo "▸ re-running migrate (Railway does this on every boot)"
pnpm migrate
echo "  ✓ second run is a no-op"

echo ""
echo "✅ migrations verified through the real start command"
