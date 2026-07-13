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

# resolve KEY — echo the effective value of an xcconfig key. A key set in the
# git-ignored local override wins over the committed default (mirrors xcconfig
# "last assignment wins", since Signing.xcconfig includes the local file last).
resolve() {
	for cfg in Signing.local.xcconfig Signing.xcconfig; do
		[ -f "$cfg" ] || continue
		val=$(sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\\([^/]*\\).*/\\1/p" "$cfg" \
			| head -1 | sed 's/[[:space:]]*$//')
		if [ -n "$val" ]; then printf '%s' "$val"; return 0; fi
	done
	return 1
}

team=$(resolve DEVELOPMENT_TEAM || true)
prefix=$(resolve BUNDLE_ID_PREFIX || true)
app_group=$(resolve APP_GROUP_ID || true)

if [ -z "$app_group" ] || [ -z "$team" ] || [ -z "$prefix" ]; then
	echo "gen.sh: could not resolve signing values from Signing.xcconfig" >&2
	exit 1
fi

# Tell the developer exactly whose identity this build will use, so a
# collaborator running on the committed ship defaults notices immediately.
echo "gen.sh: signing identity"
echo "        DEVELOPMENT_TEAM = $team"
echo "        BUNDLE_ID_PREFIX = $prefix"
echo "        APP_GROUP_ID     = $app_group"
if [ -f Signing.local.xcconfig ]; then
	echo "        (from your Signing.local.xcconfig override)"
else
	echo "        (committed ship defaults — no Signing.local.xcconfig)"
	echo ""
	echo "  If this is NOT your Apple Developer team, set up your own signing:"
	echo "    cp Signing.local.xcconfig.example Signing.local.xcconfig"
	echo "    \$EDITOR Signing.local.xcconfig   # your team / prefix / app group"
	echo "    ./scripts/gen.sh"
	echo "  Then register your App Group under your team (Xcode > Signing &"
	echo "  Capabilities > Try Again, or developer.apple.com > Identifiers >"
	echo "  App Groups). See README > Signing."
	echo ""
fi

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
