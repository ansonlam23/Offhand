import CoreGraphics

public enum ScreenLock {
    /// While the screen is locked, macOS hides other apps' windows from Accessibility.
    public static var isLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    public static let explanation = "Your screen is locked, and macOS hides other apps' windows from Accessibility until you unlock it."
}
