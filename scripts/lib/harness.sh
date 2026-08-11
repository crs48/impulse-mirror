# harness.sh (0061) — the infrastructure both full-stack harnesses stand up.
#
# Extracted from verify-weekly-review.sh (0056) when verify-paid-loop.sh needed
# the same throwaway Postgres, the same real desk and the same fake provider.
# The two scripts differ in exactly one thing — which proof the app is given —
# and that is the one thing a shared library should not try to abstract:
#
#   verify-weekly-review.sh   simctl launch -previewProvisionedReview
#   verify-paid-loop.sh       simctl launch -previewEntitledReview -entitlementJWS …
#
# Source it after cd-ing to the repo root:
#
#   . scripts/lib/harness.sh
#   harness_start_postgres
#   harness_start_fake_provider
#   harness_start_desk --pilot-mode false --apple-env LocalTesting
#
# Every function is prefixed `harness_` except `fail`/`pass`, which are the
# assertion vocabulary the callers read as prose.

PGBIN="${PGBIN:-$(brew --prefix postgresql@14 2>/dev/null)/bin}"
[ -x "$PGBIN/initdb" ] || PGBIN="$(dirname "$(command -v initdb)")"
PGPORT="${PGPORT:-55434}"
DESK_PORT="${DESK_PORT:-4544}"
FAKE_PORT="${FAKE_PORT:-4545}"
DATA="${TMPDIR:-/tmp}/am-harness-$$"
SOCK="${TMPDIR:-/tmp}"
LOGS="${LOGS:-${TMPDIR:-/tmp}/am-harness-logs-$$}"
SIM_NAME="${SIM_NAME:-iPhone 17}"

# DerivedData is a build directory, not a log, and it must not live under $LOGS
# (0068). It did, and weekly-review-e2e.yml uploads $LOGS wholesale — so every
# GREEN E2E run uploaded 1.17 GB and spent three and a half macOS-runner minutes
# doing it, twice. The logs the workflow actually wants are the five files
# beside it.
#
# Overridable and deliberately NOT deleted on exit: point it at a stable path
# (`DERIVED=~/am-dd scripts/verify-weekly-review.sh`) and the local harness
# builds incrementally instead of from cold. Nothing removes it for you, which
# is why cleanup does not either — `rm -rf` on a caller-supplied path is not a
# trade this script should make.
DERIVED="${DERIVED:-${TMPDIR:-/tmp}/am-harness-dd-$$}"

mkdir -p "$LOGS" "$DERIVED"

fail() { echo "  ✗ $1"; exit 1; }
pass() { echo "  ✓ $1"; }

# Kill whatever holds a port, and wait for it to actually let go.
#
# By PID is not enough: `npx tsx` spawns a grandchild, so killing the subshell
# leaves the server listening. A previous run's orphan then answers this run's
# requests — which is how the first version of this harness reported three mints
# on a clean install and sent somebody looking for a bug in the app.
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

harness_cleanup() {
	free_port "$DESK_PORT" >/dev/null 2>&1 || true
	free_port "$FAKE_PORT" >/dev/null 2>&1 || true
	"$PGBIN/pg_ctl" -D "$DATA" stop -m immediate >/dev/null 2>&1 || true
	rm -rf "$DATA"
	echo "  logs kept at $LOGS"
	echo "  build kept at $DERIVED"
}
trap harness_cleanup EXIT

# A throwaway cluster, migrated with the real start-command step. Exports
# DATABASE_URL and defines $PSQL for the callers' ledger assertions.
harness_start_postgres() {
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
}

harness_start_fake_provider() {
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
}

