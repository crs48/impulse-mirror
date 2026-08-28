#if DEBUG && os(iOS)
import Foundation
import SwiftData
import UIKit
import UserNotifications

/// The close question's one-tap answers (0078). Three, because a notification
/// action row realistically fits three, and each must be a COMPLETE
/// micro-reflection — there is no second question coming. `GuidedOption`'s
/// label/clause split, reapplied for `GuidedOption`'s reason: a button title
/// is not a sentence.
///
/// Same copy rules as the guided scripts, and `CloseReflectTests` runs the
/// same lints over these: no em dashes, nothing banned or shaming, no `" | "`
/// or newlines (a saved clause lands in `Reach.reflection` like any other).
enum CloseQuickAnswers {
    static let all: [GuidedOption] = [
        GuidedOption(label: "Time well spent",
                     clause: "That time on \(GuidedScript.appToken) was time well spent."),
        GuidedOption(label: "Not great",
                     clause: "I don't feel good about that time on \(GuidedScript.appToken)."),
        // The same thought as the guided script's "No" answer, so it IS that
        // clause: one string, one journal sentence, no drift between the
        // button and the chip.
        GuidedOption(label: "Stayed too long",
                     clause: GuidedScript.afterClosing[0].options[1].clause),
    ]
}

/// The quiet session question (0078): posting, hygiene, and what to do with a
/// response. The whole reflection can happen here — an inline reply or a
/// one-tap answer is written straight to the store in the background, and
/// only a tap on the body opens the app.
///
/// Rides `ReviewAnnounce`'s designed permission story: `.provisional`, no
/// prompt, quiet delivery. DEBUG-only with the rest of the close side.
enum CloseReflectNotice {
    static let categoryId = "CLOSE_REFLECT"
    static let replyActionId = "closeReflect.reply"
    /// `closeReflect.answer.<index>` into `CloseQuickAnswers.all`.
    static let answerActionPrefix = "closeReflect.answer."

    /// `userInfo` keys. Values are strings (the `NotificationScheduling`
    /// contract), so the date crosses as a unix-seconds string.
    static let targetKey = "closeReflect.target"
    static let closedAtKey = "closeReflect.closedAt"

    /// One identifier per target: a repost REPLACES the delivered question,
    /// so a mirror can never owe more than one, and the worst case across the
    /// device is one card per tracked mirror.
    static func identifier(for targetId: UUID) -> String {
        "closeReflect.\(targetId.uuidString)"
    }

