import Foundation

/// Handles `attentionmirror://reflect?target=<uuid>` deep links.
///
/// The App Intent (0001) is the primary entry point; this route is a
/// future-proofing seam (0002's Safari extension will redirect here) and a handy
/// way to trigger a reflection from a link.
enum DeepLinkRouter {
    @MainActor
    static func handle(_ url: URL) {
        guard url.scheme == "attentionmirror",
              url.host == "reflect",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let targetParam = components.queryItems?.first(where: { $0.name == "target" })?.value,
              let targetId = UUID(uuidString: targetParam),
              TargetStore.shared.target(id: targetId) != nil
        else { return }
        ReflectionRouter.shared.begin(targetId: targetId, startedAt: Date(), surface: "deepLink")
    }
}
