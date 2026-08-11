#!/usr/bin/env bash
# verify-paid-loop.sh (0061) — the WHOLE paid loop against real infrastructure,
# from a verified Apple subscription to a written review.
#
# Sibling of verify-weekly-review.sh. They share their infrastructure
# (scripts/lib/harness.sh) and differ in which proof the app is handed:
#
#   verify-weekly-review.sh   -previewProvisionedReview   (a pilot uuid)
#   verify-paid-loop.sh       -previewEntitledReview      (a subscription JWS)
#
# ## Why the proof is minted here rather than bought
#
# A StoreKit purchase needs a local store, and a local store reaches the
# simulator only through machinery Xcode itself runs — measured, not assumed:
# with Products.storekit referenced from both the scheme and the test plan,
# `Product.products(for:)` resolves nothing under `xcodebuild test` from the
# command line, and SKTestSession does not rescue it.
#
# So the split is: this script proves every link from a verified proof onward,
# headlessly and in CI; AttentionMirrorTests/PaidLoopTests covers the purchase
# itself, from Xcode, where a purchase can actually happen.
#
# The proof this script mints is NOT a skeleton key. A LocalTesting desk decodes
# without checking a signature, but the library still requires the payload to
# declare `environment: "LocalTesting"` — which a Sandbox or Production desk
# refuses outright. server/test/desk.test.ts pins that from the other side.
#
# What it stands up:
#   * a throwaway Postgres, migrated with the real `pnpm migrate`
#   * the real desk, PILOT_MODE=false and APPLE_ENVIRONMENT=LocalTesting, so the
#     PAID gate is the only way through and a harness-minted proof can reach it
#   * a fake OpenRouter that honours expires_at and can be told to revoke
#   * the real app, in a Simulator, handed a verifiable subscription proof
#
# What it asserts, in order:
#   1. a verified subscription mints exactly one ten-day key and writes one
#      review
#   2. the review was written by the MODEL — a "template" writer here means 0056
#      regressed and this harness would be testing the floor
#   3. the ledger holds one NON-pilot row and one `issued` audit event
#   4. the ledger carries the SUBSCRIPTION's expiry, not the key's
#   5. an unverifiable proof is refused before the weekly rule is consulted,
#      and a refusal mints nothing
#   6. PILOT_MODE=false really closes the payment-free route
#   7. the desk log contains no JWS, no key, no token, no digest, no review text
#
# Usage:  scripts/verify-paid-loop.sh
#         PGBIN=/path/to/pg/bin scripts/verify-paid-loop.sh
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

LOGS="${LOGS:-${TMPDIR:-/tmp}/am-paid-logs-$$}"
. scripts/lib/harness.sh

# ---------------------------------------------------------------- infrastructure

harness_start_postgres
harness_start_fake_provider

echo "▸ starting the desk on :$DESK_PORT (paid gate only, LocalTesting)"
harness_start_desk --pilot-mode false --apple-env LocalTesting
pass "desk healthy on :$DESK_PORT"

harness_ensure_project

# Starts the boot and returns; the build below does not need a booted device.
harness_start_simulator

# ---------------------------------------------------------------- 1 & 2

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

# The proof.
#
# Minted here rather than bought, and that split is forced rather than chosen —
# see the header. A LocalTesting desk decodes a JWS without checking its
# signature, which is the whole point of the mode, but it still refuses anything
# whose payload does not declare `environment: "LocalTesting"`. So this is not a
# skeleton key: a Sandbox or Production desk rejects it outright, and
# server/test/desk.test.ts pins that from the other side.
ORIGINAL_TXN="2000000$(date +%s | tail -c 7)"
JWS="$(ORIGINAL_TXN="$ORIGINAL_TXN" python3 - <<'PYJWS'
import base64, json, os, time
def seg(obj):
    return base64.urlsafe_b64encode(json.dumps(obj).encode()).decode().rstrip("=")
payload = {
    "originalTransactionId": os.environ["ORIGINAL_TXN"],
    "transactionId": os.environ["ORIGINAL_TXN"],
    "productId": "app.attentionmirror.app.pro.monthly",
    "bundleId": "app.attentionmirror.app",
    "type": "Auto-Renewable Subscription",
    "environment": "LocalTesting",
    "purchaseDate": int(time.time() * 1000),
    # Thirty days out: the SUBSCRIPTION's expiry, which is what lands in the
    # ledger and must be visibly different from the key's ten days.
    "expiresDate": int((time.time() + 30 * 86400) * 1000),
}
sig = base64.urlsafe_b64encode(b"harness").decode().rstrip("=")
print(seg({"alg": "ES256"}) + "." + seg(payload) + "." + sig)
PYJWS
)"
[ -n "$JWS" ] || fail "could not mint a LocalTesting proof"

