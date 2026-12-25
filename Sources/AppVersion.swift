import Foundation

enum AppVersion {
    static let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.0.0"
}
