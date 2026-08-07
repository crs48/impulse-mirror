import SwiftUI

/// One tracked-app row inside a Card (0060): sand letter-avatar chip, name,
/// and an optional trailing detail ("14 today", or "Paused") with a chevron.
/// The letter chip replaces the old SF-symbol row treatment on canvas screens.
///
/// The detail is the row's whole trailing vocabulary — 0067 tried a state glyph
/// beside it for the per-app pause and cut it: "Paused" already says the state,
/// and the `zzz` only added weight to the row a user is trying to quiet.
struct AppRow: View {
    let name: String
    var detail: String?
    /// 0068 — the number inside `detail` ("14 today"), so the count rolls
    /// rather than blinking when a reach lands. Optional: a row whose detail
    /// carries no figure just does not animate.
    var detailValue: Int?
    var showsChevron = true

    var body: some View {
        HStack(spacing: Tokens.Space.m) {
            Text(String(name.prefix(1)).uppercased())
                .font(.amLabel)
                .foregroundStyle(Tokens.onChip)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Tokens.chip)
                )
            Text(name)
                .font(.amBody)
                .foregroundStyle(Tokens.textPrimary)
            Spacer(minLength: Tokens.Space.s)
            if let detail {
                Text(detail)
                    .font(.amBody)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(detailValue ?? 0)))
                    .motion(Motion.response, value: detailValue ?? 0)
                    .foregroundStyle(Tokens.textSecondary)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.amCaption.weight(.semibold))
                    .foregroundStyle(Tokens.textTertiary)
            }
        }
        .padding(.horizontal, Tokens.Space.m)
        .frame(minHeight: Tokens.rowHeight)
        .contentShape(Rectangle())
    }
}
