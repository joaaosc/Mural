import Foundation

enum BoardGridPreference {
    static let storageKey = "showsMagneticGrid"

    static var isEnabled: Bool {
        get { AppearancePreferences.appDefaults.bool(forKey: storageKey) }
        set { AppearancePreferences.appDefaults.set(newValue, forKey: storageKey) }
    }
}
