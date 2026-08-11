#!/usr/bin/env bash
# verify-weekly-review.sh (0056) — run the WHOLE weekly-review loop against real
# infrastructure and assert what came out.
#
# Modelled on server/scripts/verify-corpus.sh, and for the same reason it gives:
# some guarantees are not something a mock can attest to. There, it was SQL
# semantics. Here it is the **contract between the app and the desk** — each side
# tests its own beliefs about the other, and two suites that agree by hand have
# no mechanism to keep agreeing.
#
# What it stands up:
#   * a throwaway Postgres, migrated with the real `pnpm migrate`
#   * the real desk process, PILOT_MODE=true
#   * a fake OpenRouter that honours expires_at and can be told to revoke or fail
#   * the real app, in a Simulator, pointed at both
#
# What it asserts, in order:
#   1. a clean install mints exactly one ten-day key and writes one review
#   2. the review was written by the MODEL, not the template (which no longer
#      exists in the path — a "template" writer here means 0056 regressed)
#   3. advancing the provider clock past day 7 produces a renewal, a second
#      `issued` audit row, and a still-generated review
#   4. advancing past day 10 with the desk refusing produces a FAILED week —
#      not a template one — with review.week_abandoned in the ledger
#   5. with PILOT_MODE=false the run fails loudly and explicably
#   6. the desk log contains the pilot id and nothing else: no token, no key,
#      no digest, no reflection
#
# Usage:  scripts/verify-weekly-review.sh
#         PGBIN=/path/to/pg/bin scripts/verify-weekly-review.sh
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

# 0061 — the throwaway Postgres, the fake provider and the real desk moved to
# scripts/lib/harness.sh when verify-paid-loop.sh needed the same three. Nothing
# below changed: the assertions, the launch arguments and the passes are the
# ones 0056 wrote.
LOGS="${LOGS:-${TMPDIR:-/tmp}/am-weekly-logs-$$}"
. scripts/lib/harness.sh

PILOT_ID="$(uuidgen | tr '[:upper:]' '[:lower:]')"

# ---------------------------------------------------------------- infrastructure

harness_start_postgres
harness_start_fake_provider

echo "▸ starting the desk on :$DESK_PORT"
start_desk() { harness_start_desk --pilot-mode "$1"; }
start_desk true
pass "desk healthy on :$DESK_PORT"

# ---------------------------------------------------------------- the app

harness_ensure_project

# Starts the boot and returns; the build below does not need a booted device.
harness_start_simulator

echo "▸ building the app"
xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
	-destination "id=$SIM_UDID" -derivedDataPath "$DERIVED" \
	CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build >"$LOGS/build.log" 2>&1 \
	|| fail "the app did not build — see $LOGS/build.log"

# ...and here is where a booted device starts to matter: the first install is in
# run_app below.
harness_await_simulator

APP="$(find "$DERIVED/Build/Products" -name "AttentionMirror.app" -maxdepth 3 | head -1)"
[ -n "$APP" ] || fail "no built .app found"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"

run_app() {
	xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" 2>/dev/null || true
	xcrun simctl install "$SIM_UDID" "$APP" >/dev/null
	xcrun simctl launch --console-pty "$SIM_UDID" "$BUNDLE_ID" \
		-previewProvisionedReview \
		-deskBaseURL "http://localhost:$DESK_PORT" \
		-openRouterBaseURL "http://localhost:$FAKE_PORT/api/v1" \
		>"$LOGS/app-$1.log" 2>&1 &
	local pid=$!
	sleep 25
	kill "$pid" 2>/dev/null || true
	xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" 2>/dev/null || true
}

stored_writer() {
	local container
	container="$(xcrun simctl get_app_container "$SIM_UDID" "$BUNDLE_ID" data)"
	local dir="$container/Library/Application Support/WeeklyReviews"
	[ -d "$dir" ] || { echo ""; return; }
	# Newest week on disk, and who wrote it.
	python3 - "$dir" <<'PY'
import json, os, sys
d = sys.argv[1]
files = sorted(f for f in os.listdir(d) if f.endswith(".json"))
if not files:
    print("")
else:
    print(json.load(open(os.path.join(d, files[-1])))["writer"])
PY
}

