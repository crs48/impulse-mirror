#if DEBUG
import AppIntents
import Foundation
import SwiftData

/// The close-side entry point (0078). A user wires this action into a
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
        // No app configured → nothing to ask about. Unlike the open intent
        // there is no incomplete-setup screen here: this action never
        // foregrounds, and a misconfigured close automation failing silently
        // costs a question, not an interception.
        guard let target else { return .result() }
        let targetId = target.id

        let verdict = await MainActor.run { Self.gather(targetId: targetId) }
        guard case .post = verdict else { return .result() }

        CloseRetriggerGuard.stamp(targetId)
        let name = await MainActor.run {
            TargetStore.shared.target(id: targetId)?.displayName ?? ""
        }
        #if os(iOS)
        await CloseReflectNotice.post(targetId: targetId, targetName: name)
        #endif
        return .result()
    }

    /// Everything `CloseReflectGuard.decide` needs, read in one hop on the
    /// main actor (the store, the pauses, and the stamps all live there or
    /// in UserDefaults).
    @MainActor
    private static func gather(targetId: UUID, now: Date = Date()) -> CloseReflectGuard.Verdict {
        let isTracked = TargetStore.shared.target(id: targetId)?.isTracked ?? false
        let paused = InterceptionPause.isPaused(now: now)
            || TargetPause.isPaused(targetId, now: now)

        // The newest COUNTED reach for this target — a prior closeIntent row
        // is somebody's words about an older session, never an anchor.
        let close = Surface.closeIntent.rawValue
        var d = FetchDescriptor<Reach>(
            predicate: #Predicate { $0.target?.id == targetId && $0.surface != close },
            sortBy: [SortDescriptor(\.at, order: .reverse)])
        d.fetchLimit = 1
        let latest = (try? AppDatabase.shared.context.fetch(d))?.first?.at

        return CloseReflectGuard.decide(
            afterModeOn: ReflectionTiming.afterClosingEnabled,
            isTracked: isTracked,
            isPaused: paused,
            latestCountedReachAt: latest,
            openSideStamp: RetriggerGuard.lastStamp(targetId),
            closeCooldownClear: CloseRetriggerGuard.shouldAsk(targetId, now: now),
            now: now)
    }
}
#endif
