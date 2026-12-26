import ActivityKit
import SwiftUI
import WidgetKit
import WorkoutCore

@main
struct PopUpBundle: WidgetBundle {
    var body: some Widget { PopUpWidget() }
}

struct PopUpWidget: Widget {
    private func isOver(_ context: ActivityViewContext<PopUpAttributes>) -> Bool { context.isStale || context.state.isOver == true }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PopUpAttributes.self) { context in
            PopUpLockScreen(popUp: context.state, isOver: isOver(context))
                .activityBackgroundTint(PopUpPaint.back)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(PopUpAttributes.link)
        } dynamicIsland: { context in
            DynamicIsland {
                // Beside the camera, or the rest wouldn't fit in the 160 points the system allows.
                DynamicIslandExpandedRegion(.leading) {
                    PopUpHeading(popUp: context.state, isOver: isOver(context))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PopUpTime(popUp: context.state, isOver: isOver(context))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    PopUpExpanded(popUp: context.state, isOver: isOver(context))
                }
            } compactLeading: {
                Text(context.state.shortLabel(isOver: isOver(context))).fontWeight(.semibold)
            } compactTrailing: {
                PopUpClock(popUp: context.state, isOver: isOver(context))
                    .frame(maxWidth: 52)
            } minimal: {
                PopUpClock(popUp: context.state, isOver: isOver(context))
            }
            .keylineTint(PopUpPaint.go)
            .widgetURL(PopUpAttributes.link)
        }
    }
}
