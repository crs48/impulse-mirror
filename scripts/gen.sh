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

# Wire up the committed hooks (0070): pre-commit runs the tests for whatever
# areas a commit touches. Done here because gen.sh is the one script every
# developer must run before building, so the hooks self-install with no extra
# setup step. Harmless outside a work tree (CI checkouts included).
git config core.hooksPath .githooks 2>/dev/null || true

# resolve KEY — echo "<file>|<value>": the effective value of an xcconfig key
# and which file it came from. A key set in the git-ignored local override wins
# over the committed default (mirrors xcconfig "last assignment wins", since
# Signing.xcconfig includes the local file last).
#
# The file half matters: the local override is per-KEY, so "a local file exists"
# does NOT mean it is the one supplying signing. Since the ship identity became
# the committed default, the shipping developer keeps a local file for telemetry
# alone — and reporting that as "your override" is exactly the wrong answer.
resolve() {
	for cfg in Signing.local.xcconfig Signing.xcconfig; do
		[ -f "$cfg" ] || continue
		val=$(sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\\([^/]*\\).*/\\1/p" "$cfg" \
			| head -1 | sed 's/[[:space:]]*$//')
		if [ -n "$val" ]; then printf '%s|%s' "$cfg" "$val"; return 0; fi
	done
	return 1
}

# mark FILE — the provenance tag printed after a value.
mark() {
	[ "$1" = Signing.local.xcconfig ] && printf '  <- your local override'
	return 0
}

r=$(resolve DEVELOPMENT_TEAM || true); team=${r#*|}; team_src=${r%%|*}
r=$(resolve BUNDLE_ID_BASE || true);   base=${r#*|}; base_src=${r%%|*}
r=$(resolve APP_GROUP_ID || true);     app_group=${r#*|}; group_src=${r%%|*}

# BUNDLE_ID_PREFIX was renamed to BUNDLE_ID_BASE when the app's id stopped
# having a `.app` suffix appended to it (it IS the base now). An old local file
# still setting the dead key would otherwise fall through to the ship defaults
# in silence — the worst outcome, since it builds and signs as someone else.
if legacy=$(resolve BUNDLE_ID_PREFIX); then
	echo "gen.sh: ${legacy%%|*} sets BUNDLE_ID_PREFIX, which no longer exists." >&2
	echo "        Rename it to BUNDLE_ID_BASE — and note the meaning changed:" >&2
	echo "        it is now the app's FULL bundle id, not a prefix to which" >&2
	echo "        \".app\" is appended. If it read com.you.mirror before, it" >&2
	echo "        should read com.you.mirror.app now to keep the same id." >&2
	exit 1
fi

if [ -z "$app_group" ] || [ -z "$team" ] || [ -z "$base" ]; then
	echo "gen.sh: could not resolve signing values from Signing.xcconfig" >&2
	exit 1
fi

# Tell the developer exactly whose identity this build will use, and where each
# value came from, so a collaborator running on the committed ship defaults
# notices immediately.
echo "gen.sh: signing identity"
echo "        DEVELOPMENT_TEAM = $team$(mark "$team_src")"
echo "        BUNDLE_ID_BASE   = $base$(mark "$base_src")"
echo "        APP_GROUP_ID     = $app_group$(mark "$group_src")"
if [ "$team_src" = Signing.local.xcconfig ] \
	|| [ "$base_src" = Signing.local.xcconfig ] \
	|| [ "$group_src" = Signing.local.xcconfig ]; then
	echo "        (Signing.local.xcconfig is overriding the ship defaults)"
else
	if [ -f Signing.local.xcconfig ]; then
		# A local file that sets no signing values is the shipping developer's
		# normal state (telemetry only), so this stays one quiet line rather
		# than the full walkthrough below.
		echo "        (committed ship defaults — your Signing.local.xcconfig"
		echo "         sets no signing values. Right if you are the shipping"
		echo "         developer; otherwise add your three. See README > Signing.)"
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

# The Release bundle carries exactly one prompt: ReviewPrompt.current.
# project.yml names the OTHER versions (EXCLUDED_SOURCE_FILE_NAMES), so bumping
# `current` without editing that list ships a build whose only prompt file is
# the one nobody loads — a weekly review that returns "" for its system prompt,
# in Release only, discovered by a user. Checked here because this is the one
# step between editing either file and having a project to build.
python3 - <<'PY' || exit 1
import re, sys, pathlib

current = re.search(r'static let current = "(v\d+)"',
                    pathlib.Path('AttentionMirror/Review/ReviewPrompt.swift').read_text()).group(1)
on_disk = {p.stem.removeprefix('review-prompt-')
           for p in pathlib.Path('AttentionMirror/Review/Prompts').glob('review-prompt-*.txt')}
# Comment lines are stripped first: the block right above the list explains
# which version ships by naming it, and a regex over the raw file would read
# that prose as an exclusion.
project = '\n'.join(line for line in pathlib.Path('project.yml').read_text().splitlines()
                    if not line.lstrip().startswith('#'))
excluded = set(re.findall(r'review-prompt-(v\d+)\.txt', project))

problems = []
if current not in on_disk:
    problems.append(f"ReviewPrompt.current is {current}, but Prompts/review-prompt-{current}.txt does not exist")
if current in excluded:
    problems.append(f"project.yml excludes review-prompt-{current}.txt from Release — that is the one version that must ship")
for missing in sorted(on_disk - excluded - {current}):
    problems.append(f"review-prompt-{missing}.txt is not in project.yml's Release exclusion list — it would ship as dead weight")
for ghost in sorted(excluded - on_disk):
    problems.append(f"project.yml excludes review-prompt-{ghost}.txt, which does not exist")

if problems:
    print("gen.sh: the Release prompt set is inconsistent.", file=sys.stderr)
    for p in problems:
        print(f"        - {p}", file=sys.stderr)
    print("        Fix project.yml's EXCLUDED_SOURCE_FILE_NAMES (iOS target) and re-run.",
          file=sys.stderr)
    sys.exit(1)
print(f"gen.sh: Release ships review-prompt-{current}.txt only "
      f"({len(on_disk) - 1} lab-only versions excluded)")
PY

exec xcodegen generate
