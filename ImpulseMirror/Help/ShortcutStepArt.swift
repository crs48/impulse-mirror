import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The connect guide's step illustrations (0078): each accordion step shows a
/// simplified, dynamic picture of the Shortcuts screen the user is about to
/// see. Not screenshots — drawings *of* the Shortcuts UI with almost
/// everything omitted, so the one thing to tap is unmissable, and dynamic in
/// the one way a screenshot cannot be: the target's name is set into them
/// wherever Shortcuts would show it.
///
/// The gold ring is the illustrations' single verb: it marks what to tap (or
/// what to check), and nothing else. Every other element exists to make the
/// screen recognisable when the real one appears.
///
/// The fourth and last place in the app allowed to name a colour literal,
/// after `Tokens`, `WrappedPalette`, and `OnboardingArt` — and like those two
/// it lives beside its feature, because these are illustration colours: they
/// mean "the Shortcuts app's blue", not anything a real screen may reach for.
/// Every value is pinned across appearances: the drawing depicts Shortcuts in
/// light mode the way a screenshot would, and a framed light picture on the
/// night ground reads as a picture, not a leak.
struct ShortcutStepArt: View {
    /// Which screen to draw (0094). Named, not numbered: `ShortcutWalk` has a
    /// list of steps for each version of Shortcuts, and both draw from here.
    enum Drawing: CaseIterable {
        // iOS 26 and earlier.
        case createAutomation, appTrigger, configure, createNewShortcut, findAction, setApp
        // iOS 27 and later.
        case newShortcut, triggerList, triggerApp, searchAction, actionApp
    }

    let drawing: Drawing
    let app: String
    /// See `ShortcutWalk`. Only the last drawing for iOS 26 has both names on it.
    let appInTrigger: String

    var body: some View {
        Group {
            switch drawing {
            case .createAutomation:  CreateAutomationArt()
            case .appTrigger:        AppTriggerArt()
            case .configure:         ConfigureArt(app: appInTrigger)
            case .createNewShortcut: CreateNewShortcutArt(app: appInTrigger)
            case .findAction:        FindActionArt(app: appInTrigger)
            case .setApp:            SetAppArt(app: app, appInTrigger: appInTrigger)
            case .newShortcut:       NewShortcutArt()
            case .triggerList:       TriggerListArt()
            case .triggerApp:        TriggerAppArt(app: appInTrigger)
            case .searchAction:      SearchActionArt(app: appInTrigger)
            case .actionApp:         ActionAppArt(app: appInTrigger)
            }
        }
        .frame(maxWidth: .infinity)
        // Decorative: the row's title and detail say what to do; VoiceOver
        // walking a pretend tab bar would be six stops saying nothing.
        .accessibilityHidden(true)
    }
}

// MARK: - Palette and shared parts

/// Sampled from the Shortcuts app (and the mocks drawn over it).
private enum Art {
    static let panel           = Color(light: 0xF0EFF5, dark: 0xF0EFF5)
    static let card            = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
    static let ink             = Color(light: 0x1D1D1F, dark: 0x1D1D1F)
    static let grey            = Color(light: 0x8E8E93, dark: 0x8E8E93)
    static let blue            = Color(light: 0x007AFF, dark: 0x007AFF)
    static let orange          = Color(light: 0xFF9500, dark: 0xFF9500)
    static let indigo          = Color(light: 0x5E5CE6, dark: 0x5E5CE6)
    static let iconGrey        = Color(light: 0x6D6D72, dark: 0x6D6D72)
    static let token           = Color(light: 0xE8F2FE, dark: 0xE8F2FE)
    static let highlightFill   = Color(light: 0xFAF3D7, dark: 0xFAF3D7)
    static let highlightStroke = Color(light: 0xD9A82A, dark: 0xD9A82A)

    // Fixed sizes, not Dynamic Type: this is a drawing, and its text is part
    // of the picture the way OnboardingArt's tiles are.
    static let title  = Font.system(size: 19, weight: .bold)
    static let row    = Font.system(size: 15)
    static let rowBold = Font.system(size: 15, weight: .semibold)
    static let caption = Font.system(size: 13)
}

/// The grey stage every drawing sits on.
private struct Panel<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Art.panel))
    }
}

