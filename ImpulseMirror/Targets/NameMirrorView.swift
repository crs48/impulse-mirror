import SwiftUI
import SwiftData

/// Naming a mirror of your own (0094): the name, then the short page about using
/// it. Both are pushed onto the add screen, and that is not a matter of taste.
/// That screen is a sheet over the home, and the home draws itself again the
/// moment a mirror exists. A cover raised from inside the sheet was then built
/// afresh: the mirror was made, and the person was looking at an empty field.
///
/// Not every name ends here. One the catalog knows becomes that app's ordinary
/// add, and one belonging to a mirror that already has an automation goes to
/// that mirror's own sheet. The host opens those.
struct NameMirrorFlow: View {

    /// What the add screen pushes for a mirror of the person's own.
    enum Page: Hashable {
        /// Carries whatever they had typed in the search field, so it is not
        /// typed twice.
        case naming(prefill: String)
        /// One that is on the list already.
        case named(Target, showsUntrack: Bool)
    }

    /// Where a name leads when it is not a new mirror's.
    enum Elsewhere {
        case app(SchemeRegistry.Entry)
        case existing(Target, wasTracked: Bool)
    }

    let prefill: String
    var onElsewhere: (Elsewhere) -> Void
    var onConnect: (Target) -> Void
    var onDone: () -> Void

    @Environment(\.modelContext) private var ctx
    /// Fetched once, by hand: the add screen underneath is already watching
    /// these rows.
    @State private var rows: [Target] = []
    @State private var named: Target?

    var body: some View {
        MirrorNameForm(title: CustomMirrorCopy.namingTitle,
                       note: CustomMirrorCopy.namingNote,
                       initial: prefill,
                       reading: read,
                       onCommit: commit)
            .onAppear { rows = TargetStore.shared.all() }
            // No way back to the field: the mirror exists now, and its page is
            // where a name gets changed.
            .navigationDestination(item: $named) { target in
                NamedMirrorView(target: target,
                                onConnect: { onConnect(target) },
                                onDone: onDone)
                    .navigationBarBackButtonHidden()
            }
    }

    private func read(_ typed: String) -> MirrorNameForm.Reading {
        let meaning = MirrorName.meaning(of: typed, among: rows)
        let hint = CustomMirrorCopy.hint(for: meaning, among: rows)
        switch meaning {
        case .unusable:
            return .init(action: CustomMirrorCopy.namingAction, hint: hint, isUsable: false)
        case .tracked:
            return .init(action: CustomMirrorCopy.alreadyThere, hint: hint, isUsable: true)
        case .app(let entry):
            let isThere = rows.contains { $0.isTracked && $0.catalogKey == entry.key }
            return .init(action: isThere ? CustomMirrorCopy.alreadyThere
                                         : CustomMirrorCopy.namingAction,
                         hint: hint, isUsable: true)
        case .removed, .new:
            return .init(action: CustomMirrorCopy.namingAction, hint: hint, isUsable: true)
        }
    }

    private func commit(_ typed: String) {
        switch MirrorCreation.track(named: typed, in: ctx) {
        case .unusable:
            return
        case .app(let entry):
            onElsewhere(.app(entry))
        case .mirror(let target, let wasTracked):
            if AutomationVerification.isByHandOnly(target) {
                named = target
            } else {
                onElsewhere(.existing(target, wasTracked: wasTracked))
            }
        }
    }
}

/// Giving a mirror of your own another name, pushed from its page.
struct RenameMirrorView: View {
    let target: Target

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [Target] = []

    var body: some View {
        MirrorNameForm(title: CustomMirrorCopy.renamingTitle,
                       initial: target.displayName,
                       reading: read) { typed in
            if MirrorCreation.rename(target, to: typed, in: ctx) { dismiss() }
        }
        .onAppear { rows = TargetStore.shared.all() }
    }

    private func read(_ typed: String) -> MirrorNameForm.Reading {
        let clash = MirrorName.clash(renaming: target, to: typed, among: rows)
        return .init(action: CustomMirrorCopy.renamingAction,
                     hint: clash.map(CustomMirrorCopy.hint(for:)),
                     isUsable: clash == nil && MirrorName.clean(typed) != nil)
    }
}

/// The one field a mirror's name is typed into, for a new mirror and for an old
/// one. What a name will lead to is said underneath while it is being typed, so
/// nobody finds out by pressing the button.
struct MirrorNameForm: View {

    struct Reading: Equatable {
        /// What the button says about this name.
        var action: String
        var hint: String?
        var isUsable: Bool
    }

    let title: String
    var note: String?
    let reading: (String) -> Reading
    let onCommit: (String) -> Void

    @State private var text: String
    @FocusState private var focused: Bool

    init(title: String, note: String? = nil, initial: String,
         reading: @escaping (String) -> Reading,
         onCommit: @escaping (String) -> Void) {
        self.title = title
        self.note = note
        self.reading = reading
        self.onCommit = onCommit
        _text = State(initialValue: String(initial.prefix(MirrorName.maxLength)))
    }

    var body: some View {
        let reading = reading(text)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let note {
                    Text(note)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, Tokens.Space.l)
                }
                Card {
                    TextField(CustomMirrorCopy.nameRow, text: $text)
                        .font(.amBody)
                        .foregroundStyle(Tokens.textPrimary)
                        .tint(Tokens.cursor)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($focused)
                        .onSubmit { commit(reading) }
                        .padding(.horizontal, Tokens.Space.m)
                        .frame(minHeight: Tokens.rowHeight)
                }
                if let hint = reading.hint {
                    Text(hint)
                        .font(.amCaption)
                        .foregroundStyle(Tokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Tokens.Space.xs)
                        .padding(.top, Tokens.Space.s)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, Tokens.Space.m)
            .padding(.bottom, Tokens.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                PrimaryAction(reading.action) { commit(reading) }
                    .disabled(!reading.isUsable)
                    .opacity(reading.isUsable ? 1 : 0.4)
            }
            .actionGround()
        }
        .navigationTitle(title)
        .inlineNavigationTitle()
        .onChange(of: text) { _, typed in
            // The field stops where the stored name would be cut, so what they
            // see is what they get.
            if typed.count > MirrorName.maxLength {
                text = String(typed.prefix(MirrorName.maxLength))
            }
        }
        .onAppear { focused = true }
    }

    private func commit(_ reading: Reading) {
        guard reading.isUsable else { return }
        focused = false
        onCommit(text)
    }
}
