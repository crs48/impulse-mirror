import SwiftUI

/// Per-block and whole-report share for the study report (0083 WP7): every
/// major block renders to a shareable image through the generalized
/// `ShareImageRenderer` — the wrapped card's export machinery, whose
/// card-deck callers are now deleted (0080 swap); this is its surviving
/// caller. Images render ON DEMAND, one at a time
/// — a whole-report eager render is the out-of-memory pattern the wrapped
/// share bar already avoids.
enum ReportShareScope {
    case wholeReport
    case section(ReportSectionModel)
}

struct ReportShareItem: Identifiable {
    let id = UUID()
    let image: Image
    /// The share-sheet preview title. Chrome, composed from the document.
    let title: String
}

@MainActor
enum ReportShareRender {

    static func item(for scope: ReportShareScope,
                     model: StudyReportModel) -> ReportShareItem? {
        let title = "Week \(model.weekIndex): \(model.appName)"
        let image: Image?
        switch scope {
        case .wholeReport:
            image = renderClamped(ReportExportView(model: model, only: nil))

        case .section(let section) where section.key == .shareCard:
            // The share card exports at the story geometry, like the
            // wrapped cards always have.
            guard case .shareStats(let stats) = section.payload else { return nil }
            image = ShareImageRenderer.render(
                ReportShareCardExportView(section: section, stats: stats),
                width: 360, height: 640,
                colorScheme: .dark)

        case .section(let section):
            image = renderClamped(ReportExportView(model: model, only: section.key))
        }
        return image.map { ReportShareItem(image: $0, title: title) }
    }

    /// A bitmap side longer than 8192px comes back from `ImageRenderer`
    /// LOOKING valid but with a broken backing store (it will not encode) —
    /// the dense week's whole-report export found this at @2x. So: probe at
    /// @1x, then render at the largest whole scale that keeps every side
    /// under the limit. A sparse report still exports @3x; a dense one
    /// trades resolution for actually working.
    private static let maxPixelSide = 8100

    private static func renderClamped(_ view: ReportExportView) -> Image? {
        guard let probe = ShareImageRenderer.renderCG(
            view, width: ReportLayout.exportWidth, scale: 1, colorScheme: .light)
        else { return nil }
        let longSide = max(probe.width, probe.height, 1)
        let scale = max(1, min(3, maxPixelSide / longSide))
        return ShareImageRenderer.render(view, width: ReportLayout.exportWidth,
                                         scale: CGFloat(scale), colorScheme: .light)
    }
}

/// The export layout: the live view's own section builders re-hosted in a
/// plain VStack (a LazyVStack renders nothing off-screen under
/// `ImageRenderer`), on the paper ground at the boards' page width.
/// Exports pin the light appearance and the standard type size (the
/// `ShareCardRenderer` determinism convention): a shared image should not
/// depend on the sender's settings. `only` narrows the render to a single
/// section for the per-block share; the hidden-note line stays out of
/// single-block exports (the export is a block, not the report).
struct ReportExportView: View {
    let model: StudyReportModel
    let only: SectionKey?

    var body: some View {
        VStack(alignment: .leading, spacing: ReportLayout.cardSpacing) {
            StudyReportView(model: effectiveModel).sectionViews
        }
        .padding(Tokens.Space.m)
        .frame(width: ReportLayout.exportWidth)
        .background(Tokens.surface)
        .environment(\.reportExportMode, true)
    }

    private var effectiveModel: StudyReportModel {
        guard let only else { return model }
        var doc = model.document
        doc.sections = doc.sections.map { section in
            section.key == only
                ? section
                : StudyReport.Section(key: section.key, hidden: true,
                                      blocks: nil, chips: nil, data: nil)
        }
        doc.meta.hiddenNote = nil
        return StudyReportModel(document: doc)
    }
}

extension StudyReportView {
    /// Internal init for the export path, which already has a model.
    init(model: StudyReportModel) {
        self.model = model
    }
}

// MARK: - The sheet

/// The share sheet: the ProBeta export pattern — render first, then a
/// medium sheet holding the `ShareLink`.
struct ReportShareSheet: View {
    let item: ReportShareItem

    var body: some View {
        ShareLink(
            item: item.image,
            preview: SharePreview(item.title, image: item.image)
        ) {
            Label("Share \(item.title)", systemImage: "square.and.arrow.up")
                .font(.amAction)
        }
        .padding()
        .compatDetents([.medium])
    }
}
