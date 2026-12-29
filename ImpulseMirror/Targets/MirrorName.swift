import Foundation

/// The names people type for mirrors of their own (0094): which are usable,
/// when two are the same name, and what a typed one means.
///
/// Pure, so the naming screen can say what a name will do while it is being
/// typed, and `MirrorCreation` acts on the same answer.
///
/// A typed name stays on the device. Shortcuts is shown it, because that is
/// where it gets picked, and the person's own export carries it. Nothing that
/// goes to a server may (`CustomMirrorPrivacyTests`).
enum MirrorName {

    /// Room for a long title ("The Legend of Zelda: Tears of the Kingdom" is
    /// 41), and still short enough for a row, a button and a notification.
    static let maxLength = 50

    /// The name as it is stored: one line, single spaces, `maxLength` at most.
    /// Nil when nothing a person could read is left.
    ///
    /// Control characters and direction marks go, because the name is printed
    /// in the middle of sentences and a stray mark would turn the rest of the
    /// sentence round.
    static func clean(_ typed: String) -> String? {
        let kept = typed.unicodeScalars.filter {
            let p = $0.properties
            return p.isWhitespace || (p.generalCategory != .control && !p.isBidiControl)
        }
        let line = String(String.UnicodeScalarView(kept))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let name = String(line.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
        let isReadable = name.unicodeScalars.contains {
            !$0.properties.isWhitespace && !$0.properties.isDefaultIgnorableCodePoint
        }
        return isReadable ? name : nil
    }

    /// What two spellings of one name have in common: case, accents, full-width
    /// letters and emoji styling are set aside. Letters that are different
    /// letters stay different, so ハート and ハード are two names.
    static func key(_ name: String) -> String {
        let plain = name.unicodeScalars.filter { !$0.properties.isVariationSelector }
        return String(String.UnicodeScalarView(plain))
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: nil)
    }

    /// Looser, and only ever for matching the catalog: an app's name is typed
    /// from memory, so "paramount plus" is Paramount+ and "character ai" is
    /// Character.AI. A person's own names keep their punctuation, or C and C++
    /// would be one mirror.
    static func looseKey(_ name: String) -> String {
        key(name)
            .replacingOccurrences(of: "+", with: "plus")
            .replacingOccurrences(of: "&", with: "and")
            .filter { $0.isLetter || $0.isNumber }
    }

    /// The name for a line that is about to be read as markdown, where an
    /// asterisk or a bracket somebody typed would otherwise vanish or turn the
    /// rest of the line into something else.
    static func inMarkdown(_ name: String) -> String {
        name.reduce(into: "") { line, character in
            // Markdown lets any ASCII punctuation be escaped, so none is spared.
            if character.isASCII, character.isPunctuation || character.isSymbol {
                line.append("\\")
            }
            line.append(character)
        }
    }

    /// The name where a sentence has already said "the" or "your": the mirror
    /// of The TV is "the TV mirror", not "the The TV mirror".
    static func afterArticle(_ name: String) -> String {
        name.lowercased().hasPrefix("the ") ? String(name.dropFirst(4)) : name
    }

    /// A full stop, unless the sentence ends in a name that brings its own ending:
    /// "Monsters, Inc.", "Yahoo!", "Where's Waldo?"
    static func withFullStop(_ sentence: String) -> String {
        sentence.last.map(".!?…。！？".contains) == true ? sentence : sentence + "."
    }

    // MARK: - What a name means

    enum Meaning {
        /// Nothing in it to read.
        case unusable
        /// A mirror already on the list.
        case tracked(Target)
        /// An app the catalog knows, so it can be opened again afterwards.
        case app(SchemeRegistry.Entry)
        /// A mirror that was on the list once. Its history is still here.
        case removed(Target)
        /// A new one, under this cleaned name.
        case new(String)
    }

    /// The order is the rule. A mirror already on the list comes first, so one
    /// name is never on it twice, even when the catalog has since learned the
    /// app. Then the catalog, because a mirror that can open its app beats one
    /// that cannot. A removed mirror last.
    ///
    /// Only rows without a catalog key are compared by name. The rest are the
    /// catalog's, and it finds them itself.
    static func meaning(of typed: String, among rows: [Target]) -> Meaning {
        guard let name = clean(typed) else { return .unusable }
        let wanted = key(name)
        let sameName = rows.filter { $0.catalogKey == nil && key($0.displayName) == wanted }
        if let target = sameName.first(where: \.isTracked) { return .tracked(target) }
        if let entry = SchemeRegistry.entry(named: name) { return .app(entry) }
        // Two removed ones can share a name. The last to go is the one they mean.
        let removed = sameName.max { $0.lastRemoved < $1.lastRemoved }
        return removed.map(Meaning.removed) ?? .new(name)
    }

    /// What a search could be the name of. Nothing, when that name is on the list
    /// already: the row above says so, and somebody who has just added it would be
    /// offered it a second time. Nothing either for an app the search has just
    /// found by this name. "paramount plus" it does not find, so that stays a name,
    /// and `meaning` leads from there to Paramount+.
    static func unclaimed(_ typed: String, among rows: [Target]) -> String? {
        guard let name = clean(typed) else { return nil }
        let wanted = key(name)
        if rows.contains(where: { $0.isTracked && key($0.displayName) == wanted }) { return nil }
        if let app = SchemeRegistry.entry(named: name),
           ([app.name] + app.aliases).contains(where: { key($0) == wanted }) { return nil }
        return name
    }

    /// Whose name it already is, when a mirror cannot be renamed to it.
    enum Clash: Equatable {
        case app(String)
        case mirror(String)
    }

    /// Renaming holds to what naming would have made: no second mirror with one
    /// name, and none that borrows the name of an app we can open. A new
    /// spelling of the mirror's own name is always fine. So is the name of a
    /// removed one: only typing that name brings it back, and from then on it
    /// means this mirror.
    static func clash(renaming target: Target, to typed: String, among rows: [Target]) -> Clash? {
        guard let name = clean(typed), key(name) != key(target.displayName) else { return nil }
        switch meaning(of: name, among: rows.filter { $0.id != target.id }) {
        case .tracked(let other):   return .mirror(other.displayName)
        case .app(let entry):       return .app(entry.name)
        // A removed app from before 0059 still has its row on the add screen,
        // which would put the name on the list a second time.
        case .removed(let other):   return other.isCustom ? nil : .app(other.displayName)
        case .unusable, .new:       return nil
        }
    }
}

private extension Target {
    /// When it last left the list. One with no record of leaving left first.
    var lastRemoved: Date { periods.compactMap(\.end).max() ?? .distantPast }
}
