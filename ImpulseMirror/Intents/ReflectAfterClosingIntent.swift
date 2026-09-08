#if DEBUG
import AppIntents
import Foundation
import SwiftData
#if canImport(UIKit)
import UIKit
#endif

/// The close-side entry point (0087). A user wires this action into a
/// Shortcuts "Is Closed" automation beside the open automation; when they
/// leave the target app, the automation runs this intent, which guards and —
/// when the close earns it — posts the quiet session question. Prototype:
/// DEBUG-only, armed by the developer mode toggle (`ReflectionTiming`).
///
/// **Background-only, always.** Unlike `ReflectBeforeOpeningIntent` this
/// never escalates to the foreground: on close there is no onward
/// destination to hand the user to (iOS offers an app no way to background
/// itself or open the home screen), so foregrounding here would strand them
/// in Impulse Mirror. The notification is the whole delivery; a tap on it is
/// the user choosing to come in.
///
/// ⚠️ **DO NOT RENAME THIS TYPE OR ITS `target` PROPERTY** (0055 audit, same
/// as the open intent): the Swift type name IS the action's persistent
/// Shortcuts id and the property name IS its stored parameter key. The DEBUG
/// gate does not burn the name — a Release build simply ships without the
/// action until the feature graduates.
struct ReflectAfterClosingIntent: AppIntent {
    static var title: LocalizedStringResource = "Reflect After Closing"
    static var description = IntentDescription(
        "Ask how your time in an app felt, a moment after you leave it."
    )