private extension View {
    /// The tap-here marking: cream fill, gold ring. The one verb.
    func artHighlight(cornerRadius: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Art.highlightFill))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Art.highlightStroke, lineWidth: 2.5))
    }

    /// An ordinary, not-the-point row or card.
    func artCard(cornerRadius: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Art.card))
    }
}

/// The small dark icon tile Shortcuts puts before a trigger or action.
private struct IconTile: View {
    let symbol: String
    var side: CGFloat = 30

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.25, style: .continuous)
            .fill(Art.iconGrey)
            .frame(width: side, height: side)
            .overlay(Image(systemName: symbol)
                .font(.system(size: side * 0.45, weight: .semibold))
                .foregroundStyle(.white))
    }
}

/// The app's real icon, read from the bundle at runtime — so the drawing
/// shows whatever icon actually ships (0074's swaps happened twice in one
/// week) with no edit here. The lookup walks `CFBundleIcons` because the
/// compiled primary icon's asset name is build-generated, not "AppIcon".
/// Fallback — lookup failure, or the Mac target, which compiles this file
/// but never shows it: the grey tile and the mark, the pre-icon drawing.
private struct AppIconThumb: View {
    var side: CGFloat = 34

    var body: some View {
        Group {
            #if canImport(UIKit)
            if let icon = Self.bundledIcon {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFill()
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous))
    }

    private var fallback: some View {
        RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
            .fill(Art.iconGrey)
            .overlay(MirrorMark(height: side * 0.53).foregroundStyle(.white))
    }

    #if canImport(UIKit)
    private static let bundledIcon: UIImage? = {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String],
              let name = files.last else { return nil }
        return UIImage(named: name)
    }()
    #endif
}

/// Shortcuts' blue checked circle, and its unchecked twin.
private struct CheckCircle: View {
    var checked = true
    var side: CGFloat = 24

    var body: some View {
        if checked {
            Circle()
                .fill(Art.blue)
                .frame(width: side, height: side)
                .overlay(Image(systemName: "checkmark")
                    .font(.system(size: side * 0.5, weight: .bold))
                    .foregroundStyle(.white))
        } else {
            Circle()
                .strokeBorder(Art.grey.opacity(0.5), lineWidth: 1.5)
                .frame(width: side, height: side)
        }
    }
}

// MARK: - iOS 26 and earlier
// MARK: - Step 1: the Automation tab, and its +

private struct CreateAutomationArt: View {
    var body: some View {
        Panel {
            HStack {
                Spacer()
                Circle()
                    .fill(Art.highlightFill)
                    .frame(width: 48, height: 48)
                    .overlay(Circle().strokeBorder(Art.highlightStroke, lineWidth: 3))
                    .overlay(Image(systemName: "plus")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Art.ink))
            }
            Text("Automation")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Art.ink)
            HStack {
                Spacer()
                // Spacing sized for the narrowest phone: three labels at 13pt
                // plus the selected pill must fit a mini's panel, and 26pt
                // gaps wrapped "Automation" there.
                HStack(spacing: 18) {
                    tab("rectangle.stack.fill", "Library", selected: false)
                    tab(nil, "Automation", selected: true)
                    tab("square.grid.2x2.fill", "Gallery", selected: false)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(Art.card))
                Spacer()
            }
            .padding(.top, 10)
        }
    }

    private func tab(_ symbol: String?, _ label: String, selected: Bool) -> some View {
        VStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Art.ink)
                    .frame(height: 22)
            } else {
                // The real tab glyph, not the hand-built CheckCircle: the
                // symbol's check sits heavier in its circle than ours did.
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Art.blue)
                    .frame(height: 22)
            }
            Text(label)
                .font(Art.caption.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Art.blue : Art.ink)
                .fixedSize()
        }
        .padding(.horizontal, selected ? 10 : 0)
        .padding(.vertical, selected ? 5 : 0)
        // The frosted pill the real tab bar draws behind the selected item.
        .background(selected ? Capsule().fill(Art.panel) : nil)
    }
}

// MARK: - Step 2: the App trigger, below the fold

