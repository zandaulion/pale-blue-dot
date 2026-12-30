import Foundation
import GlobeCore

/// The app's own cities, named in its language.
enum CityCatalog {
    static let english: [Place] = {
        guard let url = Bundle.main.url(forResource: "cities", withExtension: "json"),
              let cities = try? JSONDecoder().decode([Place].self, from: Data(contentsOf: url)) else {
            assertionFailure("No cities")
            return []
        }
        return cities
    }()

    static let all: [Place] = english.map { city in
        var city = city
        city.name = L(city.id.replacing(":", with: "_").replacing("-", with: "_"))
        return city
    }

    /// One in each hemisphere, to compare the seasons.
    static let seasonPair = all.filter { ["city:london", "city:sydney"].contains($0.id) }

    /// Finds cities by their names in the app's language and in English.
    static func search(_ text: String) -> [Place] {
        all.search(text, locale: AppLanguage.locale, otherNames: englishNames)
    }

    private static let englishNames = Dictionary(uniqueKeysWithValues: english.map { ($0.id, $0.name) })
}

extension EarthEvent.Kind {
    var label: String {
        switch self {
        case .earthquake: L("text_earthquake")
        case .volcano: L("text_volcano")
        case .wildfire: L("text_wildfire")
        case .storm: L("text_storm")
        }
    }
}
