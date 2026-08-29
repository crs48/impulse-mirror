import Foundation

/// The essay card's line protocol (0048): "- " lines are bullets, anything
/// else is lede text. A caption with no bullet lines parses as a single
/// lede, which is exactly how pre-protocol (v8-era) prose captions and the
/// captions without bullet lines keep their old rendering. Pure, so the shape is
/// unit-testable without rendering a view.
enum EssayLines {
    enum Line: Equatable {
        case lede(String)
        case bullet(String)
    }

    static func parse(_ caption: String) -> [Line] {
        caption.split(separator: "\n").compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            return line.hasPrefix("- ")
                ? .bullet(String(line.dropFirst(2)))
                : .lede(line)
        }
    }
}