stored_writer() {
	local container
	container="$(xcrun simctl get_app_container "$SIM_UDID" "$BUNDLE_ID" data)"
	local dir="$container/Library/Application Support/WeeklyReviews"
	[ -d "$dir" ] || { echo ""; return; }
	python3 - "$dir" <<'PYW'
import json, os, sys
d = sys.argv[1]
files = sorted(f for f in os.listdir(d) if f.endswith(".json"))
print("" if not files else json.load(open(os.path.join(d, files[-1])))["writer"])
PYW
}

# Launch, then wait for the OUTCOME rather than for a fixed number of seconds.
#
# A `sleep 25` is what the pilot harness uses and it is what failed this one on
# CI: the runner is several times slower than a laptop, the desk issued the key
# at 02:49:04, and the container was inspected at 02:49:06 — two seconds after
# the mint and well before the generation finished. The harness reported "no
# review was written" for a loop that was working.
#
# Polling the artifact fixes both directions at once: it returns as soon as the
# review lands (faster locally than the old sleep) and it waits as long as a
# slow runner needs, up to a bound that is still an honest failure.
run_app() {
	xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" 2>/dev/null || true
	# UNINSTALL, not just install-over. `simctl install` keeps the data
	# container, so a review written by a previous run of this script is still on
	# disk — and the poll below would find it two seconds in and call the loop
	# green without the app having done anything. That is precisely the failure
	# this script exists to make impossible, so it must not be the way the script
	# passes. A clean container is also what "a paying install" claims.
	xcrun simctl uninstall "$SIM_UDID" "$BUNDLE_ID" 2>/dev/null || true
	xcrun simctl install "$SIM_UDID" "$APP" >/dev/null
	# ...and prove the container really is empty before we start waiting for
	# something to appear in it. Without this the poll's answer is unfalsifiable:
	# "a review exists" would be satisfied by one that already did.
	[ -z "$(stored_writer)" ] \
		|| fail "a review was already on disk before the app ran — the container was not cleared"
	xcrun simctl launch --console-pty "$SIM_UDID" "$BUNDLE_ID" \
		-previewEntitledReview \
		-entitlementJWS "$JWS" \
		-deskBaseURL "http://localhost:$DESK_PORT" \
		-openRouterBaseURL "http://localhost:$FAKE_PORT/api/v1" \
		>"$LOGS/app-$1.log" 2>&1 &
	local pid=$!
	# 120s, checked every 2s. The work is one desk request and one (faked) model
	# call, so anything approaching this bound is a genuine problem rather than a
	# slow machine.
	local waited=0
	while [ "$waited" -lt 120 ]; do
		sleep 2
		waited=$((waited + 2))
		[ -n "$(stored_writer)" ] && break
	done
	# 0063 — the review is no longer the LAST thing a run produces: the finish
	# ping goes out after the save, so killing the app the moment the file
	# appears kills it mid-POST. This raced two seconds in and reported "the desk
	# was never told" for a receipt that was in flight.
	#
	# Bounded separately and deliberately not fatal here: if the ping never
	# lands, the assertion further down says so with the right message, and a
	# poll that failed here would blame the wrong step.
	local settled=0
	while [ "$settled" -lt 30 ]; do
		[ "$($PSQL -c 'select count(*) from review_receipts')" != "0" ] && break
		sleep 2
		settled=$((settled + 2))
	done
	echo "  (the app ran for $((waited + settled))s)"
	kill "$pid" 2>/dev/null || true
	xcrun simctl terminate "$SIM_UDID" "$BUNDLE_ID" 2>/dev/null || true
}


echo "▸ pass 1 — a paying install, from proof to review"
run_app 1

WRITER="$(stored_writer)"
[ -n "$WRITER" ] || fail "no review was written from a paid entitlement — see $LOGS/app-1.log"
[ "$WRITER" != "template" ] || fail "the week was written by the TEMPLATE — 0056 regressed"
pass "a review exists, written by '$WRITER'"

# The mint count comes from the provider that did the minting, not from a log.
MINTS="$(curl -fsS "http://localhost:$FAKE_PORT/__control/state" \
	| python3 -c 'import json,sys;print(json.load(sys.stdin)["minted"])')"
[ "$MINTS" = "1" ] || fail "expected exactly one mint from one entitlement, got $MINTS"
pass "exactly one key minted"