private struct AppTriggerArt: View {
    var body: some View {
        Panel {
            Text("Personal Automation")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Art.ink)
            VStack(spacing: 0) {
                triggerRow("clock.fill", tint: Art.orange, "Time of Day")
                divider
                triggerRow("alarm.fill", tint: Art.orange, "Alarm")
                divider
                triggerRow("bed.double.fill", tint: Art.indigo, "Sleep")
            }
            .artCard()
            Text("\u{22EF} further down \u{22EF}")
                .font(Art.caption)
                .foregroundStyle(Art.grey)
                .frame(maxWidth: .infinity)
            HStack(spacing: 12) {
                // Sized to sit level with the bare glyphs above, in the
                // shared 30pt icon column: a full-column tile next to 17pt
                // glyphs read as huge, which the real list's is not (Ananta,
                // 2026-08-24).
                IconTile(symbol: "arrow.up.right", side: 24)
                    .frame(width: 30)
                // Same size and weight as the rows above (Ananta,
                // 2026-08-24): the emphasis is the ring's job, and a bolder
                // row inside it was saying the same thing twice. The tile
                // icon IS faithful — the real App row has it while the
                // named triggers get bare glyphs.
                Text("App")
                    .font(Art.row)
                    .foregroundStyle(Art.ink)
                Spacer()
            }
            .padding(12)
            .artHighlight()
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(Art.row)
                    .foregroundStyle(Art.grey)
                Text("or search \u{201C}app\u{201D}")
                    .font(Art.row)
                    .foregroundStyle(Art.grey)
                Spacer()
                Image(systemName: "mic.fill")
                    .font(Art.row)
                    .foregroundStyle(Art.grey)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Capsule().fill(Art.card))
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Art.panel)
            .frame(height: 1.5)
            .padding(.leading, 54)
    }

    private func triggerRow(_ symbol: String, tint: Color, _ label: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(tint)
                .frame(width: 30)
            Text(label)
                .font(Art.row)
                .foregroundStyle(Art.ink)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Art.grey.opacity(0.6))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
    }
}

// MARK: - Step 3: app, Is Opened, Run Immediately

private struct ConfigureArt: View {
    let app: String

    var body: some View {
        Panel {
            HStack {
                Text("App")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Art.ink)
                Spacer()
                Text(app)
                    .font(.system(size: 17))
                    .foregroundStyle(Art.blue)
            }
            .padding(12)
            .artHighlight()
            HStack {
                option("arrow.up.right", "Is Opened", checked: true)
                option("xmark", "Is Closed", checked: false)
            }
            .padding(.vertical, 14)
            .artCard()
            // One connected card, as in the real UI — the ring around the
            // bottom row is the separation, so no hairline.
            VStack(spacing: 0) {
                HStack {
                    Text("Run After Confirmation")
                        .font(Art.row)
                        .foregroundStyle(Art.ink)
                    Spacer()
                }
                .padding(12)
                HStack {
                    Text("Run Immediately")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Art.ink)
                    Spacer()
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Art.blue)
                }
                .padding(12)
                .artHighlight()
            }
            .artCard()
        }
    }

    private func option(_ symbol: String, _ label: String, checked: Bool) -> some View {
        VStack(spacing: 8) {
            IconTile(symbol: symbol, side: 48)
            Text(label)
                .font(Art.rowBold)
                .foregroundStyle(Art.ink)
            CheckCircle(checked: checked, side: 22)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Step 4: Create New Shortcut

private struct CreateNewShortcutArt: View {
    let app: String

    var body: some View {
        Panel {
            Text("When \u{201C}\(app)\u{201D} is opened")
                .font(Art.title)
                .foregroundStyle(Art.ink)
            HStack(spacing: 6) {
                Image(systemName: "lightbulb")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Art.blue)
                Text("Get Started")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Art.ink)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Art.grey.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 10) {
                createGlyph
                Text("Create New\nShortcut")
                    .font(Art.rowBold)
                    .foregroundStyle(Art.iconGrey)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(width: 132, alignment: .leading)
            .artHighlight(cornerRadius: 14)
        }
    }

    /// The real tile's glyph is the Shortcuts logo: two rounded squares
    /// ROTATED 45° — diamonds — overlapping vertically into the S-link
    /// silhouette, with a plus badge at the top right. Axis-aligned squares
    /// (two attempts' worth) read as a copy/duplicate glyph, never as
    /// Shortcuts; the rotation is the identity. The front diamond carries the
    /// tile's cream as fill so it visibly passes over the back one, and the
    /// badge knocks out its own ring the same way.
    private var createGlyph: some View {
        // All three children share one centred ZStack with hand offsets:
        // `rotationEffect` never widens the layout frame, so aligning the
        // badge to the frame's corner floated it in space — on-device it
        // read as a stray superscript plus (Ananta, 2026-08-24). The upper
        // diamond is the filled, front one, as in the logo; the badge rides
        // its right shoulder with a drawn ring, since a cream circle on the
        // cream tile is no circle at all.
        ZStack {
            diamond(filled: false)
                .offset(y: 5)
            diamond(filled: true)
                .offset(y: -5)
            Circle()
                .fill(Art.highlightFill)
                .overlay(Circle().strokeBorder(Art.iconGrey, lineWidth: 1.5))
                .overlay(Image(systemName: "plus")
                    .font(.system(size: 6, weight: .heavy))
                    .foregroundStyle(Art.iconGrey))
                .frame(width: 11, height: 11)
                .offset(x: 8, y: -11)
        }
        .frame(width: 32, height: 34)
    }

    private func diamond(filled: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
            .fill(filled ? Art.highlightFill : .clear)
            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .strokeBorder(Art.iconGrey, lineWidth: 2))
            .frame(width: 15, height: 15)
            .rotationEffect(.degrees(45))
    }
}

