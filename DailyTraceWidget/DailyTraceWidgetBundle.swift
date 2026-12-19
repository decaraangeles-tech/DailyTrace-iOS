import WidgetKit
import SwiftUI

@main
struct DailyTraceWidgetBundle: WidgetBundle {
    var body: some Widget {
        FootprintWidget()
        DailyTraceLiveActivity()
    }
}
