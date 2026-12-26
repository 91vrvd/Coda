import Foundation
import Testing
@testable import CodaCore

@Suite("Per-source plugin capability controls")
struct PluginCapabilityControlTests {
    private static func installed(_ manifest: PluginManifest) -> InstalledPlugin {
        InstalledPlugin(manifest: manifest, digest: "a", origin: .file("fixture"), installedAt: Date(), approvedDigest: "a")
    }

    @Test func legacyRegistryAndUpdatesKeepUserChoices() throws {
        var plugin = Self.installed(PluginRuntimeTests.manifest(sources: ["one", "two"], requires: ["search@1", "lyrics@1"]))
        let old = try JSONEncoder().encode(plugin)
        #expect(!String(decoding: old, as: UTF8.self).contains("disabledCapabilities"))
        plugin = try JSONDecoder().decode(InstalledPlugin.self, from: old)
        #expect(plugin.allowsCapability("search@1", source: "one"))
        #expect(!plugin.allowsCapability("lyrics@1", source: "missing"))
        #expect(!plugin.allowsCapability("auth@1", source: "two"))
        plugin.setCapability("search@1", enabled: false, source: "one")
        plugin.setCapability("auth@1", enabled: false, source: "one")
        plugin = try JSONDecoder().decode(InstalledPlugin.self, from: JSONEncoder().encode(plugin))
        #expect(plugin.disabledCapabilities == ["one": ["search@1"]])
        let states: [String: PluginSourceState] = ["one": .matchOnly, "two": .enabled]
        let access = plugin.runtimeAccess(states: states)
        #expect(!access.permits("one", "search@1", "searchSongs"))
        #expect(access.permits("one", "lyrics@1", "getLyrics"))
        #expect(access.permits("two", "search@1", "searchSongs"))
        plugin.digest = "new"
        #expect(!plugin.isApproved)
        #expect(!plugin.runtimeAccess(states: states).permits("two", "search@1", "searchSongs"))
        plugin.approvedDigest = plugin.digest
        #expect(plugin.runtimeAccess(states: states) == access)
        #expect(!plugin.runtimeAccess(states: ["two": .disabled]).permits("two", "", "getAvailability"))
        plugin.setCapability("search@1", enabled: true, source: "one")
        #expect(plugin.disabledCapabilities == nil)
    }

    @Test(arguments: PluginManifest.hostCapabilities.subtracting(["covers@1", "coda.settingsSync@1"]).sorted())
    func eachControlGatesOnlyItsDeclaredEndpoint(capability: String) throws {
        let manifest = PluginRuntimeTests.manifest(requires: [capability, capability, "covers@1", "coda.settingsSync@1"])
        try manifest.validate(hostVersion: "1.5.0")
        #expect(manifest.sources[0].controllableCapabilities == [capability])
        var plugin = Self.installed(manifest)
        let offered = PluginSourceRegistration(capabilities: [capability: .init(members: ["probe"], values: ["count": 1])],
                                               hasAvailability: false)
        plugin.setCapability(capability, enabled: false, source: "demo")
        let access = plugin.runtimeAccess(states: ["demo": .enabled])
        #expect(!access.permits("demo", capability, "probe"))
        #expect(!access.exposed(offered, source: "demo").has(capability))
        #expect(access.exposed(offered, source: "other") == offered)
        plugin.setCapability(capability, enabled: true, source: "demo")
        #expect(plugin.runtimeAccess(states: ["demo": .enabled]).exposed(offered, source: "demo") == offered)
    }

    @Test func staleOfferDoesNotReplaceDifferentPackage() throws {
        let entry = PluginIndex.Entry(id: "demo", name: "Demo", version: "1.0.0", url: "https://example.com/demo")
        var manifest = PluginRuntimeTests.manifest()
        try entry.validatePackage(manifest)
        manifest.version = "1.0.0-preview"
        #expect(throws: PluginManager.InstallError.self) { try entry.validatePackage(manifest) }
        manifest.version = entry.version
        manifest.id = "other"
        #expect(throws: PluginManager.InstallError.self) { try entry.validatePackage(manifest) }
    }

