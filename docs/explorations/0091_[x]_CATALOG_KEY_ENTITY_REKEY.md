# Catalog-Key Entity Re-Key: Frozen Tokens Replace UUIDs In The Shortcuts Contract

## Problem Statement

The Shortcuts-facing identity of a target app (`TargetAppEntity.id`) is the
local database UUID (`Target.id`). That welds a public, persistent,
third-party contract — the value stored inside every automation the user
builds — to a private implementation detail. Consequences today:

- `AppDatabase`'s last-resort destructive reset orphans **every** automation
  (fresh UUIDs, dead bindings, no error until each one misfires).
- Every `SchemaHistory` migration is high-stakes because it must preserve
  `Target.id` values forever.
- A shortcut or automation carrying a binding is meaningless on any other
  install (this is what killed the pre-bound-links idea in 0092).

Decision (Ananta, 2026-08-06, in the 0092 session): re-key the entity to a
**frozen catalog token** — a stable string per `SchemeRegistry` entry,
independent of display name (Twitter → X) *and* scheme (Threads deep-links
via `barcelona://`). Ananta accepts rebinding existing automations; **the
hard requirement is zero data loss.**

## Executive Summary

This was correct-then, wrong-now design: when the intent shipped (0001/0031
era) users could create arbitrary custom apps, which have no natural key, so
the generated UUID was the only identity that covered everything. 0059's
catalog-only tracking created the natural key; this change catches the wire
contract up to it.

The change is four moves:

1. **Registry**: each `SchemeRegistry.Entry` gains a frozen, write-once,
   lowercase `key` ("instagram", "x", "disney-plus"). Keys are historical
   tokens — one going stale against a renamed app is correct, not a bug. A
   unit test hardcodes the full key list so changing one fails CI instead of
   silently breaking users' automations.