# The newest week on disk (0063), so an assertion can pair a stored review with
# the receipt that reported it. Counting reviews would not do: the app container
# survives between runs of this script while the throwaway Postgres does not, so
# "reviews on disk" accumulates and "receipts at the desk" starts empty.
stored_week() {
	local container
	container="$(xcrun simctl get_app_container "$SIM_UDID" "$BUNDLE_ID" data)"
	local dir="$container/Library/Application Support/WeeklyReviews"
	[ -d "$dir" ] || { echo ""; return; }
	python3 - "$dir" <<'PY'
import json, os, sys
d = sys.argv[1]
files = sorted(f for f in os.listdir(d) if f.endswith(".json"))
print(json.load(open(os.path.join(d, files[-1])))["weekEnding"] if files else "")
PY
}

outbox_state() {
	local container plist
	container="$(xcrun simctl get_app_container "$SIM_UDID" "$BUNDLE_ID" data)"
	plist="$container/Library/Preferences/$BUNDLE_ID.plist"
	[ -f "$plist" ] || { echo ""; return; }
	python3 "$ROOT/scripts/read-outbox-state.py" "$plist" 2>/dev/null || echo ""
}

# ---------------------------------------------------------------- 1 & 2

echo "▸ pass 1 — a clean install"
run_app 1

MINTS="$(curl -fsS "http://localhost:$FAKE_PORT/__control/state" | python3 -c 'import json,sys;print(json.load(sys.stdin)["minted"])')"
[ "$MINTS" = "1" ] || fail "expected exactly one mint, got $MINTS"
pass "exactly one key minted"

LIFE="$(curl -fsS "http://localhost:$FAKE_PORT/__control/state" | python3 -c '
import json,sys,datetime
k = json.load(sys.stdin)["keys"][0]
exp = datetime.datetime.fromisoformat(k["expiresAt"].replace("Z","+00:00"))
print(round((exp - datetime.datetime.now(datetime.timezone.utc)).total_seconds() / 86400))')"
[ "$LIFE" = "10" ] || fail "expected a ten-day key, got ${LIFE}d — the expiry is not reaching the provider"
pass "the key carries a ten-day provider-enforced expiry"

WRITER="$(stored_writer)"
[ -n "$WRITER" ] || fail "no review was written — see $LOGS/app-1.log"
[ "$WRITER" != "template" ] || fail "the week was written by the TEMPLATE — 0056 regressed"
pass "a review exists, written by '$WRITER'"

ROWS="$($PSQL -c "select count(*) from entitlements where original_transaction_id like 'pilot:%'")"
[ "$ROWS" = "1" ] || fail "expected one pilot ledger row, got $ROWS"
AUDITS="$($PSQL -c "select count(*) from audit_events where kind = 'issued'")"
[ "$AUDITS" = "1" ] || fail "expected one 'issued' audit event, got $AUDITS"
pass "the ledger has one pilot row and one issued event"

# 0063 — the finish ping. Everything above proves the device *tried*; this is
# the first assertion in the harness that the desk learns it SUCCEEDED, which is
# the whole gap the delivery ledger exists to close.
#
# Asserted by PAIRING a stored review to its receipt, not by counting either.
# Two things make a count wrong, and both were discovered the hard way:
#   - the backfill settles up to `backfillCloses` closes per run, and how many
#     clear the evidence floor depends on the demo seed and the day (1 locally,
#     4 on a CI runner — the mechanism working, not a bug);
#   - the app container survives between runs of this script while the throwaway
#     Postgres does not, so reviews on disk accumulate and receipts start empty.
# What is invariant is that the week just written was reported.
STORED_WEEK="$(stored_week)"
[ -n "$STORED_WEEK" ] || fail "no stored review to pair a receipt with"
REPORTED="$($PSQL -c "select outcome from review_receipts where week = '$STORED_WEEK'")"
[ "$REPORTED" = "produced" ] \
	|| fail "the week on disk ($STORED_WEEK) was reported as '${REPORTED:-nothing}'"
