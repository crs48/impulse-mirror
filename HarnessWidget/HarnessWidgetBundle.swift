import WidgetKit
import SwiftUI
import ActivityKit

/// The widget extension that renders the harness Live Activity (0029). It exists only
/// to host the `ActivityConfiguration` — Live Activities can't be declared inside the
/// app target. Shares `HarnessActivityAttributes.swift` with the app.
@main
struct HarnessWidgetBundle: WidgetBundle {
    var body: some Widget {
        HarnessLiveActivityWidget()
    }
}

struct HarnessLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HarnessActivityAttributes.self) { context in
            // Lock Screen / banner presentation.
            HStack(spacing: 14) {
                Image(systemName: "figure.climbing")
                    .font(.title2)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Harness · \(context.attributes.appName)")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Come up for air in")
                        .font(.subheadline.weight(.medium))
                }
                Spacer()
                countdown(context, width: 92)
                    .font(.system(.title2, design: .rounded).weight(.semibold))
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.appName, systemImage: "figure.climbing")
                        .font(.caption)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context, width: 62)
                        .font(.system(.headline, design: .rounded))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Tap when you're ready to come up for air.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "figure.climbing")
            } compactTrailing: {
                countdown(context, width: 46)
                    .font(.system(.callout, design: .rounded).weight(.medium))
            } minimal: {
                Image(systemName: "figure.climbing")
            }
            .keylineTint(.teal)
        }
    }

    /// A self-updating countdown to the harness's fire date (no push updates needed).
    private func countdown(_ context: ActivityViewContext<HarnessActivityAttributes>,
                           width: CGFloat) -> some View {
        Text(timerInterval: context.attributes.armedAt...context.attributes.fireDate,
             countsDown: true)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .frame(width: width)
    }
}
