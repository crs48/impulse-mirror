import Foundation

/// A minimal, engine-independent safety net (0020). A reflective chat that asks
/// about feelings can surface real distress. Before *either* engine runs, the
/// user's free text is checked for crisis language; if matched, the chat steps out
/// of its reflective role and points to real help instead of trying to counsel.
/// Runs entirely on-device. This is a floor, not a clinical tool — it deliberately
/// errs toward surfacing resources.
enum SafetyNet {
    /// Lower-cased substrings that should trigger the hand-off. Kept broad; false
    /// positives just show a supportive message, which is an acceptable cost.
    private static let triggers: [String] = [
        "kill myself", "killing myself", "suicide", "suicidal", "end my life",
        "end it all", "want to die", "wanna die", "don't want to live",
        "dont want to live", "don't want to be here", "self harm", "self-harm",
        "hurt myself", "harm myself", "cutting myself", "no reason to live",
    ]

    static func isDistress(_ text: String) -> Bool {
        let lower = text.lowercased()
        return triggers.contains { lower.contains($0) }
    }

    /// What the assistant says instead of a reflective prompt. US-centric (988); the
    /// fallback phrasing covers other regions. (Localizing the line is a follow-up.)
    static let response = """
    I'm really glad you told me — and I want to be honest that I'm just a small \
    reflection tool, not the right support for this. You deserve real help. Please \
    reach out to someone you trust, or in the US call or text 988 (the Suicide & \
    Crisis Lifeline). If you might be in immediate danger, contact your local \
    emergency services. You're not alone in this.
    """
}
