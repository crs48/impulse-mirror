#!/usr/bin/env sh
# gen.sh (0036) — the way to regenerate the Xcode project.
#
# Renders each *.entitlements from its *.entitlements.template with THIS
# developer's App Group (concrete string, not $(VAR) — automatic signing
# mis-resolves a variable App Group, Radar 29984128), then runs XcodeGen.
#
# DEVELOPMENT_TEAM and the bundle IDs need no rendering: they flow from
# Signing.xcconfig (+ optional Signing.local.xcconfig) as build settings.
#
# Use this instead of bare `xcodegen generate` — otherwise the git-ignored
# entitlements are missing/stale and signing fails.
set -eu

cd "$(dirname "$0")/.."

# Resolve APP_GROUP_ID: the local override wins over the committed default.
# xcconfig assignment is "last wins", and we read local first so its value is
# the one we keep.
app_group=""
for cfg in Signing.local.xcconfig Signing.xcconfig; do
	[ -f "$cfg" ] || continue
	val=$(sed -n 's/^[[:space:]]*APP_GROUP_ID[[:space:]]*=[[:space:]]*\([^/]*\).*/\1/p' "$cfg" \
		| head -1 | sed 's/[[:space:]]*$//')
	if [ -n "$val" ]; then app_group="$val"; break; fi
done

if [ -z "$app_group" ]; then
	echo "gen.sh: could not resolve APP_GROUP_ID from Signing.xcconfig" >&2
	exit 1
fi
echo "gen.sh: APP_GROUP_ID = $app_group"

# The 5 entitlements wired via CODE_SIGN_ENTITLEMENTS in project.yml.
for t in \
	AttentionMirror/AttentionMirror \
	AttentionMirrorShare/Share \
	AttentionMirrorWebExt/WebExt \
	AttentionMirrorWebExt/WebExtMac \
	AttentionMirrorMac/AttentionMirrorMac; do
	tmpl="${t}.entitlements.template"
	if [ ! -f "$tmpl" ]; then
		echo "gen.sh: missing template $tmpl" >&2
		exit 1
	fi
	sed "s|__APP_GROUP_ID__|${app_group}|g" "$tmpl" > "${t}.entitlements"
done

exec xcodegen generate