2. **Store**: `Target` gains `catalogKey: String?` (nil for grandfathered
   pre-0059 custom targets). Model change ⇒ **SchemaV6** + a migration stage
   that back-fills keys by matching `urlScheme` against the registry. Since
   `SchemaV3` (0065's CloudKit-legal shape) was the live models, V3 gets
   frozen as copies (the 0054 pattern) and V4 becomes the live shape.
   `MigrationTests` extends to V5 → V6.
3. **Wire**: `TargetAppEntity.id` becomes `String` — `catalogKey ??
   uuidString`. `TargetAppQuery` resolves catalog keys against the store
   (falling back to the registry for keys with no row yet, without creating
   anything), and keeps a best-effort legacy branch: an identifier that
   parses as a UUID resolves by `Target.id`, which covers grandfathered
   customs canonically and *may* keep old automations working (no longer
   gated on it — worst case Ananta and Chris re-pick the app once).
4. **Fire**: `ReflectBeforeOpeningIntent.perform()` maps the string ID back
   to a `Target` row (find-or-create, tracked, for a known catalog key with
   no row — an automation firing for an app is an unambiguous statement the
   user wants it intercepted). Everything downstream (`InterceptionGate`,
   `RetriggerGuard`, `AutomationVerification`, `ReflectionRouter`) keeps
   UUIDs; `Target.id` does not change, so reaches, reflections, and
   relationships are untouched.

## Current State In The Repository

- `AttentionMirror/Intents/TargetAppEntity.swift` — `id: UUID`;
  `TargetAppQuery.entities(for:)` filters `TargetStore.shared.all()` by UUID;
  `suggestedEntities()` maps `tracked()`.
- `AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift` — `perform()`
  feeds `target.id` (UUID) into `InterceptionGate.decide(targetId:)`,
  `AutomationVerification.recordFired(targetId:)`, `RetriggerGuard.stamp`,
  `ReflectionRouter.shared.begin(targetId:...)`. Rename warnings at the top
  document the persistent-contract discipline this doc extends to keys.
- `AttentionMirror/Core/SchemeRegistry.swift` — 33 entries; `Entry.id` is
  currently the scheme string (`scheme.isEmpty ? name : scheme`), used only
  as SwiftUI list identity. Doc comments already warn schemes drift.
- `AttentionMirror/Model/Target.swift` — `@Attribute(.unique) id: UUID`,
  mutable `displayName`/`urlScheme`, `isTracked` soft-untrack, cascade
  relationship to `Reach`.
- `AttentionMirror/Model/SchemaHistory.swift` — `SchemaV1`/`SchemaV2`/`SchemaV3`
  (frozen copies, plus `SchemaV4`, the last frozen by this change), `SchemaV6` (the live
  models), `MirrorMigrationPlan` with
  one lightweight stage. The V3 work must freeze V2 first.
- `MigrationTests` — proves V1 → V2 against a real on-disk store; the
  pattern to extend.
- Context docs: `0092_[x]_ICLOUD_SHORTCUT_LINKS.md` (the links closure
  record and this design's origin), 0059 (catalog ceiling), 0054 (migration
  discipline), 0031 (entity/parameter contract lessons).

## Design

### Frozen keys

```swift
struct Entry: Identifiable, Hashable {
    var id: String { key }          // stable list identity too
    /// Write-once historical token. NEVER change one — it is the value
    /// stored inside users' automations. A key going stale against a
    /// renamed app ("x" was once Twitter) is correct, not a bug.
    let key: String
    let name: String                // mutable display name
    let scheme: String              // mutable deep-link scheme
    ...
}
```

Key values are lowercase slugs of the display name at entry-creation time:
`instagram, tiktok, x, reddit, facebook, threads, snapchat, pinterest,
linkedin, tumblr, bereal, youtube, netflix, twitch, disney-plus, hulu,
spotify, whatsapp, messenger, telegram, discord, slack, imessage,
apple-news, substack, medium, amazon, ebay, temu, shein, tinder, hinge,
bumble` (33). The freeze test hardcodes exactly this list and asserts
uniqueness; adding an app extends the test, changing or removing a key
fails it with an explanation.

### Resolution

```mermaid
flowchart TD
    ID["entity identifier (String)"] --> P{parses as UUID?}
    P -- yes --> LU["Target by id\n(legacy automations +\ngrandfathered customs)"]
    P -- no --> CK["Target by catalogKey"]
    CK -- found --> E1[entity]
    CK -- none --> REG{key in SchemeRegistry?}
    REG -- yes --> E2["display-only entity from registry\n(no row created)"]
    REG -- no --> X[unresolved]
    LU -- found --> E1
    LU -- none --> X

    subgraph fire["perform() only"]
        E2 -.-> FC["find-or-create Target\n(tracked) at first fire"]
    end
```

`entities(for:)` never mutates the store. Creation happens only in
`perform()`: a known catalog key with no row means an automation fired for
an app the user never added in-app — creating it tracked reflects their
clear intent, and gives the reach somewhere to land. Legacy resolution
returns the entity under the *requested* UUID-string ID so an old binding
stays stable rather than being half-rewritten.

### Schema

```mermaid
erDiagram
    SchemeRegistry-Entry {
        string key "FROZEN wire token"
        string name "mutable"
        string scheme "mutable"
    }
    Target {
        uuid id "DB key - UNCHANGED"
        string catalogKey "NEW, optional, backfilled"
        string displayName
        string urlScheme
    }
    Reach {
        uuid id
    }
    SchemeRegistry-Entry ||--o| Target : "catalogKey (nil for grandfathered customs)"
    Target ||--o{ Reach : "untouched cascade"
```

SchemaV6 stage: custom stage (`didMigrate`) back-filling
`target.catalogKey` where `urlScheme` matches a registry entry's scheme;
customs stay nil. Everything else carries over untouched. The one data-loss
hazard is procedural, not design: shipping the column **without** declaring
V4 would fail to open existing stores and trigger the destructive reset —
the exact failure `SchemaHistory`'s discipline exists to prevent.

### What existing users see

Update installs → store migrates in place (all reaches/reflections/targets
intact) → previously built automations either keep working (if the legacy
branch resolves on-device) or show a broken/empty App field: re-pick the app
on the action, about a minute total. A missed one self-reports: it fires
into the existing `SetupIncompleteView` repair screen.

## Consequences (from the 0092 discussion, recorded)

- Bindings become semantic and portable: they survive resets, reinstalls,
  and migrations, and would resolve on any install.
- Migrations stop having to preserve the Shortcuts contract; the freeze
  test carries it instead.
- New forever-discipline: keys are write-once (test-enforced, replacing the
  weaker "preserve every UUID forever" obligation).
- Permanent small wart: the wire ID is "catalog key, or UUID-string for
  grandfathered customs."
- Not changed: interception behavior, reach counting, the corpus, deep
  links (`attentionmirror://reflect?target=<uuid>` is internal and stays
  UUID-based), macOS bundle-ID matching.

## Implementation Checklist

- [x] `SchemeRegistry.Entry` gains frozen `key`; all 33 entries keyed;
      `Entry.id` becomes `key`; write-once comment on the field.
- [x] Freeze test hardcoding the exact key list + uniqueness (new test
      file, e.g. `SchemeRegistryFreezeTests`).
- [x] `SchemaHistory`: freeze the prior live shape as copies (V3, then 0077's V4 on reconcile); add `SchemaV6` (live models) and the V5 → V6 stage
      with `catalogKey` backfill by scheme match.
- [x] `Target` (live model) gains `catalogKey: String?`; set at creation
      for catalog adds (`TrackedAppsView` path).
- [x] `TargetAppEntity.id` → `String`; `TargetAppQuery` resolution per the
      diagram (legacy UUID branch, catalog-key lookup, registry fallback,
      no store mutation).
- [x] `ReflectBeforeOpeningIntent.perform()` maps string ID → `Target` row
      (find-or-create tracked for known keys), then proceeds with the
      existing UUID-keyed internals unchanged.
- [x] Extend `MigrationTests` with V5 → V6: on-disk V5 store with targets
      (catalog + custom) and reaches → migrates, backfills keys, keeps
      reaches and custom targets' nil key.
- [x] 0092 checklist carry-overs: `ShortcutsApp.swift` comment pointing at
      0092; cross-reference notes in 0014 and 0032.
- [x] CLAUDE.md: note the frozen-key contract beside the existing migration
      discipline paragraph.

## Validation Checklist

- [x] Full test suite passes (freeze test, `MigrationTests` V1→…→V6).
- [x] App and Mac targets build.
- [x] Device (Ananta, 2026-09-08): update over the real store → history and
      targets intact, a new binding made through the picker works, and a
      fresh intercept records its reach. The load-bearing assumption held:
      **pre-0091 automations kept working without any rebinding** —
      AppIntents delivered the old UUID-typed identifiers into the
      String-typed parameter, so the legacy branch resolved them and nobody
      re-picked anything. The one-tap re-pick remains as the repair for any
      binding that ever fails to decode.
- [x] Device, best-effort only (not gating): the first-fire creation path —
      a binding whose catalog key has no `Target` row — arises from
      delete-and-reinstall while automations survive in Shortcuts, which is
      not reasonably testable on a real phone without destroying the store
      this change exists to protect. Covered by unit tests
      (`resolveOrCreate` + `TargetAppQuery` registry fallback); verify
      opportunistically if a fresh install ever presents itself.

## References

- `docs/explorations/0092_[x]_ICLOUD_SHORTCUT_LINKS.md` — origin analysis,
  head-to-head, and the links closure this replaces.
- 0059 (catalog ceiling), 0054 (SchemaHistory discipline), 0031
  (entity/parameter persistent-contract lessons), 0001 (original intent).
