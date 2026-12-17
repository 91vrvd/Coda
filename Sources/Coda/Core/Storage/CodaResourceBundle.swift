import Foundation

/// Resolves the `Coda_CodaCore` SwiftPM resource bundle across macOS `.app`
/// (`Contents/Resources/`), iOS `.app` (`.app/`), and SwiftPM/Xcode test runners.
///
/// SwiftPM's synthesized `Bundle.module` accessor only searches `Bundle.main.bundleURL`
/// (app root, not `Contents/Resources/` on macOS) and the original build machine's
/// `.build/...` path — calling `Swift.fatalError` on any other Mac. Checking the real
/// app bundle locations first keeps macOS 15+ and iOS builds portable to every machine.
enum CodaResourceBundle {
    private final class BundleAnchor: NSObject {}

    nonisolated static let bundleName = "Coda_CodaCore"
    nonisolated static let bundleDirectoryName = "\(bundleName).bundle"

    nonisolated static let current: Bundle? = resolveBundle()

    nonisolated static func resolveBundle(
        mainBundle: Bundle = .main,
        anchorBundle: Bundle? = Bundle(for: BundleAnchor.self),
        allowModuleFallback: Bool? = nil
    ) -> Bundle? {
        for url in candidateURLs(mainBundle: mainBundle, anchorBundle: anchorBundle) {
            if let loaded = Bundle(url: url) {
                return loaded
            }
        }
        let shouldFallback = allowModuleFallback ?? (mainBundle.bundleURL.pathExtension != "app")
        guard shouldFallback else { return nil }
        return Bundle.module
    }

    nonisolated static func candidateURLs(
        mainBundle: Bundle = .main,
        anchorBundle: Bundle? = Bundle(for: BundleAnchor.self)
    ) -> [URL] {
        var candidates: [URL] = []
        if let mainURL = mainBundle.url(forResource: bundleName, withExtension: "bundle") {
            candidates.append(mainURL)
        }
        if let resURL = mainBundle.resourceURL?.appendingPathComponent(bundleDirectoryName, isDirectory: true) {
            candidates.append(resURL)
        }
        candidates.append(mainBundle.bundleURL.appendingPathComponent(bundleDirectoryName, isDirectory: true))
        if let anchorBundle {
            if let anchorRes = anchorBundle.url(forResource: bundleName, withExtension: "bundle") {
                candidates.append(anchorRes)
            }
            candidates.append(anchorBundle.bundleURL.appendingPathComponent(bundleDirectoryName, isDirectory: true))
            candidates.append(
                anchorBundle.bundleURL
                    .deletingLastPathComponent()
                    .appendingPathComponent(bundleDirectoryName, isDirectory: true)
            )
        }
        var seen = Set<String>()
        return candidates.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }
}