    @Test func cachedCallsAndReregistrationRespectChanges() async throws {
        let manifest = PluginRuntimeTests.manifest(sources: ["one", "two"], requires: ["search@1", "playback.audio@1", "lyrics@1"])
        let runtime = try PluginRuntimeTests.runtime("""
            module.exports.activate = function (coda) {
              for (const id of ["one", "two"]) {
                let calls = 0;
                const handle = coda.sources.register({ id, capabilities: {
                  "search@1": { searchSongs: function () { return ++calls; } },
                  "playback.audio@1": { getAudioSource: function () { return null; } },
                  "lyrics@1": { getLyrics: function () { handle.changed(); return id; } }
                } });
              }
            };
            """, manifest: manifest)
        defer { runtime.stop() }
        runtime.updateAccess(.init(disabled: ["one": ["search@1"]]))
        try await runtime.start()
        #expect(!runtime.isSourceOnly("one"))
        let audio = ScriptAudioSource(runtime: runtime, sourceID: "one", mode: .platform)
        #expect(await !audio.isAvailable())
        #expect(try await runtime.invoke(source: "one", capability: "lyrics@1", member: "getLyrics") == "one")
        #expect(runtime.sourceRegistrations["one"]?.has("search@1") == false)
        await #expect(throws: PluginError.self) {
            try await runtime.invoke(source: "one", capability: "search@1", member: "searchSongs")
        }
        #expect(try await runtime.invoke(source: "two", capability: "search@1", member: "searchSongs") == 1)
        runtime.updateAccess(.init(inactive: ["two"]))
        #expect(await audio.isAvailable())
        #expect(try await runtime.invoke(source: "one", capability: "search@1", member: "searchSongs") == 1)
        await #expect(throws: PluginError.self) {
            try await runtime.invoke(source: "two", capability: "lyrics@1", member: "getLyrics")
        }
        runtime.updateAccess(.init(disabled: ["one": ["playback.audio@1"]]))
        #expect(await !audio.isAvailable())
        runtime.updateAccess(.init())
        #expect(try await runtime.invoke(source: "two", capability: "search@1", member: "searchSongs") == 2)
    }

    @Test @MainActor func noAccountAndReadOnlyProvidersPreserveFallback() async throws {
        let manifest = PluginRuntimeTests.manifest(requires: ["auth@1", "library@1", "mutations@1", "search@1"])
        let runtime = try PluginRuntimeTests.runtime("""
            module.exports.activate = function (coda) {
              coda.sources.register({id:"demo", capabilities:{
                "auth@1": {webLogin: function () {}, logout: function () { return true; }},
                "library@1": {getUserPlaylists: function () { return []; }},
                "mutations@1": {likeSong: function () {}},
                "search@1": {searchSongs: function () { throw coda.sources.error("network", "offline"); }}
              }});
            };
            """, manifest: manifest)
        defer { runtime.stop() }
        try await runtime.start()
        let platform = ScriptPlatform(runtime: runtime, source: manifest.sources[0],
                                      registration: try #require(runtime.sourceRegistrations["demo"]))
        #expect(!platform.hasSession)
        #expect(platform.makeQRLogin() != nil)
        #expect(platform.descriptor.audioSource == nil)
        runtime.updateAccess(.init(disabled: ["demo": ["auth@1", "mutations@1"]]))
        platform.update(try #require(runtime.sourceRegistrations["demo"]))
        #expect(platform.makeQRLogin() == nil)
        #expect(platform.has("library@1", "getUserPlaylists"))
        #expect(!platform.has("mutations@1", "likeSong"))
        #expect(platform.has("auth@1", "logout"))
        #expect(try await runtime.invoke(source: "demo", capability: "auth@1", member: "logout") == true)
        await #expect(throws: PluginError(code: "network", message: "offline")) {
            try await runtime.invoke(source: "demo", capability: "search@1", member: "searchSongs")
        }
        runtime.updateAccess(.init())
        platform.update(try #require(runtime.sourceRegistrations["demo"]))
        #expect(platform.makeQRLogin() != nil)
        #expect(platform.has("mutations@1", "likeSong"))
        #expect(!platform.hasSession)
    }
}