    /// The category, registered at delegate install (before launch finishes,
    /// same constraint as the delegate itself: a response that cold-starts
    /// the app resolves its category from what is already registered).
    static func registerCategory() {
        let reply = UNTextInputNotificationAction(
            identifier: replyActionId,
            title: "Reflect",
            options: [],                       // background — never foregrounds
            textInputButtonTitle: "Save",
            textInputPlaceholder: "say it however it comes out")
        let answers = CloseQuickAnswers.all.enumerated().map { index, option in
            UNNotificationAction(identifier: "\(answerActionPrefix)\(index)",
                                 title: option.label,
                                 options: [])  // background
        }
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: categoryId,
                                   actions: [reply] + answers,
                                   intentIdentifiers: []),
        ])
    }

    /// A cheap "a question may be outstanding for this target" latch, so the
    /// intercept hot path (`InterceptionGate.decide`) can skip the
    /// notification-center XPC calls in the common case where nothing was
    /// ever posted. UserDefaults rather than process state because the close
    /// intent and the app can run as different processes.
    private static func pendingKey(for targetId: UUID) -> String {
        "closeReflect.pending.\(targetId.uuidString)"
    }

    /// The full-delivery ask (0078, device test): provisional's quiet
    /// delivery lands in Notification Center only — no banner, no lock
    /// screen — which for a "how was your time" question is close to
    /// invisible. The mode toggle turning ON is the one moment the user has
    /// just opted into a notification-based feature, so that is when this
    /// asks for real alert delivery (alert only: the content sets no sound,
    /// so the question arrives as a banner, never a noise). 0054's condition
    /// — notifications return deliberately, with the ask designed in — is
    /// met by the ask having exactly this trigger. A decline degrades to the
    /// provisional floor `post` already handles.
    static func requestAlertDelivery() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert])
    }

    /// Post the question, via `ensureQuietAuthorization` — the one designed
    /// permission story (`NotificationScheduling`), shared with
    /// `ReviewAnnounce.announce`. Returns whether anything was actually
    /// posted, so the caller stamps its debounce only for a delivered
    /// question.
    @discardableResult
    static func post(targetId: UUID, targetName: String, closedAt: Date = Date(),
                     center: NotificationScheduling = SystemNotificationCenter()) async -> Bool {
        guard await center.ensureQuietAuthorization() else { return false }
        await center.post(
            identifier: identifier(for: targetId),
            title: "How do you feel about your time on \(targetName)?",
            body: "Reply here, or tap to open your mirror.",
            category: categoryId,
            userInfo: [
                targetKey: targetId.uuidString,
                closedAtKey: String(closedAt.timeIntervalSince1970),
            ])
        UserDefaults.standard.set(true, forKey: pendingKey(for: targetId))
        Log.interception.notice("close question posted")
        return true
    }

    /// Stale-question hygiene (0078): a new session supersedes the pending
    /// question about the last one. The latch-guarded form for the intercept
    /// hot path — when nothing was ever posted for this target, it costs one
    /// cached UserDefaults read and no XPC.
    static func clearPendingIfAny(targetId: UUID) {
        guard UserDefaults.standard.bool(forKey: pendingKey(for: targetId)) else { return }
        clearPending(targetId: targetId)
    }

    /// A body tap waiting for the scene to become active (see the default
    /// branch in `handle`). Flushed by `ImpulseMirrorApp`'s scene-phase
    /// observer; process-local on purpose — an unflushed tap dies with the
    /// process, which is correct (the question was already consumed).
    @MainActor static var pendingTap: (targetId: UUID, closedAt: Date)?

    @MainActor
    static func flushPendingTap() {
        guard let tap = pendingTap else { return }
        pendingTap = nil
        ReflectionRouter.shared.begin(targetId: tap.targetId, startedAt: tap.closedAt,
                                      surface: Surface.closeIntent.rawValue)
    }

    /// The unconditional clear, for `Target.pruneResidue` on untrack — and
    /// the single home of the delivered+pending sweep (a repost racing a
    /// removal could leave one pending, so both are swept).
    static func clearPending(targetId: UUID) {
        let id = identifier(for: targetId)
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [id])
        center.removePendingNotificationRequests(withIdentifiers: [id])
        UserDefaults.standard.removeObject(forKey: pendingKey(for: targetId))
    }

    /// Act on a response to the question. Factored off the delegate plumbing
    /// (the `ReviewNotificationDelegate.route` precedent) so the rules are
    /// testable without a `UNNotificationResponse`, which cannot be
    /// constructed. Returns whether the response was ours and handled.
    ///
    /// The row's `at` is the CLOSE time from `userInfo`, not now: a reply an
    /// hour later still journals against the session it describes.
    /// `ctx` is injectable so `CloseReflectTests` can drive the whole thing
    /// against an in-memory store; the delegate passes nothing and gets the
    /// live one. Nil-defaulted rather than `= AppDatabase.shared.context`
    /// because default arguments evaluate outside the actor (the same note as
    /// `ProBeta.shippedHash`).
    @MainActor
    @discardableResult
    static func handle(actionIdentifier: String, userText: String?,
                       userInfo: [AnyHashable: Any],
                       ctx: ModelContext? = nil) -> Bool {
        let ctx = ctx ?? AppDatabase.shared.context
        guard let raw = userInfo[targetKey] as? String,
              let targetId = UUID(uuidString: raw) else { return false }
        let closedAt = (userInfo[closedAtKey] as? String)
            .flatMap(TimeInterval.init)
            .map(Date.init(timeIntervalSince1970:)) ?? Date()

        switch actionIdentifier {
        case replyActionId:
            let words = (userText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { return true }   // an empty reply saves nothing
            save(words, method: .typed, targetId: targetId, at: closedAt, ctx: ctx)
            return true
        case let id where id.hasPrefix(answerActionPrefix):
            guard let index = Int(id.dropFirst(answerActionPrefix.count)),
                  CloseQuickAnswers.all.indices.contains(index),
                  let clause = CloseQuickAnswers.all[index].clause else { return true }
            // The clause still carries the app token; `save` substitutes once
            // it has resolved the target's name.
            save(clause, method: .buttons, targetId: targetId, at: closedAt, ctx: ctx)
            return true
        case UNNotificationDefaultActionIdentifier:
            // The body tap: the app is foregrounding because the user chose
            // it, so nobody needs delivering anywhere afterward. `closedAt`
            // as `startedAt` keeps the tapped-through row timestamped to the
            // session end, exactly like an inline reply.
            //
            // NOT presented from here (device find, 2026-08-28): this
            // delegate runs while the app is still activating from the tap,
            // and a `fullScreenCover` presented before the scene is active
            // wedges — the dimming layer lands, the content never mounts,
            // and the whole screen freezes under it. A fixed delay raced the
            // same window. So the tap is parked, and the scene-phase
            // observer in `ImpulseMirrorApp` flushes it the moment the scene
            // is genuinely `.active` (immediately, when it already is).
            pendingTap = (targetId, closedAt)
            if UIApplication.shared.applicationState == .active {
                DispatchQueue.main.async { flushPendingTap() }
            }
            return true
        default:
            return true                                 // dismissed; nothing to do
        }
    }

    /// The background write — a sibling of `QuickReflectionView`'s
    /// `logInterception` + `saveContent`, for the two paths that never stand
    /// the view up. One row, words included, `intercepted: true` (the
    /// notification WAS the reflection surface). A removed target drops the
    /// write silently — the response was still "ours", which is `handle`'s
    /// only contract.
    @MainActor
    private static func save(_ words: String, method: InputMethod,
                             targetId: UUID, at: Date, ctx: ModelContext) {
        var d = FetchDescriptor<Target>(predicate: #Predicate { $0.id == targetId })
        d.fetchLimit = 1
        guard let target = (try? ctx.fetch(d))?.first,
              target.isTracked else { return }          // removed since the post: drop it
        let reach = Reach(target: target, at: at,
                          surface: Surface.closeIntent.rawValue,
                          intercepted: true,
                          reflection: words.replacingOccurrences(
                              of: GuidedScript.appToken, with: target.displayName),
                          inputMethod: method.rawValue)
        ctx.insert(reach)
        try? ctx.save()
        Log.interception.notice("close reflection saved, \(method.rawValue, privacy: .public)")
    }
}
#endif
