import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// "Track in Attention Mirror" in the share sheet (0033) — the zero-friction
/// capture path: it works before (or without) the Safari extension ever being
/// enabled, needs no host permissions, and can't observe anything the user
/// didn't explicitly share.
///
/// Flow: pull the shared page URL off the `NSItemProvider`, offer the
/// whole-domain (default) vs just-this-page choice, append to the App Group
/// capture inbox, done. The app ingests the inbox into `WebTarget` rows on its
/// next foreground — this process never touches SwiftData.
final class ShareViewController: UIViewController {

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        loadSharedURL { [weak self] url in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let url, let host = url.host, host.contains(".") else {
                    self.finish()
                    return
                }
                self.presentChoice(host: host.lowercased(), path: url.path)
            }
        }
    }

    private func loadSharedURL(_ completion: @escaping (URL?) -> Void) {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem])?
            .flatMap { $0.attachments ?? [] } ?? []
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier)
        }) else { return completion(nil) }

        provider.loadItem(forTypeIdentifier: UTType.url.identifier) { item, _ in
            completion(item as? URL ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) })
        }
    }

    private func presentChoice(host: String, path: String) {
        let display = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let picker = ShareCaptureView(
            host: display,
            path: path,
            onPick: { [weak self] scope in
                WebCaptureInbox.append(host: host, path: path, scope: scope)
                self?.finish()
            },
            onCancel: { [weak self] in self?.finish() }
        )
        let hosting = UIHostingController(rootView: picker)
        addChild(hosting)
        hosting.view.frame = view.bounds
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hosting.view)
        hosting.didMove(toParent: self)
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}

/// The capture choice: domain by default (prominent), exact page secondary.
private struct ShareCaptureView: View {
    let host: String
    let path: String
    var onPick: (String) -> Void
    var onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "globe")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.accentColor)
                    Text("Track \(host)?")
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("Safari will ask “why are you opening this?” before you browse it.")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 24)

                VStack(spacing: 10) {
                    Button { onPick(WebMatchScope.domain) } label: {
                        Text("Track the whole domain")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)

                    Button { onPick(WebMatchScope.page) } label: {
                        VStack(spacing: 2) {
                            Text("Just this page")
                                .font(.system(.body, design: .rounded).weight(.medium))
                            if !path.isEmpty, path != "/" {
                                Text(path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal)

                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onCancel() } }
            }
        }
    }
}
