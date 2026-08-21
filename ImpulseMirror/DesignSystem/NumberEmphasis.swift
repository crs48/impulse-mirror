import SwiftUI

/// Bolds numbers (and "9pm"-style times) inside a sentence, so the data a
/// review is grounded in pops out of the prose. Uses presentation intent, not
/// a font, so each line keeps its own text style. Lifted from the lab (0040)
/// for the wrapped cards (0045) — one implementation, every review surface.
func emphasizingNumbers(_ s: String) -> AttributedString {
    var out = AttributedString()
    var rest = s.startIndex
    for range in s.ranges(of: /\d+(?:am|pm)?/) {
        if rest < range.lowerBound {
            out += AttributedString(String(s[rest..<range.lowerBound]))
        }
        var number = AttributedString(String(s[range]))
        number.inlinePresentationIntent = .stronglyEmphasized
        out += number
        rest = range.upperBound
    }
    if rest < s.endIndex { out += AttributedString(String(s[rest...])) }
    return out
}
