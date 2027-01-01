import Foundation
import Testing
@testable import CodaCore

@Suite("Search refresh safety")
@MainActor
struct SearchRefreshTests {
    // Aggregate search consults provider capabilities before it invokes the
    // injected loader. Tests must not depend on plugins installed on a device.
    private func fixture(_ query: String, search: @escaping SearchViewModel.Loader) -> SearchViewModel {
        SearchViewModel(query: query, supports: { _ in true }, search: search)
    }

    private func waitForRequest(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !ready(), ContinuousClock.now < deadline { await Task.yield() }
        try #require(ready(), "Fixture loader never received the expected request")
    }

    @Test func composingPinyinMarkedTextDoesNotFireNetworkSearch() async {
        let model = SearchViewModel(query: "漩涡peng\u{2006}lin", supports: { _ in true }) { _, _, _, _ in
            Issue.record("Uncommitted Pinyin IME marked text must not trigger search requests")
            throw URLError(.cancelled)
        }
        #expect(SearchViewModel.isComposingMarkedQuery("xuan\u{2006}wo"))
        #expect(!SearchViewModel.isComposingMarkedQuery("漩涡 彭羚"))
        await model.load(tab: .all)
        #expect(model.songs.isEmpty && !model.loadedTabs.contains(.all))
    }

    @Test func emptyProviderDoesNotAskForUnsupportedCategories() async {
        let model = SearchViewModel(query: "empty", supports: { _ in false }) { _, _, _, _ in
            Issue.record("Unsupported categories must not start requests")
            throw URLError(.unsupportedURL)
        }
        await model.load(tab: .all)
        #expect(model.songs.isEmpty && model.artists.isEmpty && model.albums.isEmpty && model.playlists.isEmpty)
        #expect(!model.horizontalLoading(for: .albums).hasMore)
        #expect(!model.hasMoreSongs)
    }

    private func result(id: Int) throws -> SearchPage {
        try JSONDecoder().decode(SearchPage.self,
            from: Data("{\"songs\":[{\"id\":\(id),\"name\":\"song\"}]}".utf8))
    }

    @Test func olderQueryCannotOverwriteNewerResults() async throws {
        var pending: CheckedContinuation<SearchPage, Error>?
        let fresh = try result(id: 2)
        let model = fixture("old") { query, _, _, _ in
            if query == "old" { return try await withCheckedThrowingContinuation { pending = $0 } }
            return fresh
        }
        let old = Task { await model.load(tab: .songs) }
        try await waitForRequest { pending != nil }
        model.setQuery("new")
        await model.load(tab: .songs)
        pending?.resume(returning: try result(id: 1))
        await old.value
        #expect(model.songs.map(\.id) == [2])
    }

    @Test func failedTabCanRetry() async throws {
        var attempts = 0
        let fresh = try result(id: 2)
        let model = fixture("song") { _, _, _, _ in
            attempts += 1
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            return fresh
        }
        await model.load(tab: .songs)
        #expect(!model.loadedTabs.contains(.songs))
        #expect(model.errorMessage != nil)
        await model.load(tab: .songs)
        #expect(attempts == 2)
        #expect(model.loadedTabs.contains(.songs))
        #expect(model.errorMessage == nil)
    }

    @Test func switchingThroughAllRestoresFullSongTab() async throws {
        let full = try result(id: 100)
        let preview = try result(id: 12)
        let model = fixture("song") { _, _, limit, _ in limit == 100 ? full : preview }
        await model.load(tab: .songs)
        #expect(model.songs.first?.id == 100)
        await model.load(tab: .all)
        #expect(model.songs.first?.id == 12)
        await model.load(tab: .songs)
        #expect(model.songs.first?.id == 100)
    }

