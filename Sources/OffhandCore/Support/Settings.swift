import Foundation

public enum Settings {
    /// The app uses its own defaults; offhandctl reads the app's domain so both agree.
    public static var defaults: UserDefaults {
        if Bundle.main.bundleIdentifier == Paths.appID {
            return .standard
        }
        return UserDefaults(suiteName: Paths.appID) ?? .standard
    }
}
