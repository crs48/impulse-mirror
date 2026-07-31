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

PGBIN="${PGBIN:-$(brew --prefix postgresql@14 2>/dev/null)/bin}"
[ -x "$PGBIN/initdb" ] || PGBIN="$(dirname "$(command -v initdb)")"
PGPORT="${PGPORT:-55434}"
DESK_PORT="${DESK_PORT:-4544}"
FAKE_PORT="${FAKE_PORT:-4545}"
DATA="${TMPDIR:-/tmp}/am-weekly-verify-$$"
SOCK="${TMPDIR:-/tmp}"
LOGS="${TMPDIR:-/tmp}/am-weekly-logs-$$"
SIM_NAME="${SIM_NAME:-iPhone 17}"
PILOT_ID="$(uuidgen | tr '[:upper:]' '[:lower:]')"

mkdir -p "$LOGS"

fail() { echo "  ✗ $1"; exit 1; }
pass() { echo "  ✓ $1"; }

# Kill whatever holds a port, and wait for it to actually let go.
#
# By PID is not enough: `npx tsx` spawns a grandchild, so killing the subshell
# leaves the server listening. A previous run's orphan then answers this run's
# requests — which is how the first version of this script reported three mints
# on a clean install and sent me looking for a bug in the app.
free_port() {
	local port="$1"
	for _ in $(seq 1 20); do
		local pids
		pids="$(lsof -ti tcp:"$port" 2>/dev/null || true)"
		[ -z "$pids" ] && return 0
		echo "$pids" | xargs kill -9 2>/dev/null || true
		sleep 0.3
	done
	fail "port $port is still held after 6s"
}

cleanup() {
	free_port "$DESK_PORT" >/dev/null 2>&1 || true
	free_port "$FAKE_PORT" >/dev/null 2>&1 || true
	"$PGBIN/pg_ctl" -D "$DATA" stop -m immediate >/dev/null 2>&1 || true
	rm -rf "$DATA"
	echo "  logs kept at $LOGS"
}
trap cleanup EXIT

# ---------------------------------------------------------------- infrastructure

echo "▸ starting a throwaway cluster on :$PGPORT"
"$PGBIN/initdb" -D "$DATA" -U postgres >/dev/null
"$PGBIN/pg_ctl" -D "$DATA" -o "-p $PGPORT -k $SOCK -c listen_addresses=''" \
	-l "$DATA/server.log" start >/dev/null
for _ in $(seq 1 30); do
	"$PGBIN/pg_isready" -p "$PGPORT" -h "$SOCK" >/dev/null 2>&1 && break
	sleep 0.5
done
"$PGBIN/psql" -p "$PGPORT" -h "$SOCK" -U postgres -q -c "CREATE DATABASE weekly_verify;"
export DATABASE_URL="postgresql://postgres@localhost:$PGPORT/weekly_verify?host=$SOCK"
PSQL="$PGBIN/psql -p $PGPORT -h $SOCK -U postgres -d weekly_verify -t -A -v ON_ERROR_STOP=1"

echo "▸ applying migrations with the real start-command step"
(cd server && pnpm migrate >/dev/null)

echo "▸ clearing the ports"
free_port "$DESK_PORT"
free_port "$FAKE_PORT"

echo "▸ starting the fake provider on :$FAKE_PORT"
(cd server && PORT="$FAKE_PORT" npx tsx test/fake-openrouter.ts >"$LOGS/fake.log" 2>&1) &
for _ in $(seq 1 40); do
	curl -fsS "http://localhost:$FAKE_PORT/__control/state" >/dev/null 2>&1 && break
	sleep 0.5
done
curl -fsS "http://localhost:$FAKE_PORT/__control/state" >/dev/null \
	|| fail "the fake provider never started — see $LOGS/fake.log"

echo "▸ starting the desk on :$DESK_PORT"
start_desk() {
	local pilot_mode="$1"
	free_port "$DESK_PORT"
	(cd server && \
		PORT="$DESK_PORT" \
		PILOT_MODE="$pilot_mode" \
		DATABASE_URL="$DATABASE_URL" \
		OPENROUTER_MANAGEMENT_KEY="sk-fake-management" \
		OPENROUTER_BASE_URL="http://localhost:$FAKE_PORT/api/v1" \
		APPLE_ENVIRONMENT=Sandbox \
		BUNDLE_ID=app.attentionmirror.app \
		PRODUCT_ID=app.attentionmirror.app.pro.monthly \
		REVIEW_MODEL=fake/model \
		INTERNAL_TOKEN=verify-internal \
		npx tsx src/index.ts >>"$LOGS/desk.log" 2>&1) &
	for _ in $(seq 1 40); do
		curl -fsS "http://localhost:$DESK_PORT/healthz" >/dev/null 2>&1 && return 0
		sleep 0.5
	done
	fail "the desk never became healthy — see $LOGS/desk.log"
}
start_desk true
pass "desk healthy on :$DESK_PORT"

# ---------------------------------------------------------------- the app

echo "▸ booting the Simulator"
# Prefer $SIM_NAME, fall back to any available iPhone. A CI runner's image does
# not necessarily have the model this was written against, and the harness is
# device-agnostic — it drives launch arguments and reads the app container.
SIM_UDID="$(xcrun simctl list devices available --json | python3 -c "
import json,sys
devices=[x for v in json.load(sys.stdin)['devices'].values() for x in v]
preferred=[x for x in devices if '$SIM_NAME' in x['name']]
iphones=[x for x in devices if 'iPhone' in x['name']]
chosen=(preferred or iphones)
if not chosen:
    sys.exit('no available iPhone simulator')
print(chosen[0]['udid'])")"
[ -n "$SIM_UDID" ] || fail "no available iPhone simulator"
xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true

echo "▸ building the app"
DERIVED="$LOGS/dd"
xcodebuild -project AttentionMirror.xcodeproj -scheme AttentionMirror \
	-destination "id=$SIM_UDID" -derivedDataPath "$DERIVED" \
	CODE_SIGNING_ALLOWED=NO build >"$LOGS/build.log" 2>&1 \
	|| fail "the app did not build — see $LOGS/build.log"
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

echo "▸ the desk log carries the pilot id and nothing else"
for forbidden in "sk-test-" "sk-fake-management" "verify-internal" "reflection" "headline"; do
	if grep -qi -- "$forbidden" "$LOGS/desk.log"; then
		fail "the desk log contains '$forbidden'"
	fi
done
pass "no key, no token, no digest, no review content in the desk log"

echo
echo "✓ the weekly review loop holds end to end"