    private func page(_ ids: [Int], total: Int? = nil) throws -> SearchPage {
        var json: [String: Any] = ["songs": ids.map { ["id": $0, "name": "song"] }]
        if let total { json["songCount"] = total }
        return try JSONDecoder().decode(SearchPage.self,
            from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func paginationAppendsUniqueSongsAndStopsAtEnd() async throws {
        var offsets: [Int] = []
        let first = try page(Array(1...100), total: 102)
        let last = try page([100, 101, 102], total: 102)
        let model = fixture("song") { _, _, _, offset in
            offsets.append(offset)
            return offset == 0 ? first : last
        }
        model.tab = .songs
        await model.load(tab: .songs)
        #expect(model.hasMoreSongs)
        await model.loadMoreSongs()
        #expect(offsets == [0, 100])
        #expect(model.songs.map(\.id) == Array(1...102))
        #expect(!model.hasMoreSongs)
        await model.loadMoreSongs()
        #expect(offsets == [0, 100])
        await model.load(tab: .all)
        await model.load(tab: .songs)
        #expect(model.songs.count == 102)
        #expect(!model.hasMoreSongs)
    }

    @Test func oldPageCannotAppendAfterQueryChanges() async throws {
        var pending: CheckedContinuation<SearchPage, Error>?
        let first = try page(Array(1...100))
        let fresh = try page([999])
        let model = fixture("old") { query, _, _, offset in
            if query == "new" { return fresh }
            if offset == 0 { return first }
            return try await withCheckedThrowingContinuation { pending = $0 }
        }
        model.tab = .songs
        await model.load(tab: .songs)
        let next = Task { await model.loadMoreSongs() }
        try await waitForRequest { pending != nil }
        #expect(model.isLoadingMoreSongs)
        model.setQuery("new")
        await model.load(tab: .songs)
        pending?.resume(returning: try page([101]))
        await next.value
        #expect(model.songs.map(\.id) == [999])
        #expect(!model.isLoadingMoreSongs)
    }

    @Test func failedPagePreservesSongsAndRetriesSameOffset() async throws {
        let first = try page(Array(1...100))
        let last = try page([101])
        var pageAttempts = 0
        let model = fixture("song") { _, _, _, offset in
            if offset == 0 { return first }
            #expect(offset == 100)
            pageAttempts += 1
            if pageAttempts == 1 { throw URLError(.notConnectedToInternet) }
            return last
        }
        model.tab = .songs
        await model.load(tab: .songs)
        await model.loadMoreSongs()
        #expect(model.songs.count == 100)
        #expect(model.songPageError != nil)
        #expect(!model.isLoadingMoreSongs)
        await model.loadMoreSongs()
        #expect(model.songs.count == 101)
        #expect(model.songPageError == nil)
    }

    private func cardPage(_ ids: [Int], total: Int) throws -> SearchPage {
        let entries = ids.map { ["id": $0, "name": "card"] as [String: Any] }
        return try JSONDecoder().decode(SearchPage.self,
            from: JSONSerialization.data(withJSONObject: [
                "artists": entries, "albums": entries, "playlists": entries,
                "artistCount": total, "albumCount": total, "playlistCount": total
            ]))
    }

    @Test func allSearchCardShelvesContinueAndCacheTheirPages() async throws {
        let first = try cardPage(Array(1...10), total: 12)
        let last = try cardPage([10, 11, 12], total: 12)
        var nextOffsets: [Int] = []
        let model = fixture("cards") { _, _, _, offset in
            if offset > 0 { nextOffsets.append(offset) }
            return offset == 0 ? first : last
        }
        await model.load(tab: .all)
        for kind in [SearchViewModel.Tab.artists, .albums, .playlists] {
            #expect(model.horizontalLoading(for: kind).hasMore)
            await model.loadMoreCards(kind)
            #expect(!model.horizontalLoading(for: kind).hasMore)
        }
        #expect(nextOffsets == [10, 10, 10])
        #expect(model.artists.map(\.id) == Array(1...12))
        #expect(model.albums.map(\.id) == Array(1...12))
        #expect(model.playlists.map(\.id) == Array(1...12))
        await model.load(tab: .artists)
        await model.load(tab: .all)
        #expect(model.albums.count == 12)
        #expect(!model.horizontalLoading(for: .albums).hasMore)
    }

    @Test func oldCardPageCannotAppendAfterQueryChanges() async throws {
        let first = try cardPage(Array(1...10), total: 20)
        let fresh = try cardPage([999], total: 1)
        var pending: CheckedContinuation<SearchPage, Error>?
        let model = fixture("old") { query, _, _, offset in
            if query == "new" { return fresh }
            if offset == 0 { return first }
            return try await withCheckedThrowingContinuation { pending = $0 }
        }
        await model.load(tab: .all)
        let request = Task { await model.loadMoreCards(.albums) }
        try await waitForRequest { pending != nil }
        #expect(model.horizontalLoading(for: .albums).isLoading)
        model.setQuery("new")
        await model.load(tab: .all)
        pending?.resume(returning: try cardPage([11], total: 20))
        await request.value
        #expect(model.albums.map(\.id) == [999])
        #expect(!model.horizontalLoading(for: .albums).isLoading)
    }

}
