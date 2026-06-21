import SwiftUI

/// Tap-based check-in (0004): ≤3 taps, no keyboard, an always-present skip. Skip
/// is logged as first-class data, never framed as failure.
struct CheckInView: View {
    let item: CheckInItem
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                // Skip is frictionless by default; the opt-in "require answer" mode hides it.
                if !CheckInSettings.shared.requireAnswer {
                    Button { log(value: nil, status: "skipped"); onFinish() } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Skip — no judgment")
                }
            }

            Spacer()
            Text(item.prompt)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .multilineTextAlignment(.center)

            responses

            Text("Whatever you answer — or skip — is just information.")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .padding()
    }

    @ViewBuilder
    private var responses: some View {
        switch item.kind {
        case .emoji:
            HStack(spacing: 14) {
                ForEach(["😣", "😐", "🙂", "😀", "🤩"], id: \.self) { e in
                    Button(e) { answer(e) }.font(.system(size: 38))
                }
            }
        case .yesno:
            HStack(spacing: 16) {
                Button("No") { answer("no") }.buttonStyle(.bordered)
                Button("Yes") { answer("yes") }.buttonStyle(.borderedProminent)
            }
        case .scale:
            HStack(spacing: 10) {
                ForEach(1...5, id: \.self) { n in
                    Button("\(n)") { answer("\(n)") }.buttonStyle(.bordered)
                }
            }
        }
    }

    private func answer(_ value: String) {
        log(value: value, status: "answered")
        onFinish()
    }

    private func log(value: String?, status: String) {
        ctx.insert(CheckInResponse(itemId: item.id, packId: item.packId, value: value, status: status))
        try? ctx.save()
    }
}
