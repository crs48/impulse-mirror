import Foundation

/// The system prompts, versioned in their filenames (0040):
/// `Prompts/review-prompt-vN.txt`. Every lab rating records the version it
/// ran against, so prompt regressions are attributable.
/// - v1: the neutral baseline.
/// - v2: v1, but `noticing` may close as a quiet question.
/// - v3: the playful one. Dry wit and editorializing about the situation
///   (apps, hours, arithmetic), never about the person; grounding rules
///   identical, "a joke is never worth a wrong number".
/// - v4: v3's voice + the two-truth-tier rule (0041): counts only from the
///   Numbers block; the reach log and reflections may yield qualitative
///   observations and short verbatim quotes, never statistics.
/// - v5: the freeform pivot. One question, spoken freeform answers, no
///   taxonomy: thematic aggregation is now the model's *job* (find the
///   threads, name them in their words), with rough quantifiers allowed
///   and exact numbers still Numbers-block-only.
/// - v6: the wrapped deck (0045). v5's voice + copy slots for the cards in
///   the document's Cards block (title + caption per card, essay 90-120
///   words) and one archetype from the closed list. Written for screenshots:
///   the numbers do the roasting, the copy stays deadpan.
/// - v7: v6 + the continuity rules (0042/0046): the History table and
///   trend notes are quotable data, past reviews are what has already
///   been said (narrate "still"/"again"/reversals, never rediscover, and
///   never treat them as a style guide).
/// - v8: the curator voice (0047). The roast and the irony license
///   retire; the writer states what happened, warmth beats wit, and the
///   user's own quoted words (two to four per review, the refrain as the
///   preferred noticing) are the only source of humor and color.
/// - v9: literal-first + the essay line protocol (0048). No metaphor,
///   no personification, no epigrams anywhere; the essay card becomes a
///   structured recap (a numbers lede + three to five "- " lines, each
///   fourteen words or fewer, at least one a verbatim quote).
/// - v10: the stranger test (0049). Every line must parse for someone
///   who sees only this card: things named by their nouns, no bare
///   "it", no timeline gestures, complete sentences in the lede, and
///   quoted fragments framed with what they refer to. The answer to
///   scattered input: their words can be fragments, the writer's cannot.
/// - v11: v10 verbatim under the app's real name (0074). The only diff is
///   the opening sentence, "Impulse Mirror" for "Attention Mirror"; the
///   version exists so v10's lab ratings keep describing v10's text.
///
/// **Only `current` ships.** A Release build bundles that one file and nothing
/// else (`EXCLUDED_SOURCE_FILE_NAMES` in project.yml); the older versions exist
/// for the lab, which is `#if DEBUG` anyway. So `versions` is DEBUG-only too:
/// in Release it would name nine files that are not there.
/// **Bumping `current` means editing project.yml's exclusion list in the same
/// commit** — `scripts/gen.sh` refuses to generate a project where the two
/// disagree, so this cannot be forgotten quietly.
enum ReviewPrompt {
    #if DEBUG
    static let versions = ["v1", "v2", "v3", "v4", "v5", "v6", "v7", "v8",
                           "v9", "v10", "v11"]
    #endif
    static let current = "v11"

    static func text(version: String) -> String {
        guard let url = DigestFixtures.bundle
                .url(forResource: "review-prompt-\(version)", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("missing review-prompt-\(version).txt")
            return ""
        }
        return text
    }
}