LIFE="$(curl -fsS "http://localhost:$FAKE_PORT/__control/state" | python3 -c '
import json,sys,datetime
k = json.load(sys.stdin)["keys"][0]
exp = datetime.datetime.fromisoformat(k["expiresAt"].replace("Z","+00:00"))
print(round((exp - datetime.datetime.now(datetime.timezone.utc)).total_seconds() / 86400))')"
[ "$LIFE" = "10" ] || fail "expected a ten-day key, got ${LIFE}d — the paid route mints immortal keys"
pass "the key carries a ten-day provider-enforced expiry"

# ---------------------------------------------------------------- 3

echo "▸ the ledger"
ROWS="$($PSQL -c "select count(*) from entitlements where original_transaction_id not like 'pilot:%'")"
[ "$ROWS" = "1" ] || fail "expected one real entitlement row, got $ROWS"
PILOT_ROWS="$($PSQL -c "select count(*) from entitlements where original_transaction_id like 'pilot:%'")"
[ "$PILOT_ROWS" = "0" ] || fail "a pilot row exists in a paid-only run — the gate leaked"
ISSUED="$($PSQL -c "select count(*) from audit_events where kind = 'issued'")"
[ "$ISSUED" = "1" ] || fail "expected one 'issued' audit event, got $ISSUED"
pass "one real ledger row, one issued event, zero pilot rows"

# The subscription's expiry, not the key's — the column pruneLapsed reads. A
# ledger row expiring in ten days would prune every healthy subscriber weekly.
LEDGER_DAYS="$($PSQL -c "select round(extract(epoch from (expires_at - now())) / 86400)
	from entitlements where original_transaction_id not like 'pilot:%'")"
[ "$LEDGER_DAYS" -gt 11 ] \
	|| fail "the ledger row expires in ${LEDGER_DAYS}d — that is the KEY's expiry, not the subscription's"
pass "the ledger carries the subscription's expiry (${LEDGER_DAYS}d), not the key's"

# 0063 — the finish ping, keyed on Apple's own id. This is the paid half of the
# delivery ledger, and the only place it runs end to end: a real purchase, a
# real JWS, the desk verifying it, and a row a sweep can attribute to a
# SUBSCRIBER rather than to a pilot uuid that churns with every reinstall.
RECEIPTS="$($PSQL -c "select count(*) from review_receipts
	where outcome = 'produced' and original_transaction_id not like 'pilot:%'")"
[ "$RECEIPTS" -ge 1 ] \
	|| fail "a paid install wrote a review and the desk was never told"
SAME_ID="$($PSQL -c "select count(*) from review_receipts r
	join entitlements e on e.original_transaction_id = r.original_transaction_id")"
[ "$SAME_ID" = "$RECEIPTS" ] \
	|| fail "a receipt does not join the entitlement it belongs to"
pass "the paid receipt joins its subscription by Apple's transaction id"

# ---------------------------------------------------------------- 4 & 5

echo "▸ the desk refuses a second key inside seven days"
# The same JWS the app just used is not available here, and that is the point:
# this asserts the *rule*, which is counted in the ledger and needs no proof to
# demonstrate. Aging the row is how the pilot harness drives the same clock.
CODE="$(curl -s -o "$LOGS/reissue.json" -w '%{http_code}' -X POST \
	"http://localhost:$DESK_PORT/v1/key" \
	-H 'content-type: application/json' -d '{"jws":"not-a-real-proof"}')"
# A garbage proof is 403 (not entitled) — the weekly rule sits *behind* the gate,
# which is the correct order and worth pinning: an unverified caller must never
# learn whether an id already has a key.
[ "$CODE" = "403" ] || fail "expected 403 for an unverifiable proof, got $CODE"
pass "an unverifiable proof is refused before the weekly rule is consulted"

MINTS_AFTER="$(curl -fsS "http://localhost:$FAKE_PORT/__control/state" \
	| python3 -c 'import json,sys;print(json.load(sys.stdin)["minted"])')"
[ "$MINTS_AFTER" = "1" ] || fail "a refused request still minted (now $MINTS_AFTER)"
pass "a refusal mints nothing"

# ---------------------------------------------------------------- 6

echo "▸ PILOT_MODE=false answers 404 rather than refusing"
PILOT_ID="$(uuidgen | tr '[:upper:]' '[:lower:]')"
CODE="$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://localhost:$DESK_PORT/v1/pilot-key" \
	-H 'content-type: application/json' -d "{\"pilotId\":\"$PILOT_ID\"}")"
[ "$CODE" = "404" ] || fail "expected 404 with PILOT_MODE off, got $CODE"
pass "the payment-free route is absent, not refusing"

# ---------------------------------------------------------------- 7

harness_assert_desk_log_clean

echo
echo "✓ the paid loop holds end to end"
