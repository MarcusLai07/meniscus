// Which class each widget is.

import BarModel

extension WidgetKind {
    @MainActor func make(_ host: WidgetHost) -> Widget {
        switch self {
        case .mail: MailWidget(host)
        case .calls: CallsWidget(host)
        case .agents: AgentsWidget(host)
        case .system: SystemWidget(host)
        case .weather: WeatherWidget(host)
        case .tools: ToolsWidget(host)
        case .reminders: RemindersWidget(host)
        case .notes: NotesWidget(host)
        case .photos: PhotosWidget(host)
        case .windows: WindowsWidget(host)
        }
    }

    @MainActor var type: Widget.Type {
        switch self {
        case .mail: MailWidget.self
        case .calls: CallsWidget.self
        case .agents: AgentsWidget.self
        case .system: SystemWidget.self
        case .weather: WeatherWidget.self
        case .tools: ToolsWidget.self
        case .reminders: RemindersWidget.self
        case .notes: NotesWidget.self
        case .photos: PhotosWidget.self
        case .windows: WindowsWidget.self
        }
    }
}
