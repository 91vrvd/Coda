import Foundation

/// Local preferences restrict the app's calls into a plugin. They never grant
/// permission, change the manifest/digest, or edit a saved account.
extension InstalledPlugin {
    func allowsCapability(_ capability: String, source: String) -> Bool {
        manifest.sources.contains { $0.id == source && $0.requires.contains(capability) }
            && disabledCapabilities?[source]?.contains(capability) != true
    }

    mutating func setCapability(_ capability: String, enabled: Bool, source: String) {
        guard manifest.sources.contains(where: { $0.id == source && $0.requires.contains(capability) }) else { return }
        var disabled = disabledCapabilities ?? [:]
        if enabled {
            disabled[source]?.remove(capability)
            if disabled[source]?.isEmpty == true { disabled[source] = nil }
        } else {
            disabled[source, default: []].insert(capability)
        }
        disabledCapabilities = disabled.isEmpty ? nil : disabled
    }

    func runtimeAccess(states: [String: PluginSourceState]) -> PluginRuntimeAccess {
        let inactive = manifest.sources.filter { !isApproved || (states[$0.id] ?? .disabled) == .disabled }
        return PluginRuntimeAccess(inactive: Set(inactive.map(\.id)), disabled: disabledCapabilities ?? [:])
    }
}

extension PluginManifest.Source {
    /// Only list capabilities with a call site in the host. Some SDK names
    /// are reserved for future use and have no operation to turn off yet.
    var controllableCapabilities: [String] {
        var seen = Set<String>()
        return requires.filter {
            PluginManifest.hostCapabilities.contains($0) && $0 != "covers@1" && $0 != "coda.settingsSync@1"
                && seen.insert($0).inserted
        }
    }
}

/// Read both by the registration bridge and on the JS queue. The latter also
/// protects callers holding an old descriptor, e.g. an audio preloader.
struct PluginRuntimeAccess: Equatable, Sendable {
    var inactive: Set<String> = []
    var disabled: [String: Set<String>] = [:]

    // Disabling sign-in must not prevent explicit logout or cancelling a QR request.
    private static let accountCleanup: Set<String> = ["logout", "revoke", "cancelQr", "cancelLogin"]

    func permits(_ source: String, _ capability: String, _ member: String) -> Bool {
        guard !inactive.contains(source) else { return false }
        guard disabled[source]?.contains(capability) == true else { return true }
        return capability == "auth@1" && Self.accountCleanup.contains(member)
    }

    func exposed(_ registration: PluginSourceRegistration, source: String) -> PluginSourceRegistration {
        if inactive.contains(source) { return .init(capabilities: [:], hasAvailability: false) }
        guard let blocked = disabled[source], !blocked.isEmpty else { return registration }
        var result = registration
        for capability in blocked {
            guard let old = result.capabilities.removeValue(forKey: capability), capability == "auth@1" else { continue }
            let cleanup = old.members.intersection(Self.accountCleanup)
            if !cleanup.isEmpty { result.capabilities[capability] = .init(members: cleanup, values: [:]) }
        }
        return result
    }
}

/// Preserve the original shape even when a user hides all but audio and lyrics.
/// Otherwise a full platform would be misclassified as a foreign audio source.
extension PluginSourceRegistration {
    var isSourceOnly: Bool {
        capabilities.keys.allSatisfy { $0 == "playback.audio@1" || $0 == "lyrics@1" || $0.hasPrefix("x.") }
    }
}
