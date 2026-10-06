import SwiftUI

/// The export drawer (0093). It replaced a sheet whose entire content was a
/// `ShareLink` labelled with the filename — so the file's name was also the
/// button, and nothing said what was in it. Two taps where the second looked
/// like a label.
///
/// Sibling of `RemoveMirrorSheet` by the same deliberate choice that made that
/// one a drawer: this is several statements and one verb, and statements want a
/// surface. The statements are the point. This is the moment every reflection
/// the user has written leaves the device, so the drawer says how much is going
/// and over what span before the verb is available.
///
/// The file is already written by the time this appears — the counts are the
/// rows that actually went into it, not a second fetch — which is also why the
/// host cleans up on dismiss whether or not the share happened.
struct ExportDataSheet: View {
    let written: ReflectionsExport.Written

    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = 320

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    contentHeight = $0
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .drawerChrome()
        .compatDetents([.height(contentHeight)])
        .macSheetFrame()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            facts
            if written.rows > 0 { shareAction }
        }
    }

    private var header: some View {
        ZStack {
            Text("Export your data")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 48)
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Tokens.surfaceRaised))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
            }
        }
        .padding(.top, 22)
        .padding(.bottom, 2)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\u{2022}")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Tokens.textSecondary)
                    Text(line)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Tokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Tokens.surfaceRaised)
        )
    }

    /// The verb, in the presets' card treatment so it reads as the drawer's
    /// action. A `ShareLink` rather than a button that opens one: the system
    /// sheet is where "save to Files" lives, and on iOS that IS the download.
    private var shareAction: some View {
        ShareLink(item: written.url) {
            Label("Save or Share", systemImage: "square.and.arrow.up")
                .font(.system(.body, design: .rounded).weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Tokens.surfaceRaised)
        )
    }

    /// Facts about the file, in the order someone checks them: how many reaches,
    /// how many rows that are not reaches, how much of it is reflections, when
    /// it covers, how big. Stated flatly; the drawer is a manifest, not a pitch.
    private var lines: [String] {
        guard written.rows > 0 else {
            return ["There is nothing to export yet.",
                    "Once you reach for a tracked app, it will be in here."]
        }
        var out = [reachLine]
        // Only when there are any. A user who has never journaled should not be
        // told about a kind of row they do not have.
        if let notes = notesLine { out.append(notes) }
        out.append(wordsLine)
        if let span = spanLine { out.append(span) }
        out.append("\(size) of JSON, in one file.")
        return out
    }

    /// Reaches only, on the app's own counting boundary, so this number is the
    /// one the mirror shows rather than a row count that quietly exceeds it.
    private var reachLine: String {
        written.reaches == 1 ? "1 reach." : "\(written.reaches.formatted()) reaches."
    }

    /// The rows that are not reaches. Named for what they are to the user: a
    /// note written after closing, and a reflection started from the mirror.
    private var notesLine: String? {
        switch written.notes {
        case 0:  return nil
        case 1:  return "1 note or journal entry."
        default: return "\(written.notes.formatted()) notes and journal entries."
        }
    }

    /// Wordless rows are most of a real log, so the count that matters is how
    /// many have reflections rather than how many do not.
    private var wordsLine: String {
        switch written.withWords {
        case 0:  return "None have reflections yet."
        case 1:  return "1 has a reflection."
        default: return "\(written.withWords.formatted()) have reflections."
        }
    }

    private var spanLine: String? {
        Self.spanLine(earliest: written.earliest, latest: written.latest)
    }


    /// The span, in the reader's own date order: `Date.FormatStyle` places the
    /// day and month per locale, so this is "March 3" in the US and "3 March"
    /// where that is the convention. Static and injectable so the year rule
    /// below is pinned by tests rather than read off a screenshot.
    ///
    /// Nil when there is nothing to span. A single day says "on", not "from X
    /// to X", which reads like a bug.
    ///
    /// The year appears when it carries information: either the span crosses a
    /// year boundary, or it sits entirely in a year that is not this one. A log
    /// from 2025 read in 2026 as "March 3 to October 6" names the wrong spring.
    static func spanLine(earliest: Date?,
                         latest: Date?,
                         now: Date = Date(),
                         calendar: Calendar = .current,
                         locale: Locale = .autoupdatingCurrent,
                         timeZone: TimeZone = .autoupdatingCurrent) -> String? {
        guard let earliest, let latest else { return nil }
        // The zone is injectable and applied to BOTH halves (0093 review): the
        // year decision and the rendering have to agree about which day a
        // timestamp falls on, and a test that builds its dates in one zone
        // while the formatter reads another is a flake waiting for a traveller.
        var cal = calendar
        cal.timeZone = timeZone
        let year = { cal.component(.year, from: $0 as Date) }
        let needsYear = year(earliest) != year(latest) || year(latest) != year(now)
        var style = needsYear
            ? Date.FormatStyle.dateTime.day().month(.wide).year()
            : Date.FormatStyle.dateTime.day().month(.wide)
        style.locale = locale
        style.timeZone = timeZone
        let from = earliest.formatted(style)
        let to = latest.formatted(style)
        return from == to ? "All on \(from)." : "From \(from) to \(to)."
    }

    private var size: String {
        written.bytes.formatted(.byteCount(style: .file))
    }
}
