import Foundation

/// Renders one generated review as a past-review note line (0046):
///
///   Jul 12: "The application went out Thursday." Noticed: once the deadline
///   passed, your answers stopped naming a reason. Changed: Reddit fell to
///   12 reaches, down from 19 last week.
///
/// Headline (the summary card), noticing (the theme), and up to two bullets —
/// so next week's model sees what was already said, not the full prose. The
/// lab's chained saga run and the production memory loop (0042, via
/// `StoredReview.noteLine` below) feed the same document layer through this
/// one function, so the two can never drift.
func pastReviewNote(from review: WeeklyReview, weekEnding: String) -> String {
    var parts = ["\(pastReviewDayLabel(weekEnding)): \"\(review.headline)\""]
    if !review.noticing.isEmpty { parts.append("Noticed: \(review.noticing)") }
    // Up to two bullets, changed first: reversals outrank continuities.
    let changed = review.changed.prefix(2)
    parts += changed.map { "Changed: \($0)" }
    parts += review.steady.prefix(2 - changed.count).map { "Steady: \($0)" }
    return parts.joined(separator: " ")
}

extension StoredReview {
    /// The 0042 "what your past reviews said" line for this stored week,
    /// rendered by the exact function the lab's chained saga run uses.
    var noteLine: String { pastReviewNote(from: review, weekEnding: weekEnding) }
}

/// "2026-07-12" → "Jul 12"; unparsable input falls back to itself, because a
/// slightly odd label beats a lost note.
private func pastReviewDayLabel(_ weekEnding: String) -> String {
    let parse = DateFormatter()
    parse.locale = Locale(identifier: "en_US_POSIX")
    parse.dateFormat = "yyyy-MM-dd"
    guard let date = parse.date(from: weekEnding) else { return weekEnding }
    let label = DateFormatter()
    label.locale = Locale(identifier: "en_US_POSIX")
    label.dateFormat = "MMM d"
    return label.string(from: date)
}