// MARK: - Step 5: find the action

private struct FindActionArt: View {
    let app: String

    var body: some View {
        Panel {
            Text("When \u{201C}\(app)\u{201D} is opened")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Art.ink)
                .frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(Art.row)
                    .foregroundStyle(Art.grey)
                HStack(spacing: 1) {
                    Text("Reflec")
                        .font(Art.row)
                        .foregroundStyle(Art.ink)
                    Rectangle()
                        .fill(Art.blue)
                        .frame(width: 2, height: 18)
                }
                Spacer()
                Image(systemName: "xmark.circle.fill")
                    .font(Art.row)
                    .foregroundStyle(Art.grey)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Capsule().fill(Art.card))
            HStack(spacing: 8) {
                chip("Scripting")
                chip("Controls")
                chip("Device")
            }
            HStack(spacing: 12) {
                AppIconThumb(side: 26)
                (Text("Reflec")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Art.ink)
                 + Text("t Before Opening")
                    .font(Art.row)
                    .foregroundStyle(Art.grey))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(12)
            .artHighlight()
        }
    }

    // Text-only: the real chips carry category glyphs, but they are custom
    // Shortcuts artwork with no SF Symbol twins, and wrong guesses at this
    // scale read worse than none (Ananta, 2026-08-24). Dropping them also
    // keeps all three chips on one line.
    private func chip(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Art.blue)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(Capsule().fill(Art.card))
            .fixedSize()
    }
}

// MARK: - Step 6: the App field, and the save

private struct SetAppArt: View {
    let app: String
    let appInTrigger: String

    var body: some View {
        Panel {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Text("When \u{201C}\(appInTrigger)\u{201D} is opened")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Art.ink)
                Spacer(minLength: 0)
                Circle()
                    .fill(Art.blue)
                    .frame(width: 32, height: 32)
                    .overlay(Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white))
                    .overlay(Circle().strokeBorder(Art.highlightStroke, lineWidth: 3)
                        .padding(-4))
            }
            Text(summary)
                .font(Art.row)
                .foregroundStyle(Art.ink)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .artCard()
        }
    }

    /// The action's real `parameterSummary`, with the App field set — the
    /// exact sentence the user is looking at when they save. The name wears
    /// the highlight fill: an inline chip is beyond `AttributedString`, and
    /// the marked run reads as the token it depicts.
    private var summary: AttributedString {
        var head = AttributedString("Reflect in Impulse Mirror before opening ")
        var name = AttributedString("\u{00A0}\(app)\u{00A0}")
        name.font = .system(size: 15, weight: .bold)
        name.backgroundColor = Art.highlightFill
        let tail = AttributedString(". Select the same app as this automation\u{2019}s trigger.")
        head.append(name)
        head.append(tail)
        return head
    }
}

// MARK: - iOS 27 and later (0094)
//
// Drawn from published pictures of the English and Japanese screens: nobody
// here had an iOS 27 device.

/// A round button on iOS 27: the + under the shortcuts, the back arrow over
/// the editor.
private struct RoundButton: View {
    let symbol: String
    var side: CGFloat = 48
    var ringed = false

