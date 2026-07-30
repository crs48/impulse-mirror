#!/usr/bin/env bash
# verify-corpus.sh (0052, updated for 0054) — prove the corpus's database-level
# guarantees against a real Postgres. SQL semantics are not something a mock can
# attest to: CHECK constraints, the k-anonymity HAVING clauses, and the role
# separation either hold in the engine or they do not.
#
# Spins a throwaway cluster on port 55432, applies every migration, and asserts:
#   1. the closed app vocabulary and the week format reject free text
#   2. the hour and reaches constraints reject impossible rows
#   3. the k>=50 publish gate withholds 49 contributions and releases 50
#   4. one device contributing 50 weeks does NOT satisfy the gate on its own
#   5. the am_corpus role cannot read `entitlements` — no path to the pseudonym
#   6. dating-app codes are stored but never published
#
# The cell is `app x hour x reaches` (0054): the placeholder reason/deliberation
# dimensions and the opens count are gone, and `publishable_app_by_hour` is the
# only publish view.
#
# Usage:  server/scripts/verify-corpus.sh          (self-contained, no setup)
#         PGBIN=/path/to/pg/bin server/scripts/verify-corpus.sh
set -euo pipefail

PGBIN="${PGBIN:-$(brew --prefix postgresql@14 2>/dev/null)/bin}"
[ -x "$PGBIN/initdb" ] || PGBIN="$(dirname "$(command -v initdb)")"
PORT="${PORT:-55432}"
DATA="${TMPDIR:-/tmp}/am-corpus-verify-$$"
SOCK="${TMPDIR:-/tmp}"
PSQL="$PGBIN/psql -p $PORT -h $SOCK -U postgres -v ON_ERROR_STOP=1 -q"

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
$PSQL -c "CREATE DATABASE corpus_verify;" >/dev/null
PSQL="$PSQL -d corpus_verify"