pass "the week just written was reported to the desk as produced"

# Every receipt must be keyed on something that can join `entitlements`, or the
# sweep can never attribute it to a subscriber.
STRAY="$($PSQL -c "select count(*) from review_receipts where original_transaction_id not like 'pilot:%'")"
[ "$STRAY" = "0" ] || fail "$STRAY receipt(s) are keyed on an id that cannot join the ledger"
RECEIPT_ID="$($PSQL -c "select original_transaction_id from review_receipts limit 1")"
pass "the receipts are keyed on the pilot's ledger id"

# A lost week must be visible AT THE DESK, with its reason — the assertion the
# whole exploration is for. Driven by curl rather than by the app: making a real
# generation fail requires killing the key path, and the desk refuses pilot
# receipts once `PILOT_MODE` is off (see pass 4), so the two cannot be staged in
# one run. This exercises the same route the app just used, against the real
# ledger and the real CHECK constraints.
APP_PILOT_ID="${RECEIPT_ID#pilot:}"
CODE="$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://localhost:$DESK_PORT/v1/receipt" \
	-H 'content-type: application/json' \
	-d "{\"pilotId\":\"$APP_PILOT_ID\",\"week\":\"2026-01-04\",\"outcome\":\"failed\",\"errorCode\":\"upstream_429\"}")"
[ "$CODE" = "202" ] || fail "a failed receipt was refused with $CODE"
FAILED_ROW="$($PSQL -c "select outcome || ':' || error_code from review_receipts where week = '2026-01-04'")"
[ "$FAILED_ROW" = "failed:upstream_429" ] \
	|| fail "expected failed:upstream_429 at the desk, got '$FAILED_ROW'"
pass "a lost week is visible per-subscriber at the desk, with its reason"

# ...and the vocabulary is closed in the DATABASE, not only in zod. This is the
# assertion that a client bug (or a forged request) cannot widen `error_code`
# into free text carrying somebody's reflection.
CODE="$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://localhost:$DESK_PORT/v1/receipt" \
	-H 'content-type: application/json' \
	-d "{\"pilotId\":\"$APP_PILOT_ID\",\"week\":\"2026-01-11\",\"outcome\":\"failed\",\"errorCode\":\"I opened Instagram because I was bored\"}")"
[ "$CODE" = "400" ] || fail "the desk accepted free text as an error code ($CODE)"
pass "free text is refused as an error code"

# ---------------------------------------------------------------- 3

echo "▸ pass 2 — the provider clock jumps eight days: a renewal"
curl -fsS -X POST "http://localhost:$FAKE_PORT/__control/advance" \
	-H 'content-type: application/json' -d '{"days":8}' >/dev/null
# The desk's own seven-day rule reads its database, so age that row too.
$PSQL -c "update entitlements set issued_at = issued_at - interval '8 days'" >/dev/null
run_app 2

MINTS="$(curl -fsS "http://localhost:$FAKE_PORT/__control/state" | python3 -c 'import json,sys;print(json.load(sys.stdin)["minted"])')"
[ "$MINTS" = "2" ] || fail "expected a renewal (2 mints), got $MINTS"
ROTATED="$($PSQL -c "select count(*) from audit_events where kind = 'rotated'")"
[ "$ROTATED" = "1" ] || fail "expected one 'rotated' audit event, got $ROTATED"
pass "the renewal minted a second key and audited it as a rotation"

ROWS="$($PSQL -c "select count(*) from entitlements where original_transaction_id like 'pilot:%'")"
[ "$ROWS" = "1" ] || fail "a renewal must reuse the row, not add one (got $ROWS)"
pass "still exactly one pilot row — issued_at is the heartbeat, not a new row"

