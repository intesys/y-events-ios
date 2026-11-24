import Foundation

/**
 A random identifier of this installation, created on first use and kept in `UserDefaults`.

 The library never sends it. An app that adds it to its events must declare it in its own
 privacy manifest.
 */
public enum UserID {
    static let userIDKey = "UserUUID"

    private static let lock = NSLock()

    public static var userID: String {
        lock.lock()
        defer { lock.unlock() }
        let defaults = UserDefaults.standard
        if let stored = defaults.string(forKey: userIDKey), !stored.isEmpty {
            return stored
        }
        let generated = UUID().uuidString + String(Int(Date().timeIntervalSince1970))
        defaults.set(generated, forKey: userIDKey)
        return generated
    }
}
