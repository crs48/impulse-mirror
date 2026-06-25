import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

#if canImport(FoundationModels)

/// The Apple Intelligence rung (0020) — on-device, private, multi-turn. Uses the
/// Foundation Models framework's **guided generation** (`@Generable`) so output is a
/// typed struct, not free text we'd have to parse. Falls back to the scripted floor
/// on any unavailability / guardrail refusal / error, so the caller never sees a
/// failure. Nothing leaves the device.
@available(iOS 26.0, *)
struct FoundationModelEngine: ChatEngine {

    /// True only when the system model is ready on this device (hardware-eligible,
    /// Apple Intelligence enabled, model downloaded, supported region).
    static var isAvailable: Bool {
        switch SystemLanguageModel.default.availability {
        case .available: return true
        default:         return false
        }
    }

    /// The model is constrained to emit exactly this.
    @Generable
    struct AssistantTurn {
        @Guide(description: "One or two short, warm, non-judgmental sentences responding to the person. Never nag or try to keep them talking.")
        var message: String
        @Guide(description: "Two or three very short things the person might tap to reply.")
        var suggestedReplies: [String]
    }

    private static let instructions = """
    You are a calm, warm reflection companion inside an app that helps people pause \
    before opening a distracting app. Keep every reply to one or two short sentences. \
    Be non-judgmental and never shame. Follow the person's lead: if they're bored, \
    explore the boredom; if it's habit, explore the habit. Your goal is LESS mindless \
    screen time, NOT a long conversation — it is good to suggest opening the app on \
    purpose, taking a breather, or simply putting the phone down. Never try to keep \
    them engaged for its own sake. You are not a therapist; do not diagnose or give \
    clinical advice. If they mention self-harm or a crisis, gently encourage them to \
    reach out to someone they trust or local emergency/crisis services.
    """

    func turn(userText: String?, canonicalKey: String, step: Int,
              target: Target, history: [String]) async -> DirectorTurn? {
        do {
            let session = LanguageModelSession(instructions: Self.instructions)
            let prompt = Self.prompt(userText: userText, target: target, history: history)
            let response = try await session.respond(to: prompt, generating: AssistantTurn.self)
            let turn = response.content
            let replies = turn.suggestedReplies.filter { !$0.isEmpty }
            return DirectorTurn(message: turn.message, suggestedReplies: replies, canDeepen: true)
        } catch {
            // Guardrail refusal / context exceeded / model dropped out → scripted floor.
            return await ScriptedEngine().turn(userText: userText, canonicalKey: canonicalKey,
                                               step: step, target: target, history: history)
        }
    }

    private static func prompt(userText: String?, target: Target, history: [String]) -> String {
        var parts = ["The person is about to open \(target.displayName)."]
        if !history.isEmpty {
            parts.append("Conversation so far:\n" + history.suffix(8).joined(separator: "\n"))
        }
        if let userText, !userText.isEmpty {
            parts.append("They just said: \"\(userText)\". Respond briefly, then ask one gentle, specific follow-up that helps them notice why they're reaching for it.")
        } else {
            parts.append("They asked to go a little deeper without saying more. Offer one gentle, specific question to help them reflect further.")
        }
        return parts.joined(separator: "\n\n")
    }
}

#else

/// Foundation Models SDK isn't available at build time — the engine never activates;
/// `ChatDirector.engine` always falls through to `ScriptedEngine`.
struct FoundationModelEngine: ChatEngine {
    static var isAvailable: Bool { false }
    func turn(userText: String?, canonicalKey: String, step: Int,
              target: Target, history: [String]) async -> DirectorTurn? {
        await ScriptedEngine().turn(userText: userText, canonicalKey: canonicalKey,
                                    step: step, target: target, history: history)
    }
}

#endif
