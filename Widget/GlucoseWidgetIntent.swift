import AppIntents

/// The graph window the user can pick in the widget's edit screen, like the
/// Dexcom G6 "Sensor Readings" widget. The long (medium) widget offers all of
/// these; on the small widget the longer windows just render denser.
enum GraphWindow: String, AppEnum, CaseIterable {
    case h1, h3, h6, h12, h24

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Graph Window"

    static var caseDisplayRepresentations: [GraphWindow: DisplayRepresentation] = [
        .h1: "1 Hour",
        .h3: "3 Hours",
        .h6: "6 Hours",
        .h12: "12 Hours",
        .h24: "24 Hours",
    ]

    var hours: Double {
        switch self {
        case .h1: return 1
        case .h3: return 3
        case .h6: return 6
        case .h12: return 12
        case .h24: return 24
        }
    }
}

/// Light or dark, set per widget.
enum WidgetLook: String, AppEnum, CaseIterable {
    case gluco, phone, light, dark

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Appearance"
    static var caseDisplayRepresentations: [WidgetLook: DisplayRepresentation] = [
        .gluco: "Same as Gluco",
        .phone: "Same as iPhone",
        .light: "Light",
        .dark: "Dark",
    ]
}

/// The configuration behind the Gluco widget: how many hours of trend to show
/// (3 to match the old fixed behavior) and light or dark.
struct GlucoseWidgetConfig: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Gluco"
    static var description = IntentDescription("Choose how many hours of trend to show, and light or dark.")

    @Parameter(title: "Graph", default: .h3)
    var window: GraphWindow

    @Parameter(title: "Appearance", default: .gluco)
    var look: WidgetLook

    init() {}
}