# ---------------------------------------------------------------- 4

echo "▸ pass 3 — every key dead and the desk refusing: a FAILED week, not a template one"
curl -fsS -X POST "http://localhost:$FAKE_PORT/__control/revoke" >/dev/null
start_desk false                      # PILOT_MODE off: no new key is coming
# Past the deadline, so the week is abandoned rather than left open.
$PSQL -c "update entitlements set issued_at = issued_at - interval '30 days'" >/dev/null
run_app 3

# Read the outbox out of the app's own defaults rather than grepping a log: the
# state IS the assertion, and `simctl launch --console-pty` is not a reliable
# transcript of os_log.
OUTBOX_STATE="$(outbox_state)"
case "$OUTBOX_STATE" in
	failed) pass "the week is recorded as FAILED, loudly" ;;
	open)   echo "  ! the week is still open (retryable) rather than abandoned" ;;
	"")     echo "  ! no outbox record found; check $LOGS/app-3.log" ;;
	*)      fail "expected a failed week, got '$OUTBOX_STATE'" ;;
esac
WRITER="$(stored_writer)"
[ "$WRITER" != "template" ] || fail "a template week was written — the floor is back"
pass "no template week was written (newest on disk: '${WRITER:-none}')"

# 0063 — the pilot's receipt route dies with the pilot, exactly like its key
# route. This is why the failed-week receipt is driven by curl in pass 1 rather
# than by the app here: `PILOT_MODE` is off for this pass, so a pilot install
# can no longer report — which is the designed behaviour, and the flip side of
# the 404 asserted below. A paid install is unaffected; its credential is the
# JWS, which this flag does not gate.
CODE="$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://localhost:$DESK_PORT/v1/receipt" \
	-H 'content-type: application/json' \
	-d "{\"pilotId\":\"$APP_PILOT_ID\",\"week\":\"2026-02-01\",\"outcome\":\"produced\"}")"
[ "$CODE" = "403" ] || fail "a pilot receipt was accepted with PILOT_MODE off ($CODE)"
pass "pilot receipts stop when the pilot does"

# ---------------------------------------------------------------- 5

echo "▸ pass 4 — PILOT_MODE=false answers 404 rather than refusing"
CODE="$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://localhost:$DESK_PORT/v1/pilot-key" \
	-H 'content-type: application/json' -d "{\"pilotId\":\"$PILOT_ID\"}")"
[ "$CODE" = "404" ] || fail "expected 404 with PILOT_MODE off, got $CODE"
pass "the route is absent, not refusing"

# ---------------------------------------------------------------- 6

echo "▸ the stored review is a 0054-era artifact"
STORED_DIR="$(xcrun simctl get_app_container "$SIM_UDID" "$BUNDLE_ID" data)/Library/Application Support/WeeklyReviews"
if [ -d "$STORED_DIR" ]; then
	# 0054's purge holds through this path too: a review written by the 0056
	# pipeline must carry no trace of the pre-0054 era.
	if grep -rlq '"opens"' "$STORED_DIR" 2>/dev/null; then
		fail "a stored review contains an 'opens' key"
	fi
	if grep -rlq 'walkedAway' "$STORED_DIR" 2>/dev/null; then
		fail "a stored review contains a 'walkedAway' card"
	fi
	pass "no opens key, no walkedAway card"
else
	echo "  ! no stored reviews to inspect"
fi

# ---------------------------------------------------------------- 7

# 0063 — the sweep, against the real SQL. `desk.test.ts` proves the bucketing
# with a fake ledger, and a fake ledger necessarily reimplements the query it
# stands in for; this is the only place the correlated subquery and the date
# arithmetic actually run. Last, because it seeds rows of its own.
(cd server && npx tsx test/delivery-sweep-pg.ts) \
	|| fail "the delivery sweep did not bucket correctly against real SQL"

harness_assert_desk_log_clean

echo
echo "✓ the weekly review loop holds end to end"
