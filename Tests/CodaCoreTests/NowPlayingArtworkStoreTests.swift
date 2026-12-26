import AppKit
import Testing
@testable import CodaCore

@Suite("Now Playing Artwork Store Tests")
@MainActor
struct NowPlayingArtworkStoreTests {
    @Test func latestArtworkRequestWins() async {
        let firstArtwork = artwork(color: .systemRed)
        let secondArtwork = artwork(color: .systemBlue)
        let store = NowPlayingArtworkStore(player: nil) { url, onCachedImage in
            if url.absoluteString.contains("first-artwork") {
                try? await Task.sleep(nanoseconds: 20_000_000)
                await onCachedImage(firstArtwork)
                return firstArtwork
            }
            await onCachedImage(secondArtwork)
            return secondArtwork
        }
        store.setArtworkNeeded(true)

        store.update(
            trackID: 1,
            artworkURL: "https://example.com/first-artwork.jpg"
        )
        store.update(
            trackID: 2,
            artworkURL: "https://example.com/second-artwork.jpg"
        )
        try? await Task.sleep(nanoseconds: 40_000_000)

        #expect(store.trackID == 2)
        #expect(store.artwork === secondArtwork)
    }

    @Test func missingArtworkImmediatelyUsesFallback() {
        let store = NowPlayingArtworkStore(player: nil) { _, _ in artwork(color: .systemRed) }

        store.update(trackID: 1, artworkURL: nil)

        #expect(store.trackID == 1)
        #expect(store.artwork == nil)
        #expect(store.colors == .fallback)
    }

    @Test func failedArtworkLoadUsesFallback() async {
        let loaderCalls = ImageLoaderCallSignal()
        let store = NowPlayingArtworkStore(player: nil) { _, _ in
            await loaderCalls.record()
            return nil
        }
        store.setArtworkNeeded(true)

        store.update(
            trackID: 1,
            artworkURL: "https://example.com/missing-artwork.jpg"
        )
        await loaderCalls.waitForCall()

        #expect(store.trackID == 1)
        #expect(store.artwork == nil)
        #expect(store.colors == .fallback)
    }

    @Test func waitsForAConsumerBeforeLoadingArtwork() async {
        let loaderCalls = ImageLoaderCallSignal()
        let store = NowPlayingArtworkStore(player: nil) { _, _ in
            await loaderCalls.record()
            return nil
        }

        store.update(
            trackID: 1,
            artworkURL: "https://example.com/artwork.jpg"
        )

        #expect(await loaderCalls.callCount() == 0)

        store.setArtworkNeeded(true)
        await loaderCalls.waitForCall()

        #expect(await loaderCalls.callCount() == 1)
    }

    @Test func showsCachedArtworkBeforeFullSizeLoaderReturns() async {
        let preview = artwork(color: .systemGreen)
        let calls = ImageLoaderCallSignal()
        let (response, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let store = NowPlayingArtworkStore(player: nil) { _, onCachedImage in
            await onCachedImage(preview)
            await calls.record()
            for await _ in response { break }
            return nil
        }
        store.setArtworkNeeded(true)
        store.update(trackID: 1, artworkURL: "https://example.com/thumbnail.jpg")
        await calls.waitForCall()

        #expect(store.artwork === preview)
        #expect(store.trackID == 1)
    }

    @Test func clearsArtworkWhenReplacementHasNoURLOrFailsAndWhenQueueStops() async {
        let previous = artwork(color: .systemRed)
        let calls = ImageLoaderCallSignal()
        let (response, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let store = NowPlayingArtworkStore(player: nil) { url, onCachedImage in
            if url.absoluteString.contains("first") {
                await onCachedImage(previous)
                await calls.record()
                return previous
            }
            for await _ in response { break }
            return nil
        }
        store.setArtworkNeeded(true)
        store.update(trackID: 1, artworkURL: "https://example.com/first.jpg")
        await calls.waitForCall()
        #expect(store.artwork === previous)

        // Switching to a track with a nil artworkURL immediately clears the old cover.
        store.update(trackID: 2, artworkURL: nil)
        #expect(store.trackID == 2)
        #expect(store.artwork == nil)
        #expect(store.colors == .fallback)

        // Load Track 1 again, then switch to Track 3 whose image loader fails -> clears old cover.
        store.update(trackID: 1, artworkURL: "https://example.com/first.jpg")
        for _ in 0..<10 { await Task.yield() }
        #expect(store.artwork === previous)

        store.update(trackID: 3, artworkURL: "https://example.com/third.jpg")
        continuation.yield(())
        for _ in 0..<20 { await Task.yield() }
        #expect(store.trackID == 3)
        #expect(store.artwork == nil)
        #expect(store.colors == .fallback)

        store.update(trackID: nil, artworkURL: nil)
        #expect(store.artwork == nil)
        #expect(store.colors == .fallback)
    }

    private func artwork(color: NSColor) -> PlatformImage {
        let image = PlatformImage(size: NSSize(width: 2, height: 2))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        image.unlockFocus()
        return image
    }
}

private actor ImageLoaderCallSignal {
    private var count = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func record() {
        count += 1
        let waiters = waiters
        self.waiters = []
        waiters.forEach { $0.resume() }
    }

    func waitForCall() async {
        guard count == 0 else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func callCount() -> Int { count }
}
