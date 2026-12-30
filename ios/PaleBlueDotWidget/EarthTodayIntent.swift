import AppIntents
import GlobeCore

// Xcode reads this file by itself for the choices in the widget's settings, and stops at a
// declaration of several names at once.

/// Which place the widget shows.
struct EarthTodayIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "widget_name"
    static var description = IntentDescription("text_which_place_should_this_widget_show_other_widgets_can_show_differ")

    @Parameter(title: "widget_change_place") var place: City?
}

/// One of the app's cities.
struct City: AppEntity {
    let id: String
    let name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "text_places"
    static var defaultQuery = Cities()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ place: Place) {
        id = place.id
        name = place.name
    }
}

struct Cities: EntityStringQuery {
    func entities(for ids: [String]) async throws -> [City] { CityCatalog.all.filter { ids.contains($0.id) }.map(City.init) }
    func entities(matching text: String) async throws -> [City] { CityCatalog.search(text).map(City.init) }
    func suggestedEntities() async throws -> [City] { CityCatalog.search("").map(City.init) }
}