    var body: some View {
        Circle()
            .fill(ringed ? Art.highlightFill : Art.card)
            .frame(width: side, height: side)
            .overlay(Circle().strokeBorder(ringed ? Art.highlightStroke : Art.grey.opacity(0.3),
                                           lineWidth: ringed ? 3 : 1))
            .overlay(Image(systemName: symbol)
                .font(.system(size: side * 0.42, weight: .medium))
                .foregroundStyle(Art.ink))
    }
}

/// The search field at the bottom of the editor, empty or being typed in.
private struct EditorSearchField: View {
    var typed: String?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Art.grey)
            if let typed {
                HStack(spacing: 1) {
                    Text(typed)
                        .foregroundStyle(Art.ink)
                    Rectangle()
                        .fill(Art.blue)
                        .frame(width: 2, height: 18)
                }
            } else {
                Text("Search")
                    .foregroundStyle(Art.grey)
            }
            Spacer()
            Image(systemName: typed == nil ? "mic.fill" : "xmark.circle.fill")
                .foregroundStyle(Art.grey)
        }
        .font(Art.row)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Capsule().fill(Art.card))
    }
}

/// The parts of a sentence in a block. Every part is one height, so a line of
/// them sits level, and one word long, so the line can break wherever
/// Shortcuts would break it. A point smaller than the other rows: with most
/// names the trigger then stays on one line, as it does on a phone.
private enum Part {
    static let height: CGFloat = 26
    static let gap: CGFloat = 4
    static let font = Font.system(size: 14)

    static func word(_ text: String) -> some View {
        Text(text)
            .font(font)
            .foregroundStyle(Art.ink)
            .frame(height: height)
    }

    /// A blue value, as in "When [App] is [Opened]". The cap is for a very
    /// long app name, which would otherwise run out of the block.
    static func token(_ text: String, ringed: Bool = false) -> some View {
        Text(text)
            .font(font)
            .foregroundStyle(Art.blue)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(ringed ? Art.highlightFill : Art.token))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(ringed ? Art.highlightStroke : .clear, lineWidth: 2.5))
            .frame(maxWidth: 220)
    }
}

/// The trigger: "When [App] is [Opened]", then the arrow. Without an app the
/// empty value is what to tap.
private struct TriggerSentence: View {
    var app: String?

    var body: some View {
        ChipFlow(spacing: Part.gap) {
            IconTile(symbol: "arrow.up.right", side: 22)
                .frame(height: Part.height)
            Part.word("When")
            if let app {
                Part.token(app)
                Part.token("+")
            } else {
                Part.token("App", ringed: true)
            }
            Part.word("is")
            HStack(spacing: Part.gap) {
                Part.token("Opened")
                Image(systemName: "chevron.right.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(Art.blue)
            }
        }
    }
}

private extension View {
    /// A finished block in the editor.
    func artBlock() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .artCard(cornerRadius: 20)
    }

    /// One line, smaller only when it is too wide. Without the fixed height a
    /// row a fraction of a point short shrank the text as well.
    func shrinkToWidth() -> some View {
        lineLimit(1)
            .minimumScaleFactor(0.75)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Step 1: the +, and the question some iPhones ask

private struct NewShortcutArt: View {
    var body: some View {
        VStack(spacing: 0) {
            Panel {
                Text("All Shortcuts")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Art.ink)
                ZStack(alignment: .bottom) {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) { tile(Art.blue); tile(Art.orange) }
                        HStack(spacing: 10) { tile(Art.orange); tile(Art.indigo) }
                    }
                    RoundButton(symbol: "plus", ringed: true)
                }
            }
            // Outside the stages and in the app's own type, because it is ours:
            // it says who sees the next screen, which Shortcuts never does.
            Text("Only some iPhones show this")
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.m)
                .padding(.bottom, Tokens.Space.s)
            Panel {
                ZStack {
                    Text("New Shortcut")
                        .font(Art.rowBold)
                        .foregroundStyle(Art.ink)
                    HStack {
                        RoundButton(symbol: "chevron.left", side: 34)
                        Spacer()
                        Text("Edit")
                            .font(Art.rowBold)
                            .foregroundStyle(Art.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .artHighlight(cornerRadius: 17)
                    }
                }
                Text("What do you want your shortcut to do?")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Art.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                    .artCard(cornerRadius: 28)
            }
        }
    }

    /// One of the user's shortcuts. Paler than the real ones, which would
    /// compete with the ring.
    private func tile(_ tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(tint.opacity(0.3))
            .frame(height: 46)
    }
}

