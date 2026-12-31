import SwiftUI

/// The export drawer (0093). It replaced a sheet whose entire content was a
/// `ShareLink` labelled with the filename — so the file's name was also the
/// button, and nothing said what was in it. Two taps where the second looked
/// like a label.
///
/// Sibling of `RemoveMirrorSheet` by the same deliberate choice that made that
/// one a drawer: this is several statements and a verb, and statements want a
/// surface. The statements are the point. This is the moment the user's own words
/// leave the device, so the drawer says how much there is and over what span
/// before the verb is available.
///
/// Two ways out since 0094. Most people want to know what the log says, so the
/// first hands it to an AI assistant as a message that already asks (`AskText`).
/// The second is the file, for everything else.
///
/// The file is already written by the time this appears — the counts are the
/// rows that actually went into it, not a second fetch — which is also why the
/// host cleans up on dismiss whether or not the share happened.
struct ExportDataSheet: View {
    let written: ReflectionsExport.Written

    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = 480
    @State private var isCopied = false
    @State private var copiedReset: Task<Void, Never>?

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
            if !written.ask.text.isEmpty {
                askAction
            }
            if written.rows > 0 {
                fileAction
            }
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

    /// The log as a message (0094). It says who gets what before it offers to
    /// send anything: the reader is another company's assistant, and the words
    /// are the person's own. Nothing leaves until they pick an app or copy it.
    ///
    /// Copying is the way for an AI app that is not in the share sheet, and the
    /// only one on the Mac, where neither Claude nor ChatGPT is in it.
    private var askAction: some View {
        VStack(spacing: Tokens.Space.s) {
            note(Self.askNote(leavingOut: written.ask.leftOut))
            #if os(iOS)
            ShareLink(item: written.ask.text) {
                PrimaryActionLabel("Ask an AI About It", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.plain)
            .padding(.top, Tokens.Space.xs)
            SecondaryAction(isCopied ? "Copied on this iPhone for 10 minutes" : "Copy the text instead", action: copy)
            #else
            PrimaryAction(isCopied ? "Copied" : "Copy It for an AI", action: copy)
                .padding(.top, Tokens.Space.xs)
            #endif
        }
    }

    private func copy() {
        Clipboard.copy(written.ask.text, for: 600)
        isCopied = true
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            isCopied = false
        }
    }

    /// The file, in the presets' card treatment. A `ShareLink` rather than a
    /// button that opens one: the system sheet is where "save to Files" lives,
    /// and on iOS that IS the download.
    private var fileAction: some View {
        VStack(spacing: Tokens.Space.s) {
            ShareLink(item: written.url) {
                Label("Save or Share the File", systemImage: "doc")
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
            note(Self.fileNote(for: written))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(.footnote, design: .rounded))
            .foregroundStyle(Tokens.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Tokens.Space.s)
    }

    /// The dated list can be shorter than the log, while repeated answers
    /// still come from the whole history. Say so before sharing or copying.
    static func askNote(leavingOut count: Int) -> String {
        #if os(iOS)
        let who = "Choose Claude, ChatGPT or another AI app. It gets your log as text"
        #else
        let who = "Copy your log, then paste it into Claude, ChatGPT or another AI app. That app gets it as text"
        #endif
        let missing: String
        if count > 0 {
            let oldest = count == 1 ? "your oldest entry" : "your \(count.formatted()) oldest entries"
            missing = " The dated list leaves out \(oldest). The summary may still quote older answers you gave more than once."
        } else {
            missing = ""
        }
        return "\(who), your own words included, with a question to start from.\(missing) "
             + "From there, that app's privacy rules apply."
    }

    /// Whole, because the text above can leave out older sentences. That it needs
    /// no explaining is the one thing nobody can see from the outside.
    static func fileNote(for written: ReflectionsExport.Written) -> String {
        "Your whole log as one JSON file, \(size(written)). It explains itself to whoever reads it."
    }

    private var lines: [String] { Self.lines(for: written) }

    /// Facts about the log, in the order someone checks them: how many reaches,
    /// how many of those have words, what else is in it, when it covers. Stated
    /// flatly; the drawer is a manifest, not a pitch.
    ///
    /// Static and injectable for the same reason `spanLine` is: this is
    /// user-facing copy, and the house rule is that copy gets pinned and linted
    /// by a test rather than read off a screenshot.
    static func lines(for written: ReflectionsExport.Written,
                      now: Date = Date(),
                      calendar: Calendar = .current,
                      locale: Locale = .autoupdatingCurrent,
                      timeZone: TimeZone = .autoupdatingCurrent) -> [String] {
        guard written.rows > 0 else {
            return ["There is nothing to export yet.",
                    "Once you reach for a tracked app, it will be in here."]
        }
        var out = [reachLine(written)]
        if let words = wordsLine(written) { out.append(words) }
        if let notes = notesLine(written) { out.append(notes) }
        if let span = spanLine(earliest: written.earliest, latest: written.latest,
                               now: now, calendar: calendar,
                               locale: locale, timeZone: timeZone) {
            out.append(span)
        }
        return out
    }

    /// The length of `reaches`, which is the number the mirror shows.
    static func reachLine(_ written: ReflectionsExport.Written) -> String {
        switch written.reaches {
        case 0:  return "No reaches yet."
        case 1:  return "1 reach."
        default: return "\(written.reaches.formatted()) reaches."
        }
    }

    /// Stands right under the reaches, because it counts those alone, like
    /// `answered` in the file. Wordless rows are most of a real log, so it says
    /// how many have reflections rather than how many do not.
    static func wordsLine(_ written: ReflectionsExport.Written) -> String? {
        guard written.reaches > 0 else { return nil }
        switch written.withWords {
        case 0:  return "None have reflections yet."
        case 1:  return "1 has a reflection."
        default: return "\(written.withWords.formatted()) have reflections."
        }
    }

    /// `otherNotes`, named for what they are to the user: a note written after
    /// closing, and a reflection started from the mirror. Nil without any: nobody
    /// needs telling about a kind of entry they do not have.
    static func notesLine(_ written: ReflectionsExport.Written) -> String? {
        switch written.notes {
        case 0:  return nil
        case 1:  return "1 note or journal entry."
        default: return "\(written.notes.formatted()) notes and journal entries."
        }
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

    static func size(_ written: ReflectionsExport.Written) -> String {
        written.bytes.formatted(.byteCount(style: .file))
    }
}
