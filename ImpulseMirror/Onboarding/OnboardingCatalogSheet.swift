import SwiftUI

/// Step 1's full catalog, as a sheet (0082 screen 1b): "Every App We
/// Support" — search, category sections of chips, and the "Request an app"
/// door for everyone else.
///
/// Sections are the registry's own categories, restricted to the ones the
/// packs can read (the `StudyCatalog` membership rule), so the sheet is a
/// live statement of the pack-coverage contract rather than a copy of it.
///
/// "Request an app" drafts a support email — the report-a-problem precedent
/// (`BugReport`, PR #113): the app composes a `mailto:` URL, the user reads
/// the draft in their own mail client and presses send themselves. Nothing
/// is transmitted by the app, and the only prefill is the search text they
/// typed, visible in the draft.
struct OnboardingCatalogSheet: View {
    let catalog: StudyCatalog
    @Binding var selected: StudyCatalog.App?
    /// The sheet's own CTA — confirm the (possibly changed) selection and
    /// advance the funnel.
    var onConfirm: () -> Void

    @State private var query = ""
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    private var visible: [StudyCatalog.App] { catalog.matches(query) }

    private var visibleSections: [(category: SchemeRegistry.Category, apps: [StudyCatalog.App])] {
        let ids = Set(visible.map(\.id))
        return catalog.sections.compactMap { section in
            let members = section.apps.filter { ids.contains($0.id) }
            return members.isEmpty ? nil : (section.category, members)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(FunnelCopy.catalogTitle)
                    .font(.amHeadline)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer(minLength: 0)
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.top, Tokens.Space.l)

            searchField
                .padding(.horizontal, Tokens.gutter)
                .padding(.top, Tokens.Space.m)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(visibleSections, id: \.category) { section in
                        SectionLabel(section.category.title.uppercased())
                            .padding(.top, Tokens.Space.l)
                        CatalogChipFlow(spacing: Tokens.Space.s) {
                            ForEach(section.apps) { app in
                                chip(app)
                            }
                        }
                        .padding(.top, Tokens.Space.s + 2)
                    }

                    requestRow
                        .padding(.top, Tokens.Space.xl)
                }
                .padding(.horizontal, Tokens.gutter)
                .padding(.bottom, Tokens.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Tokens.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ActionStack {
                PrimaryAction(selected.map { FunnelCopy.mirrorCTA($0.name) }
                              ?? FunnelCopy.mirrorCTA("One App")) {
                    onConfirm()
                }
                .opacity(selected == nil ? 0.35 : 1)
                .disabled(selected == nil)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: Tokens.Space.s) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Tokens.textTertiary)
            TextField(FunnelCopy.searchPlaceholder, text: $query)
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, Tokens.Space.m)
        .frame(height: 42)
        .background(Capsule().fill(Tokens.textSecondary.opacity(0.08)))
    }

    private func chip(_ app: StudyCatalog.App) -> some View {
        let isSelected = selected?.id == app.id
        return Button {
            selected = app
        } label: {
            Text(isSelected ? "\(app.name) \u{2713}" : app.name)
                .font(.amCaption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Tokens.onInk : Tokens.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(isSelected ? Tokens.textPrimary
                                              : Tokens.surfaceRaised)
                        .shadow(color: Tokens.cardShadow.opacity(isSelected ? 0 : 1),
                                radius: 3, y: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// The door for a missing app. The lead sentence carries the promise
    /// ("if it opens from your home screen…"), the button drafts the email —
    /// with the search text prefilled as the app's name, since a user who
    /// searched and found nothing has already typed the one fact we need.
    private var requestRow: some View {
        VStack(alignment: .center, spacing: Tokens.Space.s) {
            Text(FunnelCopy.requestLead)
                .font(.amCaption)
                .foregroundStyle(Tokens.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if let url = RequestApp.mailURL(appName: query) { openURL(url) }
            } label: {
                Text(FunnelCopy.requestCTA)
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.textPrimary)
            }
            .buttonStyle(.pressable)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The "Request an app" draft (0082 screen 1b) — the `BugReport` mechanism,
/// pointed at the same support address: a `mailto:` URL the user's own mail
/// client renders as a draft they send themselves. Nothing automatic,
/// nothing attached; the app name is the search text they typed, which they
/// see in the body before sending.
enum RequestApp {
    static func mailURL(appName: String) -> URL? {
        let trimmed = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents(string: "mailto:\(BugReport.supportAddress)")
        components?.queryItems = [
            URLQueryItem(name: "subject", value: FunnelCopy.requestSubject),
            URLQueryItem(name: "body", value: FunnelCopy.requestBody(appName: trimmed)),
        ]
        return components?.url
    }
}

/// A leading-aligned wrap layout for the catalog chips (1b). The stock
/// stacks cannot wrap and a grid pins column widths; this is the minimal
/// `Layout` that flows intrinsic-width chips like text.
struct CatalogChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        return arrange(subviews, in: width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(subviews, in: bounds.width)
        for (subview, origin) in zip(subviews, arrangement.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x,
                                      y: bounds.minY + origin.y),
                          proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews,
                         in width: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Step 1 · catalog sheet") {
    @Previewable @State var selected: StudyCatalog.App?
    OnboardingCatalogSheet(catalog: StudyCatalog.load(),
                           selected: $selected) {}
}
#endif