# The real desk process. Two knobs, because they are the two the harnesses
# differ on and the two whose defaults must never be guessed:
#
#   --pilot-mode  true|false   whether /v1/pilot-key exists at all
#   --apple-env   Sandbox|Production|LocalTesting
#
# LocalTesting makes SignedDataVerifier skip the signature, which is the only
# way a locally-minted proof can reach `issueKey` at all. Two things keep that
# bounded: `loadEnv` refuses the value under NODE_ENV=production, and the library
# still requires the payload to declare `environment: "LocalTesting"` — so a
# harness proof is refused by a Sandbox or Production desk rather than merely
# unlikely to reach one.
harness_start_desk() {
	local pilot_mode="true" apple_env="Sandbox"
	while [ $# -gt 0 ]; do
		case "$1" in
			--pilot-mode) pilot_mode="$2"; shift 2 ;;
			--apple-env)  apple_env="$2";  shift 2 ;;
			*) fail "harness_start_desk: unknown argument '$1'" ;;
		esac
	done

	free_port "$DESK_PORT"
	(cd server && \
		PORT="$DESK_PORT" \
		PILOT_MODE="$pilot_mode" \
		DATABASE_URL="$DATABASE_URL" \
		OPENROUTER_MANAGEMENT_KEY="sk-fake-management" \
		OPENROUTER_BASE_URL="http://localhost:$FAKE_PORT/api/v1" \
		APPLE_ENVIRONMENT="$apple_env" \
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

# The Xcode project is generated (scripts/gen.sh), never committed, so a fresh
# checkout or worktree does not have one. CI generates it as an explicit step;
# a human running a harness directly should not have to know that.
harness_ensure_project() {
	[ -d AttentionMirror.xcodeproj ] && return 0
	command -v xcodegen >/dev/null \
		|| fail "AttentionMirror.xcodeproj is missing and xcodegen is not installed — brew install xcodegen"
	echo "▸ generating the Xcode project (scripts/gen.sh)"
	./scripts/gen.sh >"$LOGS/gen.log" 2>&1 \
		|| fail "project generation failed — see $LOGS/gen.log"
}

# Prefer $SIM_NAME, fall back to any available iPhone. A CI runner's image does
# not necessarily have the model this was written against, and both harnesses
# are device-agnostic. Exports SIM_UDID.
#
# The boot runs in the BACKGROUND (0068): it measured 2m09s on a runner, against
# a 4m42s build that does not depend on it, and the two used to run one after the
# other. Choosing the UDID stays synchronous — the choice must not race with the
# caller reading $SIM_UDID — and only the boot itself is detached.
harness_start_simulator() {
	echo "▸ booting the Simulator"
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
	export SIM_UDID
	xcrun simctl boot "$SIM_UDID" >/dev/null 2>&1 &
	SIM_BOOT_PID=$!
}

# Called immediately before the first `simctl install`. Idempotent and cheap:
# `bootstatus` returns at once on an already-booted device, so a caller that
# waits twice pays nothing. Both `boot` and `bootstatus` are allowed to fail —
# `boot` errors on an already-booted simulator, which is the normal case when a
# previous run left one up, and the install is the real proof either way.
harness_await_simulator() {
	if [ -n "${SIM_BOOT_PID:-}" ]; then
		# Every failure here is expected at least sometimes and none of them are
		# ours: `boot` exits non-zero on an already-booted device, and a second
		# `wait` on a reaped PID does too. Both callers run under `set -e`, so an
		# unguarded status would abort the harness on the ordinary path.
		wait "$SIM_BOOT_PID" 2>/dev/null || true
		SIM_BOOT_PID=""
	fi
	xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true
}

# What the desk's log may never contain. `eyJ` is the base64 prefix of every JWS
# header (0061) — the one credential the paid route handles, and the one
# `log.ts` must keep redacting. The rest are 0056's.
HARNESS_FORBIDDEN_IN_DESK_LOG="eyJ sk-test- sk-fake-management verify-internal reflection headline"

harness_assert_desk_log_clean() {
	echo "▸ the desk log carries no proof material"
	local forbidden
	for forbidden in $HARNESS_FORBIDDEN_IN_DESK_LOG; do
		if grep -qi -- "$forbidden" "$LOGS/desk.log"; then
			fail "the desk log contains '$forbidden'"
		fi
	done
	pass "no JWS, no key, no token, no digest, no review content in the desk log"
}