    #if os(iOS)
    /// Background, full stop — no foreground member at all, so no path in
    /// this intent can ever escalate.
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }
    #endif

    /// The same nil-tolerant App field as the open intent, for the same
    /// reason: an unset field must stay `nil` (and be silently ignored below)
    /// rather than becoming Shortcuts' "Ask Each Time".
    @Parameter(title: "App (required ⚠️)")
    var target: TargetAppEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$target, .hasNoValue) {
            Summary("Reflect in Impulse Mirror after closing \(\.$target). Select the same app as this automation's trigger.")
        } otherwise: {
            Summary("Reflect in Impulse Mirror after closing \(\.$target).")
        }
    }

    func perform() async throws -> some IntentResult {
        // Every fire records its outcome for the Developer row
        // (`CloseReflectDiagnostics`): the whole pipeline is invisible —
        // background intent, quiet delivery — and "did the automation even
        // fire" was unanswerable on device without this.
        //
        // Before-mode is the default state, so it must also be the cheap one
        // (0087 review): one UserDefaults bool, decided before any actor hop
        // or store fetch. The same input still reaches `decide` in `gather`
        // so the pure guard's contract stays whole for the tests.
        guard ReflectionTiming.afterClosingEnabled else {
            CloseReflectDiagnostics.record("fired, mode off")
            return .result()
        }
        #if os(iOS)
        // Lazy expiry (0087): any close fire, for any app, sweeps questions
        // that went unanswered past their TTL.
        CloseReflectNotice.expireStaleQuestions()
        #endif
        // No app configured → nothing to ask about. Unlike the open intent
        // there is no incomplete-setup screen here: this action never
        // foregrounds, and a misconfigured close automation failing silently
        // costs a question, not an interception.
        guard let target else {
            CloseReflectDiagnostics.record("fired with no app set")
            return .result()
        }
        // 0091 — the entity's id is a wire token (catalog key, or a legacy UUID
        // string), not the row's UUID. Read-only resolution on purpose, unlike
        // the open intent's first-fire creation: this action never foregrounds,
        // and a close for an app this store has no row for costs a question,
        // not an interception — it must not mint a target.
        guard let targetId = await MainActor.run(body: {
            TargetStore.shared.resolve(entityId: target.id)
        }) else {
            // Two different silences, told apart for the Developer row: a known
            // catalog key that resolves to nothing is a valid binding — either
            // no row exists yet (this action never mints, by design; the first
            // OPEN fire does) or the row's key stamp hasn't reconciled — while
            // a foreign identifier is a binding that needs re-picking.
            let knownKey = SchemeRegistry.entry(forKey: target.id) != nil
            CloseReflectDiagnostics.record(knownKey
                ? "fired before this app's mirror exists (or its key is unstamped)"
                : "fired with an unresolvable app binding")
            return .result()
        }

        // One hop: the verdict and the display name resolve against the same
        // read of the store, so the posted question cannot name a target the
        // verdict did not see.
        let firedAt = Date()
        let (verdict, name) = await MainActor.run { Self.gather(targetId: targetId) }
        guard case .post = verdict else {
            CloseReflectDiagnostics.record(verdict.brief)
            return .result()
        }

        // Stamp NOW, not after the settle (0087 review): the debounce exists
        // for the trigger double-firing one close seconds apart, and a stamp
        // that lands after a 4s sleep with a 3s window can never catch one.
        // A stamp burned on a fire that then fails to post costs 3 quiet
        // seconds; a duplicate banner costs trust. The stamp window is
        // shorter than the settle sleep, though, so a double-fire 3-4s out
        // outlives it — `beginAsking` guards that in-between (0087 review
        // pass 4): while an earlier fire for this target is still inside
        // its sleep, this one stands down.
        guard await CloseRetriggerGuard.beginAsking(targetId) else {
            CloseReflectDiagnostics.record("skipped: already asking")
            return .result()
        }
        defer { Task { await CloseRetriggerGuard.endAsking(targetId) } }
        CloseRetriggerGuard.stamp(targetId)

        // Settle, then look again (device find, 2026-08-28): a close fire can
        // arrive WITH an open — a misconfigured automation with both Is
        // Opened and Is Closed checked, or iOS delivering a deferred close at
        // the next launch — and the question would then post while the user
        // is inside the app it asks about. An open-side stamp landing after
        // this fire arrived is that open announcing itself; a real departure
        // is followed by nothing.
        try? await Task.sleep(for: .seconds(4))
        let openArrived = await MainActor.run {
            (RetriggerGuard.lastStamp(targetId) ?? .distantPast) > firedAt
        }
        guard !openArrived else {
            CloseReflectDiagnostics.record("skipped: an open arrived with it")
            return .result()
        }

        #if os(iOS)
        if await CloseReflectNotice.post(targetId: targetId, targetName: name) {
            CloseReflectDiagnostics.record("posted the question")
        } else {
            CloseReflectDiagnostics.record("notifications refused")
        }
        #endif
        return .result()
    }

    /// Everything `CloseReflectGuard.decide` needs, read in one hop on the
    /// main actor (the store, the pauses, and the stamps all live there or
    /// in UserDefaults), plus the display name the notification will carry.
    ///
    /// Internal, with a nil-defaulted injectable context, so
    /// `CloseReflectTests` can pin the anchor predicate against an in-memory
    /// store (the nil default rather than `= AppDatabase.shared.context` for
    /// the actor-isolation reason `CloseReflectNotice.handle` documents).
    @MainActor
    static func gather(targetId: UUID, now: Date = Date(),
                       ctx: ModelContext? = nil,
                       foreground: Bool? = nil) -> (CloseReflectGuard.Verdict, String) {
        let ctx = ctx ?? AppDatabase.shared.context
        // The intent runs in-process, so "is our own UI up right now" is one
        // honest read: a phantom close (our intercept covering the target)
        // always fires while we are foreground. Injectable because the test
        // host is, itself, a foreground app.
        #if canImport(UIKit)
        let ownAppForeground = foreground ?? (UIApplication.shared.applicationState == .active)
        #else
        let ownAppForeground = foreground ?? false
        #endif
        var t = FetchDescriptor<Target>(predicate: #Predicate { $0.id == targetId })
        t.fetchLimit = 1
        let target = (try? ctx.fetch(t))?.first

        // The newest COUNTED reach for this target — `manual` journaling and
        // the DEBUG fixture surfaces are excluded exactly as the counting
        // boundary excludes them, or a mirror-toolbar journal entry written
        // hours after the session would anchor (and un-stale) a question
        // about a session that never happened. A prior closeIntent row is
        // somebody's words about an older session, never an anchor.
        let excluded = MirrorStats.uncounted
            .union([Surface.preview.rawValue, Surface.demoSeed.rawValue])
        var d = FetchDescriptor<Reach>(
            predicate: #Predicate { $0.target?.id == targetId && !excluded.contains($0.surface) },
            sortBy: [SortDescriptor(\.at, order: .reverse)])
        d.fetchLimit = 1
        d.propertiesToFetch = [\.at]
        let latest = (try? ctx.fetch(d))?.first?.at

        let verdict = CloseReflectGuard.decide(
            afterModeOn: ReflectionTiming.afterClosingEnabled,
            isTracked: target?.isTracked ?? false,
            ownAppForeground: ownAppForeground,
            latestCountedReachAt: latest,
            openSideStamp: RetriggerGuard.lastStamp(targetId),
            closeCooldownClear: CloseRetriggerGuard.shouldAsk(targetId, now: now),
            now: now)
        return (verdict, target?.displayName ?? "")
    }
}
#endif
