import Combine
import Foundation

/// User preferences, persisted as one JSON value in `UserDefaults`.
@MainActor
public final class AppSettings: ObservableObject {
    public static let defaultsKey = "kongclip.settings.v1"

    @Published public var snapshot: SettingsSnapshot {
        didSet {
            let clean = snapshot.sanitized()
            if clean != snapshot { snapshot = clean }
            if snapshot != oldValue { save() }
        }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.snapshot = Self.load(from: defaults)
    }

    public func resetToDefaults() {
        snapshot = SettingsSnapshot()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    private static func load(from defaults: UserDefaults) -> SettingsSnapshot {
        guard let data = defaults.data(forKey: defaultsKey),
              let snapshot = try? JSONDecoder().decode(SettingsSnapshot.self, from: data) else {
            return SettingsSnapshot()
        }
        return snapshot
    }
}
