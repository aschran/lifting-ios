import ActivityKit
import SwiftUI
import WidgetKit
import WorkoutCore

@main
struct PopUpBundle: WidgetBundle {
    var body: some Widget { PopUpWidget() }
}

struct PopUpWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PopUpAttributes.self) { context in
            PopUpLockScreen(popUp: context.state, isOver: context.isStale)
                .activityBackgroundTint(PopUpPaint.back)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(PopUpAttributes.link)
        } dynamicIsland: { context in
            DynamicIsland {
                // Beside the camera, or the rest wouldn't fit in the 160 points the system allows.
                DynamicIslandExpandedRegion(.leading) {
                    PopUpHeading(popUp: context.state, isOver: context.isStale)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PopUpTime(popUp: context.state, isOver: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    PopUpExpanded(popUp: context.state, isOver: context.isStale)
                }
            } compactLeading: {
                Text(context.state.shortLabel(isOver: context.isStale)).fontWeight(.semibold)
            } compactTrailing: {
                PopUpClock(popUp: context.state, isOver: context.isStale)
                    .frame(maxWidth: 52)
            } minimal: {
                PopUpClock(popUp: context.state, isOver: context.isStale)
            }
            .keylineTint(PopUpPaint.go)
            .widgetURL(PopUpAttributes.link)
        }
    }
}
