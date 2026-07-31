# Attention Mirror — Configurable Tracked Apps (and the Statistics That Follow)

> **Status:** Exploration. The user wants people to **curate which apps they
> track** — during onboarding and later in Settings — and have the in-moment
> "which app?" picker ([`WhichAppView`](../../AttentionMirror/Reflection/WhichAppView.swift))
> show exactly that set. Because every statistic in the app is already computed
> _per target_, curating the list is the same thing as **configuring the
> statistics**. Decision locked by the user: **keep the single multi-app
> Shortcuts automation + in-app chooser (0013); do _not_ go to per-app
> automations.**
>
> **Superseded in part by [0059](0059_%5B_%5D_CATALOG_ONLY_APP_TRACKING.md) (July
> 2026).** Two recommendations here are void. Item 5 (scheme-less apps: "I don't
> know it / it has none — track anyway") described `AddTargetView`, which is
> deleted; the optional-scheme *model* change it asked for survives, since the
> registry ships schemeless-tolerant targets and macOS creates them. Item 6
> ("Other" → add, promoting an unlisted app from the chooser) can no longer exist:
> there is no add path to promote into. `WhichAppView` itself was replaced long
> before this by `AskAppView`, which only picks among tracked targets. The curation
> thesis this doc is really about — the tracked set is the statistics set — holds,
> and `TrackedAppsView` is that screen. (This doc's own status note was already
> stale: the locked decision against per-app automations was reversed by 0031.)

## Problem Statement

Today the set of apps the user can reflect on / see stats for is the `Target`
list, seeded by [`SeedData`](../../AttentionMirror/Model/SeedData.swift) and
editable on the home screen ([`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift)).
Onboarding only connects **one** app ([`PickAppStep`](../../AttentionMirror/Onboarding/OnboardingFlow.swift)),
and there is **no Settings surface** dedicated to managing the tracked set — it's
mixed into the home list. The user wants the tracked set to be a **first-class,
user-curated concept** that:

1. is chosen up front (multi-select) during onboarding, and editable later in Settings;
2. drives the in-moment picker (`WhichAppView`) — show *my* apps, nothing else;
3. drives the mirror — stats exist for exactly the apps I chose to track;
4. coexists with **one** multi-app Shortcuts automation, with as little
   "two lists that must match" confusion as possible.

The honest tension: there are **two separate app selections** — the apps the user
ticks inside the **Shortcuts automation** (which apps *fire* the reflection), and
the apps in our **in-app tracked list** (which apps we *recognize + chart*). iOS
gives us no way to reconcile them automatically (0013). The spec's job is to make
the in-app list the single source of truth we control, and reduce the seam to the
automation to clear guidance + a gentle reconcile.

## Executive Summary

- **~70% already exists.** `Target` is a full model; `AddTargetView` curates
  arbitrary apps; `TargetsListView` does add/delete/reorder; `WhichAppView`
  **already** renders `@Query(sort: \Target.sortOrder) targets`; `MirrorStats` is
  already per-target. "Configurable statistics" largely *falls out* of editing the
  target list — we mostly need to **surface and reframe** it, not build new plumbing.
- **The genuinely new work is small and UI-shaped:** (a) a **multi-select**
  onboarding step ("pick the apps you want to track") replacing the single
  `PickAppStep`; (b) a **"Tracked apps" Settings screen** (really a thin reuse of
  the existing list + `AddTargetView`); (c) first-class support for
  **scheme-less apps** (track stats, no deep-link-back); (d) **alignment copy**
  tying the in-app list to the one Shortcuts automation.
- **Data-model change:** add a soft **`isTracked` flag** (default `true`) plus an
  optional `urlScheme` (+ computed `canDeepLink`). The flag is load-bearing: it lets
  "stop tracking" **preserve all history** instead of cascade-deleting it — the
  current `.cascade` delete rule would otherwise wipe an app's entire `Attempt` log,
  violating the "never delete history" ethos (0003). Hard delete stays available as
  a separate, confirmed, destructive action.
- **The picker's "Other" stays**, but gains a path to **promote an unlisted app
  into the tracked set** on the spot, so the list grows from real usage.
- **Don't try to read the automation's app set.** Instead, treat the in-app list
  as canonical and give the user a "make your automation match this list"
  affordance (copyable app-name list + deep link into Shortcuts).

## Current State In The Repository

| Concern | Where | State |
|---|---|---|
| Tracked-app model | [`Target.swift`](../../AttentionMirror/Model/Target.swift) | `displayName`, `urlScheme`, `sfSymbol`, `isSensitive`, `isPro`, `sortOrder`, `attempts`. Solid. |
| Add / curate an app | [`AddTargetView.swift`](../../AttentionMirror/Targets/AddTargetView.swift) | Known-app suggestions + custom name/scheme/symbol. `urlScheme` currently **required** (`isValid` needs a non-empty normalized scheme). |
| Known schemes | [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift) | 6 apps + `normalize()`. The obvious place to grow. |
| Manage list (home) | [`TargetsListView.swift`](../../AttentionMirror/Targets/TargetsListView.swift) | List + add/delete/reorder + empty state. Already a de-facto "tracked apps" manager. |
| In-moment picker | [`WhichAppView.swift`](../../AttentionMirror/Reflection/WhichAppView.swift) | **Already** `@Query(sort: \Target.sortOrder) targets` → buttons + **"Other"** (grace-window bypass, no scheme). |
| Per-app stats | [`MirrorStats.swift`](../../AttentionMirror/Mirror/MirrorStats.swift) | All reads keyed by `target`. Already "configurable" by editing the list. |
| Onboarding | [`OnboardingFlow.swift`](../../AttentionMirror/Onboarding/OnboardingFlow.swift) | `welcome → demo → pickApp(single) → automation → liveTest → done`. `PickAppStep` picks **one** `Target`. |
| Automation setup copy | [`SetupGuide.swift`](../../AttentionMirror/Help/SetupGuide.swift) (`multiApp:`) | Already teaches the **one automation, select all apps** flow. |
| Settings hub | [`SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift) | Subscription, check-ins, journal… **no tracked-apps section yet**. |
| Quick-mode rationale | [0013](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md) | Why the chooser exists; iOS won't pass the triggering app. |

**Takeaway:** the data and the consumers are in place. This is a *curation-UX +
small-model-relaxation* feature, not an architecture change.

## External Research

- **iOS does not expose the triggering app** to a multi-app automation's actions
  (confirmed in 0013 and re-verified). The in-app picker is mandatory; there is no
  API to auto-sync our list to the automation's app set.
  ([Apple — personal automation triggers](https://support.apple.com/guide/shortcuts/setting-triggers-apde31e9638b/ios))
- **No API discovers an app's URL scheme.** `LSApplicationQueriesSchemes` only
  gates `canOpenURL` (50-scheme cap) and still needs you to *know* the scheme.
  So scheme-less apps can be **tracked statistically** but **not deep-linked back**.
- **`FamilyActivityPicker` (Family Controls)** is the only system UI that selects
  *any* installed app — but returns opaque tokens, can't host our reflection, and
  can't open our app (0001). It remains the "Firm Mode" roadmap option, not part of
  this spec.
- **Prior art (one sec, Opal, ScreenZen):** all let the user curate a list of apps
  and accept that the curation lives in two places (their app + the Shortcuts/Screen
  Time selection). The accepted UX is *clear instructions + a checklist*, not magic
  reconciliation. We should match that bar.

## Key Findings

1. **"Stop tracking" must preserve history → needs a soft `isTracked` flag.** The
   `Target → Attempt` relationship is `.cascade`, so deleting to untrack would erase
   the app's whole log — against the "never delete history" ethos (0003). Untracking
   flips a flag (data kept, reversible); deleting data is a separate, confirmed action.
2. **Statistics are already configurable** — they're per-`Target`. Curate the
   list and the mirror/sparklines/heatmap follow for free.
3. **`urlScheme` being required is the one real blocker** to "track any app." Relax
   it: a `Target` with no scheme is trackable; we just can't deep-link back (the
   reflection ends by getting out of the way, like today's "Other").
4. **Onboarding is single-app today**; the user explicitly wants multi-select.
5. **The automation seam is unavoidable** but manageable: make the in-app list
   canonical and offer "update your automation to match" (copy names + open
   Shortcuts), plus verification via `AutomationVerification.hasAnyFired()`.
6. **"Other" is the growth hook.** When an unlisted app fires, let the user add it
   to the tracked set right there, so the list converges on reality.

## Options And Tradeoffs

### A. Curation surface — where does the user edit the tracked set?

```mermaid
flowchart TD
    Q{Where to manage tracked apps?}
    Q --> A1["A1 · Reuse TargetsListView as-is<br/>(home screen = the manager)"]
    Q --> A2["A2 · New 'Tracked apps' Settings screen<br/>that reuses the same list + AddTargetView"]
    Q --> A3["A3 · Both: home stays, Settings adds an entry point"]
    A1 --> A1n["Zero new UI; but 'tracked set' isn't a named concept,<br/>and onboarding still needs its own multi-select"]
    A2 --> A2n["Names the concept; one obvious place;<br/>slight duplication with home list"]
    A3 --> A3n["✅ Lowest friction: home for power users,<br/>Settings entry for discoverability. Shared components."]
    style A3n fill:#d6f5d6,stroke:#2e7d32
```

**Pick A3** — keep `TargetsListView` as the manager, extract a reusable
`TrackedAppsList` view, and link to it from a new **Settings → "Apps you track"**
row. Onboarding's multi-select reuses the same component.

### B. Data model — how is "tracked" + "scheme-less" represented?

> **Data retention is the deciding factor.** `Target` today is
> `@Relationship(deleteRule: .cascade, inverse: \Attempt.target)`, so **deleting a
> `Target` cascade-deletes all its `Attempt`s** — the whole history. That violates
> the app's own ethos (*"we never delete history"*,
> [`Entitlements.swift`](../../AttentionMirror/Core/Entitlements.swift) / 0003).
> Therefore **"stop tracking" must NOT be a delete.** This rules out
> "presence-in-list == tracked" as the *only* mechanism.

| Option | Tracked = | "Stop tracking" keeps data? | Verdict |
|---|---|---|---|
| B0 · Presence only, delete to untrack | row exists | ❌ cascade wipes history | ✖️ Violates "never delete" |
| B1 · Presence only, `deleteRule: .nullify` | row exists | ⚠️ rows survive but orphaned (`target == nil`) → unattributable, vanish from the per-app mirror | ✖️ "Persists" in DB but not *viewable* |
| **B2 · Soft `isTracked` flag (+ `urlScheme` optional)** | `isTracked == true` | ✅ flag flip; row + attempts untouched, mirror still viewable, reversible | ✅ **Recommended** |
| B3 · Separate `TrackedApp` entity | row exists | ✅ | ✖️ Duplicates `Target`; rewrites every consumer |

**Pick B2.** Add `var isTracked: Bool = true`. Two distinct user actions:

- **Stop tracking (soft, default in Settings):** `isTracked = false`. Hidden from
  the picker (`WhichAppView` query filters `isTracked`) and from "active" stats, but
  the `Target` and its `Attempt`s are **kept and still viewable** (e.g. an
  "Archived / not tracked" section), and re-enabling restores it instantly.
- **Delete app & its data (hard, explicit + confirmed):** keep the existing
  `.cascade` delete, but only behind a destructive confirmation that names the count
  ("This erases N reflections — can't be undone").

Also allow empty `urlScheme`; add `var canDeepLink: Bool { !urlScheme.isEmpty }`.
(Statistics already key on the `Target`, so nothing downstream changes except the
picker/active-stats queries gaining an `isTracked` filter.)

### C. Onboarding — single vs multi-select

- **C1 (today):** pick one → set up automation → live test. Simple, but the user
  ends with one tracked app and has to discover how to add more.
- **C2 (recommended):** **multi-select** "pick the apps you want to track," then
  teach the **one** multi-app automation covering all of them, then live-test with
  any of them (`hasAnyFired`). Matches the locked quick-mode decision and the
  user's ask. The first picked app can seed the automation copy/example.

### D. The automation seam

```mermaid
sequenceDiagram
    actor User
    participant AM as Attention Mirror (tracked list = canonical)
    participant SC as One multi-app Shortcuts automation
    User->>AM: Curate tracked apps (onboarding/settings)
    AM-->>User: "Add these same apps to your automation" (copy names + Open Shortcuts)
    User->>SC: Select the same apps · Is Opened · Run Immediately
    Note over AM,SC: No API to read SC's set — alignment is guided, then verified
    User->>AM: Open one app → chooser shows MY tracked apps → reflect
    AM-->>User: ✓ verified (AutomationVerification.hasAnyFired)
```

Don't attempt reconciliation; **guide + verify**. Optionally show a soft banner
("Tracking 6 apps — make sure your automation includes them") with a one-tap
copy-all-names + Open Shortcuts.

## Recommendation

**Treat the `Target` list as the user's canonical "tracked apps" set. Surface it
as a named concept in onboarding (multi-select) and Settings (reusing the existing
list + `AddTargetView`), relax `urlScheme` to optional so any app can be tracked
(deep-link only when we have a scheme), and keep the in-app picker + mirror driven
by that list (already true). Bridge to the single Shortcuts automation with
guidance + verification, never auto-sync.**

Concretely:

1. **Model:** add `isTracked` (default `true`) and allow empty `urlScheme` (+
   `canDeepLink`). No new entity. "Stop tracking" flips `isTracked` (keeps history);
   "Delete app & data" is a separate confirmed cascade.
2. **Reusable component:** extract `TrackedAppsList` (rows + add/delete/reorder)
   from `TargetsListView`; reuse on home, in Settings, and in onboarding.
3. **Onboarding:** replace `PickAppStep` with `PickAppsStep` (multi-select, “pick
   the apps you want to track — you can change this anytime”). Keep `setupTargetId`
   = the first selected, to drive the automation example + live test.
4. **Settings:** add **"Apps you track"** → pushes `TrackedAppsList`.
5. **Scheme-less apps:** `AddTargetView` lets the user skip the scheme ("I don't
   know it / it has none — track anyway"); reflection for a `Target` with
   `!canDeepLink` ends like "Other" (log the outcome, grace-window out).
6. **"Other" → add:** in `WhichAppView`, offer "＋ Track a new app" alongside the
   bypass, promoting an unlisted app into the set.
7. **Alignment:** a "Make your automation match" affordance (copy all tracked app
   names + Open Shortcuts) in onboarding's automation step and Settings.

## Example Code

> Illustrative; not compile-checked.

**Model relaxation ([`Target.swift`](../../AttentionMirror/Model/Target.swift)):**

```swift
var isTracked: Bool = true   // soft on/off — untracking keeps the row + attempts
var urlScheme: String        // now may be "" — scheme-less apps are trackable
var canDeepLink: Bool { !urlScheme.isEmpty }
// deleteRule stays .cascade, but is reached ONLY via an explicit "delete data" action.
```

**Two actions, only one destroys data:**

```swift
// Settings toggle — reversible, history preserved:
func setTracking(_ on: Bool, _ target: Target) { target.isTracked = on; try? ctx.save() }

// Explicit, confirmed, destructive:
func deleteAppAndData(_ target: Target) {       // behind a .confirmationDialog
    ctx.delete(target)                          // cascade removes its Attempts
    try? ctx.save()
}
```

**Picker + active stats filter on the flag:**

```swift
@Query(filter: #Predicate<Target> { $0.isTracked }, sort: \Target.sortOrder)
private var trackedTargets: [Target]
```

**Untracked apps stay viewable** (the mirror is read from existing attempts; an
"Archived / not tracked" section in the tracked-apps screen links to each one's
`MirrorView`).

**Reused list, new Settings entry ([`SettingsView.swift`](../../AttentionMirror/Settings/SettingsView.swift)):**

```swift
Section("Tracking") {
    NavigationLink {
        TrackedAppsList()          // extracted from TargetsListView
    } label: {
        Label("Apps you track", systemImage: "square.grid.2x2")
    }
} footer: {
    Text("These are the apps the picker offers and the mirror charts. Add the same apps to your one Shortcuts automation.")
}
```

**Multi-select onboarding step:**

```swift
private struct PickAppsStep: View {
    @Query(sort: \Target.sortOrder) private var targets: [Target]
    var onContinue: () -> Void
    @State private var selected: Set<UUID> = []   // or just rely on list membership
    var body: some View {
        VStack {
            Text("Pick the apps you want to track")
            Text("Choose as many as you like — you can change this anytime.")
            TrackedAppsList(selectable: true, selection: $selected)
            Button("Continue", action: onContinue)
                .disabled(selected.isEmpty)
        }
    }
}
```

**Reflection respects `canDeepLink` ([`ReflectionView.swift`](../../AttentionMirror/Reflection/ReflectionView.swift) `proceed`):**

```swift
private func proceed(reason: Reason?) {
    log(outcome: Outcome.opened, reason: reason)
    if !isDemo, target.canDeepLink, let url = URL(string: target.urlScheme) {
        ReflectCooldown.stamp(target.id)
        openURL(url) { _ in onFinish() }
    } else {
        // Tracked but scheme-less: we logged it; just get out of the way.
        if !isDemo { ReflectCooldown.stamp(target.id) }
        onFinish()
    }
}
```

## The data → UI flow (after this change)

```mermaid
flowchart LR
    subgraph Curate
      OB["Onboarding: pick apps (multi)"]
      ST["Settings: Apps you track"]
      HM["Home list"]
    end
    OB & ST & HM --> T[("Target list<br/>(SwiftData)")]
    T --> WP["WhichAppView (picker)"]
    T --> MS["MirrorStats / mirror"]
    WP --> RF["ReflectionView<br/>deep-link iff canDeepLink"]
    RF --> AT[("Attempt log")]
    AT --> MS
    style T fill:#eef,stroke:#3355bb
```

## App tracking lifecycle (data is never lost on untrack)

```mermaid
stateDiagram-v2
    [*] --> Tracked: add app (isTracked = true)
    Tracked --> Untracked: Stop tracking (flag flip)
    Untracked --> Tracked: Resume tracking
    note right of Untracked
        Row + all Attempts KEPT.
        Hidden from picker & active stats.
        Mirror still viewable (read-only).
    end note
    Tracked --> Deleted: Delete app & data (confirm)
    Untracked --> Deleted: Delete app & data (confirm)
    Deleted --> [*]: cascade removes Attempts
```

## Risks And Open Questions

- **Two-list confusion (in-app vs automation).** *Mitigation:* canonical in-app
  list + "make automation match" copy/verify; never claim we can read the automation.
- **Scheme-less apps feel second-class** (no return trip). *Mitigation:* honest
  copy ("we'll track it; iOS won't let us send you back automatically"); the
  grace-window means the user just returns themselves.
- **Empty `urlScheme` ripples.** Audit every `URL(string: target.urlScheme)` /
  `canOpenURL` site (`ReflectionView.proceed`, `Diagnostics`, `SchemeRegistry`).
- **Onboarding length.** Multi-select must stay fast — preselect a couple of common
  apps, allow "skip for now," keep the demo-first aha (0011) intact.
- **Free-tier cap (0006).** `Entitlements.freeAppLimit = 2`. Does curating many
  tracked apps collide with the gate? Decide: cap applies to tracked count, or only
  to deep-linkable targets. **Open question.**
- **Sensitive apps (0002).** Tracked + `isSensitive` should still be hidden from
  shares/archetype; confirm the curation UI exposes the toggle.
- **Reorder semantics.** Picker order = `sortOrder`; make sure onboarding multi-select
  assigns sane `sortOrder`s.
- **Home-list swipe-to-delete is currently a hard cascade delete.** Reframe it: swipe =
  "stop tracking" (soft), with hard delete moved to an explicit confirmed action — so
  no one nukes their history with a stray swipe.
- **Untracked apps and aggregate stats.** Decide whether archetype / cross-app rollups
  (0007) include untracked apps' history (they're still real data) or only active ones.

## Implementation Checklist

- [ ] `Target`: add `isTracked: Bool = true`; allow empty `urlScheme`; add `canDeepLink`. Migration check (existing rows default to tracked, unaffected).
- [ ] Filter the picker + active stats on `isTracked` (`WhichAppView`, `MirrorView`/home as appropriate); untracked apps drop out of both.
- [ ] Settings tracked-apps screen: a **"Stop tracking"** toggle (soft, keeps data) and a separate **"Delete app & its data"** behind a `.confirmationDialog` that names the reflection count.
- [ ] Reframe `TargetsListView.delete` (swipe) as soft "stop tracking"; move hard delete to the explicit confirmed action.
- [ ] An **"Archived / not tracked"** section linking each untracked app to its read-only `MirrorView`.
- [ ] Extract `TrackedAppsList` from [`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift) (rows, add, delete, reorder), with an optional `selectable`/multi-select mode.
- [ ] [`AddTargetView`](../../AttentionMirror/Targets/AddTargetView.swift): make scheme optional ("I don't know it — track anyway"); update `isValid`; clarify the footer.
- [ ] Grow [`SchemeRegistry.known`](../../AttentionMirror/Core/SchemeRegistry.swift) with more common apps (lower scheme-entry friction).
- [ ] Onboarding: replace `PickAppStep` with `PickAppsStep` (multi-select); set `setupTargetId` = first selected; keep automation/liveTest steps.
- [ ] [`SettingsView`](../../AttentionMirror/Settings/SettingsView.swift): add **"Apps you track"** → `TrackedAppsList`.
- [ ] [`WhichAppView`](../../AttentionMirror/Reflection/WhichAppView.swift): add "＋ Track a new app" next to "Other"; promote unlisted apps into the set.
- [ ] [`ReflectionView.proceed`](../../AttentionMirror/Reflection/ReflectionView.swift): gate deep-link on `canDeepLink`; scheme-less path stamps cooldown + finishes.
- [ ] Audit other `urlScheme` consumers (`Diagnostics`, any `canOpenURL`).
- [ ] "Make your automation match" affordance (copy all tracked app names + Open Shortcuts) in automation step + Settings.
- [ ] Resolve the free-tier cap interaction (0006) and confirm sensitive-app handling (0002).

## Validation Checklist

- [ ] In onboarding I can select **multiple** apps; all appear in the picker and the mirror afterward.
- [ ] Settings → "Apps you track" edits the same list; add/remove/reorder reflects immediately in `WhichAppView` and the mirror.
- [ ] A **scheme-less** app can be added, appears in the picker, logs attempts, and ends the reflection gracefully (no broken deep-link, no loop).
- [ ] A **known-scheme** app still deep-links back correctly (no regression).
- [ ] "Other" → "Track a new app" adds it to the set and it persists.
- [ ] **Stop tracking** an app: it disappears from the picker + active stats, but its history is **fully preserved** and viewable in the archived section; **resuming** tracking restores it intact.
- [ ] **Delete app & its data** is the only path that removes history, and only after an explicit confirmation naming the count.
- [ ] A stray home-list swipe does **not** silently destroy an app's history.
- [ ] Statistics shown == exactly the curated tracked set; no orphan/un-tracked apps charted.
- [ ] The single multi-app automation still fires the chooser; `AutomationVerification.hasAnyFired()` lights up verification.

## References

- Internal: [0001 — Interception & shield limits](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0011 — Onboarding flow](0011_%5Bx%5D_ONBOARDING_FLOW.md) ·
  [0013 — Simpler multi-app automation](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md) ·
  [0002 — Sensitive gating](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) ·
  [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md)
- Code: [`Target`](../../AttentionMirror/Model/Target.swift) ·
  [`WhichAppView`](../../AttentionMirror/Reflection/WhichAppView.swift) ·
  [`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift) ·
  [`AddTargetView`](../../AttentionMirror/Targets/AddTargetView.swift) ·
  [`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift) ·
  [`MirrorStats`](../../AttentionMirror/Mirror/MirrorStats.swift) ·
  [`OnboardingFlow`](../../AttentionMirror/Onboarding/OnboardingFlow.swift) ·
  [`SettingsView`](../../AttentionMirror/Settings/SettingsView.swift)
- Apple: [Personal automation triggers](https://support.apple.com/guide/shortcuts/setting-triggers-apde31e9638b/ios)
