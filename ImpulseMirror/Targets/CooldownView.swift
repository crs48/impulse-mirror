import SwiftUI

/// Settings → Mirrors → **Cooldown** (0094): how long the reflection screen
/// stays away once it has opened, for every mirror or for one.
///
/// One view with a scope, like `PauseOptionsSheet`: a mirror's own page is the
/// same sentence and the same lengths, with one more choice that hands it back
/// to the length the others share. Choosing commits at once, unlike a style:
/// nothing here costs a system prompt.
struct CooldownView: View {
    /// The mirror whose own length this sets, or nil for the shared one.
    var target: Target?

    @State private var cooldown = ScreenCooldownState.shared
    @State private var access = NotificationState.shared
    /// Fetched by hand, NOT `@Query`: this is pushed under the home, which has
    /// one on the same model, and that hangs (see `MirrorStylesView`).
    @State private var mirrors: [Target] = []
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(CooldownPhrase.about(app: target?.displayName, notifies: cooldown.notifies))
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Tokens.Space.xs)
                    .padding(.top, Tokens.Space.m)

                Card { lengths }
                    .padding(.top, Tokens.Space.m)

                #if os(iOS)
                if !cooldown.notifies, somethingIsHeldBack {
                    SandNote(text: CooldownPhrase.offer(asked: access.asked),
                             action: CooldownPhrase.offerAction(asked: access.asked)) {
                        access.turnOn()
                    }
                    .padding(.top, Tokens.Space.m)
                }
                #endif

                if target == nil { list }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .navigationTitle(target.map { "\($0.displayName) \(CooldownPhrase.title)" }
                         ?? CooldownPhrase.title)
        .inlineNavigationTitle()
        // Covers every return from a mirror's own page as well.
        .onAppear {
            mirrors = target.map { [$0] } ?? Self.withACooldown(TargetStore.shared.tracked())
            cooldown.refresh(appIds: mirrors.map(\.id))
        }
        #if os(iOS)
        .task { await access.refresh() }
        #endif
    }

    // MARK: The lengths

    /// Nil is "same as other mirrors", which only one mirror can be.
    private var choices: [ScreenCooldown.Length?] {
        (target == nil ? [] : [nil]) + ScreenCooldown.Length.allCases
    }

    private var chosen: ScreenCooldown.Length? {
        guard let target else { return cooldown.general }
        return cooldown.own[target.id]
    }

    private var lengths: some View {
        ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
            Button { choose(choice) } label: {
                SettingRow(title: choice.map(CooldownPhrase.label) ?? CooldownPhrase.sameAsOthers,
                           value: choice == nil ? CooldownPhrase.label(cooldown.general) : nil,
                           accessory: choice == chosen ? .checkmark : .none)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(choice == chosen ? .isSelected : [])
            if index < choices.count - 1 { CardDivider(inset: Tokens.Space.m) }
        }
    }

    private func choose(_ length: ScreenCooldown.Length?) {
        if let target {
            cooldown.setOwn(length, for: target.id)
        } else if let length {
            cooldown.setGeneral(length)
        }
    }

    /// The mirrors a length means anything for. Not one that only counts a tap,
    /// whatever its style: no screen opens for it by itself.
    static func withACooldown(_ mirrors: [Target]) -> [Target] {
        mirrors.filter {
            ScreenCooldown.applies(to: $0.mirrorStyle) && !AutomationVerification.isByHandOnly($0)
        }
    }

    /// Whether there is any quiet spell here to offer a notification for.
    private var somethingIsHeldBack: Bool {
        (target == nil && cooldown.general != .everyTime)
            || mirrors.contains { cooldown.length(for: $0.id) != .everyTime }
    }

    // MARK: The mirrors

    @ViewBuilder private var list: some View {
        SectionLabel(CooldownPhrase.listTitle, tone: .strong)
            .padding(.top, Tokens.Space.xl)
        if mirrors.isEmpty {
            Text(CooldownPhrase.listEmpty)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.s)
        } else {
            Card {
                ForEach(Array(mirrors.enumerated()), id: \.element.id) { index, mirror in
                    NavigationLink {
                        CooldownView(target: mirror)
                    } label: { row(mirror) }
                    .buttonStyle(.plain)
                    if index < mirrors.count - 1 {
                        CardDivider(inset: bigText ? Tokens.Space.m : Tokens.rowDividerInset)
                    }
                }
            }
            .padding(.top, 12)
            Text(CooldownPhrase.listNote)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Tokens.Space.xs)
                .padding(.top, Tokens.Space.m)
        }
    }

    private var bigText: Bool { typeSize.isAccessibilitySize }

    /// Only a length of its own shows. A row with none follows the choice
    /// above, as the note says. At large text the letter chip gives up its
    /// room to the words.
    @ViewBuilder private func row(_ mirror: Target) -> some View {
        let own = cooldown.own[mirror.id].map(CooldownPhrase.label)
        if bigText {
            SettingRow(title: mirror.displayName, value: own)
        } else {
            AppRow(name: mirror.displayName, detail: own)
        }
    }
}

/// The home stack's way in, pushed by value because that stack is a path.
struct CooldownRoute: Hashable {}

/// The row on a mirror's own screen, under its style (`MirrorStyleRow`). It
/// reads the store for `CooldownNote` too: while that has nothing to say it is
/// an empty view, and an empty view never appears, so it cannot ask for itself.
struct CooldownRow: View {
    let target: Target
    @State private var cooldown = ScreenCooldownState.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationLink {
            CooldownView(target: target)
        } label: {
            SettingRow(title: CooldownPhrase.title,
                       value: CooldownPhrase.label(cooldown.length(for: target.id)))
        }
        .buttonStyle(.plain)
        .task(id: scenePhase) {
            if scenePhase == .active { cooldown.refresh(appIds: [target.id]) }
        }
    }
}

/// The caption under that card while the screen is being held back. Never on
/// top of Minimal's "notifications are off" line, which stands in the same
/// place and on the Mac could be true at the same time.
struct CooldownNote: View {
    let target: Target
    @State private var cooldown = ScreenCooldownState.shared
    @State private var access = NotificationState.shared

    var body: some View {
        if !target.mirrorStyle.isMuted(notificationsAllowed: access.allowed),
           let note = cooldown.note(for: target) {
            Text(note)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Tokens.Space.xs)
                .padding(.top, Tokens.Space.s)
        }
    }
}

/// One quiet line on the confirmation that follows a save (0094): the next
/// opens of this app will look different, and this is the last screen anyone
/// sees before one. Nothing at all when they will not.
struct CooldownConfirmation: View {
    let target: Target
    let surface: String
    @State private var cooldown = ScreenCooldownState.shared

    /// Only an open does. Writing started in here, a reach tapped in here and a
    /// note after closing change nothing about the next one.
    static func follows(_ surface: String) -> Bool {
        guard let surface = Surface(rawValue: surface) else { return false }
        return !surface.startsInApp && surface != .closeIntent
    }

    var body: some View {
        if Self.follows(surface),
           let note = cooldown.note(for: target, screen: "this screen") {
            Text(note)
                .font(.amBody)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.m)
        }
    }
}