// MARK: - Step 2: the Automation chip, then App, below the fold

private struct TriggerListArt: View {
    var body: some View {
        Panel {
            EditorSearchField()
            ChipFlow(spacing: 8) {
                chip("Automation")
                    .artHighlight(cornerRadius: 16)
                chip("Scripting")
                    .artCard(cornerRadius: 16)
                chip("Controls")
                    .artCard(cornerRadius: 16)
            }
            Text("\u{22EF} further down \u{22EF}")
                .font(Art.caption)
                .foregroundStyle(Art.grey)
                .frame(maxWidth: .infinity)
            Text("Apps")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Art.ink)
            HStack(spacing: 12) {
                IconTile(symbol: "arrow.up.right", side: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("App")
                        .font(Art.rowBold)
                        .foregroundStyle(Art.ink)
                    Text("\u{201C}When Weather is opened or closed\u{201D}")
                        .font(.system(size: 12))
                        .foregroundStyle(Art.grey)
                        .shrinkToWidth()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .artHighlight()
        }
    }

    /// Without its glyph, for the reason `FindActionArt` gives, and a point
    /// smaller than there: "Automation" has to fit beside the other two on a
    /// 375-point phone.
    private func chip(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Art.blue)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .fixedSize()
    }
}

// MARK: - Step 3: the trigger's app

private struct TriggerAppArt: View {
    let app: String

    var body: some View {
        Panel {
            // Dashed until it has an app, which is how Shortcuts draws a
            // trigger that will not run yet.
            VStack(alignment: .leading, spacing: 10) {
                Text("Configure \u{201C}App\u{201D} to enable this automation.")
                    .font(.system(size: 12))
                    .foregroundStyle(Art.ink)
                    .shrinkToWidth()
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Capsule().fill(Art.grey.opacity(0.18)))
                TriggerSentence()
            }
            .padding(10)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Art.grey.opacity(0.5),
                              style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            // The sheet that opens, cut down to the one row that matters.
            VStack(spacing: 10) {
                ZStack {
                    Text("App")
                        .font(Art.rowBold)
                        .foregroundStyle(Art.ink)
                    HStack {
                        RoundButton(symbol: "xmark", side: 28)
                        Spacer()
                    }
                }
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Art.grey.opacity(0.35))
                        .frame(width: 26, height: 26)
                    Text(app)
                        .font(Art.row)
                        .foregroundStyle(Art.ink)
                        .lineLimit(1)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .artHighlight(cornerRadius: 14)
            }
            .padding(12)
            .artCard(cornerRadius: 20)
        }
    }
}

// MARK: - Step 4: find the action, under the trigger

private struct SearchActionArt: View {
    let app: String

    /// What has been typed when the action shows up, and the rest of its name.
    private static let typed = String(ShortcutWalk.actionName.prefix(6))
    private static let rest = String(ShortcutWalk.actionName.dropFirst(6))

    var body: some View {
        Panel {
            TriggerSentence(app: app)
                .artBlock()
            EditorSearchField(typed: Self.typed)
                .padding(.top, 14)
            HStack(spacing: 12) {
                AppIconThumb(side: 26)
                (Text(Self.typed)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Art.ink)
                 + Text(Self.rest)
                    .font(Art.row)
                    .foregroundStyle(Art.grey))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .artHighlight()
        }
    }
}

// MARK: - Step 5: the action's app, and the way out

private struct ActionAppArt: View {
    let app: String

    /// What the field says until it has an app, read from the action itself.
    private static let emptyField = String(localized: ReflectBeforeOpeningIntent().$target.title)

    var body: some View {
        Panel {
            RoundButton(symbol: "chevron.left", side: 40, ringed: true)
            TriggerSentence(app: app)
                .artBlock()
            // The start of the action's own `parameterSummary`, with its field
            // still empty: that is the block a person is looking at, and with
            // the app in it the drawing looked as if this step was done.
            ChipFlow(spacing: Part.gap) {
                AppIconThumb(side: 22)
                    .frame(height: Part.height)
                ForEach(["Reflect", "in", "Impulse", "Mirror", "before", "opening"],
                        id: \.self) { Part.word($0) }
                Part.token(Self.emptyField, ringed: true)
            }
            .artBlock()
        }
    }
}