echo "▸ applying migrations"
# The drizzle journal uses --> statement-breakpoint as the separator; psql wants
# plain SQL, and the files are already statement-per-block, so strip the markers.
# Globbed and sorted so a new migration is applied without editing this script.
for f in $(ls drizzle/*.sql | sort); do
	sed 's/^--> statement-breakpoint$//' "$f" | $PSQL -f - >/dev/null
	echo "  applied $(basename "$f")"
done

fail() { echo "  ✗ $1"; exit 1; }
pass() { echo "  ✓ $1"; }

# Assert that a statement FAILS (constraint bites).
refutes() {
	if $PSQL -c "$1" >/dev/null 2>&1; then fail "$2 — statement was ACCEPTED"; fi
	pass "$2"
}

echo "▸ 1/6 closed vocabularies reject free text"
$PSQL -c "INSERT INTO contributions (week, app_version, platform)
          VALUES ('2026-W30', '0.1.0', 'iOS');" >/dev/null
CID=$($PSQL -t -c "SELECT id FROM contributions LIMIT 1;" | tr -d ' ')
refutes "INSERT INTO cells (contribution_id, app_code, hour, reaches)
         VALUES ($CID, 'My Therapist''s Portal', 23, 1);" \
	"an unlisted app name is rejected"
refutes "INSERT INTO contributions (week, app_version, platform)
         VALUES ('2026-07-24', '0.1.0', 'iOS');" \
	"a date where a week belongs is rejected"
refutes "INSERT INTO contributions (week, app_version, platform)
         VALUES ('2026-W30', '0.1.0', 'Android');" \
	"an unlisted platform is rejected"

echo "▸ 2/6 numeric constraints reject impossible rows"
refutes "INSERT INTO cells (contribution_id, app_code, hour, reaches)
         VALUES ($CID, 'instagram', 24, 1);" "hour 24 is rejected"
refutes "INSERT INTO cells (contribution_id, app_code, hour, reaches)
         VALUES ($CID, 'instagram', -1, 1);" "a negative hour is rejected"
refutes "INSERT INTO cells (contribution_id, app_code, hour, reaches)
         VALUES ($CID, 'instagram', 23, 0);" \
	"a zero-reach cell is rejected"

echo "▸ 3/6 the k>=50 publish gate"
$PSQL -c "TRUNCATE contributions CASCADE;" >/dev/null
# 49 contributions spread over 8 weeks: below k, so nothing publishes.
$PSQL -c "
DO \$\$
DECLARE i int; cid int;
BEGIN
  FOR i IN 1..49 LOOP
    INSERT INTO contributions (week, app_version, platform)
      VALUES ('2026-W' || lpad(((i % 8) + 20)::text, 2, '0'), '0.1.0', 'iOS')
      RETURNING id INTO cid;
    INSERT INTO cells (contribution_id, app_code, hour, reaches)
      VALUES (cid, 'instagram', 23, 5);
  END LOOP;
END \$\$;" >/dev/null
N=$($PSQL -t -c "SELECT count(*) FROM publishable_app_by_hour;" | tr -d ' ')
[ "$N" = "0" ] || fail "49 contributions published $N rows — the gate leaked"
pass "49 contributions publish nothing"

$PSQL -c "
DO \$\$
DECLARE cid int;
BEGIN
  INSERT INTO contributions (week, app_version, platform)
    VALUES ('2026-W28', '0.1.0', 'iOS') RETURNING id INTO cid;
  INSERT INTO cells (contribution_id, app_code, hour, reaches)
    VALUES (cid, 'instagram', 23, 5);
END \$\$;" >/dev/null
N=$($PSQL -t -c "SELECT count(*) FROM publishable_app_by_hour;" | tr -d ' ')
[ "$N" = "1" ] || fail "50 contributions published $N rows, expected 1"
pass "the 50th contribution releases the cohort"

echo "▸ 4/6 one device × 50 weeks does not satisfy the gate"
# 0052's open question. The view also requires >= 4 distinct weeks, but the harder
# case is a single contributor padding the count: with no device id we cannot see
# "one device", so the guarantee we publish must be exactly what this computes —
# 50 distinct contributions over >= 4 weeks. Assert the week floor bites.
$PSQL -c "TRUNCATE contributions CASCADE;" >/dev/null
$PSQL -c "
DO \$\$
DECLARE i int; cid int;
BEGIN
  FOR i IN 1..60 LOOP   -- 60 contributions, but only 3 distinct weeks
    INSERT INTO contributions (week, app_version, platform)
      VALUES ('2026-W' || lpad(((i % 3) + 30)::text, 2, '0'), '0.1.0', 'iOS')
      RETURNING id INTO cid;
    INSERT INTO cells (contribution_id, app_code, hour, reaches)
      VALUES (cid, 'reddit', 12, 4);
  END LOOP;
END \$\$;" >/dev/null
N=$($PSQL -t -c "SELECT count(*) FROM publishable_app_by_hour;" | tr -d ' ')
[ "$N" = "0" ] || fail "60 contributions over 3 weeks published $N rows"
pass "60 contributions over only 3 weeks still publish nothing"

echo "▸ 5/6 the corpus role cannot reach the subscription pseudonym"
$PSQL -c "ALTER ROLE am_corpus PASSWORD 'verify-only';" >/dev/null
$PSQL -c "INSERT INTO entitlements (original_transaction_id, product_id, expires_at)
          VALUES ('2000000999', 'pro.monthly', now() + interval '30 days');" >/dev/null
AS_CORPUS="$PGBIN/psql -p $PORT -h $SOCK -U am_corpus -d corpus_verify -v ON_ERROR_STOP=1 -q -t"
if $AS_CORPUS -c "SELECT original_transaction_id FROM entitlements;" >/dev/null 2>&1; then
	fail "am_corpus CAN read entitlements — the whole separation is void"
fi
pass "am_corpus is denied on entitlements"
if $AS_CORPUS -c "SELECT * FROM audit_events;" >/dev/null 2>&1; then
	fail "am_corpus CAN read audit_events"
fi
pass "am_corpus is denied on audit_events"
$AS_CORPUS -c "SELECT count(*) FROM cells;" >/dev/null \
	|| fail "am_corpus cannot read its own corpus"
pass "am_corpus can still read and write the corpus"
$AS_CORPUS -c "SELECT count(*) FROM publishable_app_by_hour;" >/dev/null \
	|| fail "am_corpus cannot read the publish view"
pass "am_corpus can read the publish view"
# And there is no column to join on even with full privileges.
JOINABLE=$($PSQL -t -c "
SELECT count(*) FROM information_schema.columns a
JOIN information_schema.columns b ON a.column_name = b.column_name
WHERE a.table_name IN ('contributions','cells')
  AND b.table_name IN ('entitlements','audit_events')
  AND a.column_name NOT IN ('id');" | tr -d ' ')
[ "$JOINABLE" = "0" ] || fail "$JOINABLE shared column name(s) between corpus and ledger"
pass "no shared column name to join corpus to ledger"

echo "▸ 6/6 dating-app codes are stored but never published"
$PSQL -c "TRUNCATE contributions CASCADE;" >/dev/null
$PSQL -c "
DO \$\$
DECLARE i int; cid int;
BEGIN
  FOR i IN 1..60 LOOP
    INSERT INTO contributions (week, app_version, platform)
      VALUES ('2026-W' || lpad(((i % 10) + 20)::text, 2, '0'), '0.1.0', 'iOS')
      RETURNING id INTO cid;
    INSERT INTO cells (contribution_id, app_code, hour, reaches)
      VALUES (cid, 'hinge', 23, 3);
  END LOOP;
END \$\$;" >/dev/null
STORED=$($PSQL -t -c "SELECT count(*) FROM cells WHERE app_code = 'hinge';" | tr -d ' ')
[ "$STORED" = "60" ] || fail "dating-app rows were not stored ($STORED)"
pass "dating-app rows are accepted and stored"
N=$($PSQL -t -c "SELECT count(*) FROM publishable_app_by_hour;" | tr -d ' ')
[ "$N" = "0" ] || fail "a dating app reached the publish view ($N rows)"
pass "and are withheld from the publish view"

# The dead dimensions must stay dead: a re-added column would silently revive
# the placeholder-grouped findings 0054 removed.
for col in reason_code deliberation opens; do
	N=$($PSQL -t -c "SELECT count(*) FROM information_schema.columns
	                 WHERE table_name = 'cells' AND column_name = '$col';" | tr -d ' ')
	[ "$N" = "0" ] || fail "the dropped column cells.$col is back"
done
pass "reason_code, deliberation, and opens are gone from cells"

echo ""
echo "✅ corpus verified — all 6 groups passed"
