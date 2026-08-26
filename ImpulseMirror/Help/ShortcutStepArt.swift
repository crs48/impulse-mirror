import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The connect guide's step illustrations (0084): each accordion step shows a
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
    /// 1-based, matching the accordion rows.
    let step: Int
    let app: String

    var body: some View {
        Group {
            switch step {
            case 1: CreateAutomationArt()
            case 2: AppTriggerArt()
            case 3: ConfigureArt(app: app)
            case 4: CreateNewShortcutArt(app: app)
            case 5: FindActionArt(app: app)
            default: SetAppArt(app: app)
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

    var body: some View {
        Panel {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Text("When \u{201C}\(app)\u{201D} is opened")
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
