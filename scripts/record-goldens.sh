#!/usr/bin/env sh
# record-goldens.sh (0057) — rewrite lab/goldens/ from the Swift source of truth.
#
# Run this after ANY change to DigestDocument.render, CardComposer.manifest,
# OpenRouterClient.requestBody/reviewSchema/providerPolicy, or the fixtures.
# Then run `node lab/tools/conformance.mjs` and fix the JavaScript port until
# it passes: the goldens are the contract between the app and the web bench.
#
# The TEST_RUNNER_ prefix is not decoration. `xcodebuild test` runs the tests in
# a simulator process and does NOT forward the invoking shell's environment; it
# forwards exactly the variables prefixed this way, with the prefix stripped.
set -eu

cd "$(dirname "$0")/.."

udid=${SIMULATOR_UDID:-$(xcrun simctl list devices available --json |
	python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print(next(x['udid'] for v in d.values() for x in v if 'iPhone' in x['name']))")}

echo "record-goldens: simulator $udid"

TEST_RUNNER_RECORD_GOLDENS=1 xcodebuild \
	-project AttentionMirror.xcodeproj \
	-scheme AttentionMirror \
	-destination "id=$udid" \
	CODE_SIGNING_ALLOWED=NO \
	-only-testing:AttentionMirrorTests/DocumentGoldenTests \
	test

echo ""
echo "record-goldens: wrote lab/goldens/. Now run:"
echo "    node lab/tools/conformance.mjs"
