import Foundation

/// A contiguous A–Z bucket inside a sorted song list, mapping each initial letter
/// to the first row ID that `ScrollViewProxy.scrollTo` should target.
struct AlphabetSection: Equatable, Identifiable {
    let letter: String
    let firstRowID: String
    let count: Int
    var id: String { letter }
}

/// Precomputed A–Z index metadata shared by `SongCollectionSplitPage` and sorted song lists.
struct AlphabetIndexData: Equatable {
    static let minimumTrackCount = 6

    let sections: [AlphabetSection]
    let totalCount: Int
    /// `true` when the list is currently in a non-alphabetical order (e.g. added-time / default)
    /// so tapping or scrubbing a letter can automatically switch to song-name sorting before jumping.
    let requiresAlphabetSort: Bool

    init(sections: [AlphabetSection], totalCount: Int, requiresAlphabetSort: Bool = false) {
        self.sections = sections
        self.totalCount = totalCount
        self.requiresAlphabetSort = requiresAlphabetSort
    }

    var letters: [String] { sections.map(\.letter) }
    var isEnabled: Bool { totalCount >= Self.minimumTrackCount && sections.count >= 2 }

    func scrollTarget(for letter: String) -> String? {
        sections.first { $0.letter == letter }?.firstRowID
    }

    /// Builds an A–Z index in canonical `A…Z, #` bucket order from any track list,
    /// mapping each initial letter to the first matching row ID in `tracks`.
    static func fromTracks(
        _ tracks: [Track],
        filter: String = "",
        rowIDs: [String]? = nil,
        keyExtractor: (Track) -> String = \.name,
        requiresAlphabetSort: Bool = false
    ) -> AlphabetIndexData? {
        guard filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              tracks.count >= Self.minimumTrackCount else {
            return nil
        }
        var firstRowByLetter: [String: String] = [:]
        var countByLetter: [String: Int] = [:]
        for (idx, track) in tracks.enumerated() {
            let letter = AlphabetIndex.initial(for: keyExtractor(track))
            let rowID = (rowIDs != nil && rowIDs!.indices.contains(idx)) ? rowIDs![idx] : String(track.id)
            if firstRowByLetter[letter] == nil {
                firstRowByLetter[letter] = rowID
            }
            countByLetter[letter, default: 0] += 1
        }
        let sortedLetters = firstRowByLetter.keys.sorted {
            AlphabetIndex.bucketOrder($0) < AlphabetIndex.bucketOrder($1)
        }
        let sections = sortedLetters.compactMap { letter -> AlphabetSection? in
            guard let rowID = firstRowByLetter[letter], let count = countByLetter[letter] else { return nil }
            return AlphabetSection(letter: letter, firstRowID: rowID, count: count)
        }
        let data = AlphabetIndexData(
            sections: sections,
            totalCount: tracks.count,
            requiresAlphabetSort: requiresAlphabetSort
        )
        return data.isEnabled ? data : nil
    }
}

/// Fast, cached Pinyin/Latin A–Z initial extraction for song list grouping.
enum AlphabetIndex {
    private static let lock = NSLock()
    private static var cjkCache: [Character: String] = [:]

    static func initial(for raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "#" }
        if let scalar = first.unicodeScalars.first {
            let v = scalar.value
            if (0x41...0x5A).contains(v) { return String(first) }
            if (0x61...0x7A).contains(v) { return String(first).uppercased() }
            if (0x30...0x39).contains(v) { return "#" }
        }
        let folded = String(first)
            .folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: .current)
        if let ascii = folded.unicodeScalars.first, (0x41...0x5A).contains(ascii.value) || (0x61...0x7A).contains(ascii.value) {
            return String(ascii).uppercased()
        }
        lock.lock()
        if let cached = cjkCache[first] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let mutable = NSMutableString(string: String(first)) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let latin = (mutable as String).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let resolved: String
        if let scalar = latin.unicodeScalars.first, (0x41...0x5A).contains(scalar.value) {
            resolved = String(Character(scalar))
        } else {
            resolved = "#"
        }
        lock.lock()
        if cjkCache.count < 8192 {
            cjkCache[first] = resolved
        }
        lock.unlock()
        return resolved
    }

    static func bucketOrder(_ letter: String) -> Int {
        guard letter != "#", let scalar = letter.unicodeScalars.first,
              (0x41...0x5A).contains(scalar.value) else {
            return 26
        }
        return Int(scalar.value - 0x41)
    }
}

enum PlaylistTrackSort: String, CaseIterable {
    case addedNewestFirst = "添加时间（由新到旧）"
    case addedOldestFirst = "添加时间（由旧到新）"
    case songName = "歌曲名"
    case albumName = "专辑名"
    case artistName = "歌手名"

    var supportsAlphabetIndex: Bool {
        switch self {
        case .songName, .albumName, .artistName: return true
        case .addedNewestFirst, .addedOldestFirst: return false
        }
    }

    private func sortKey(for track: Track) -> String {
        switch self {
        case .songName: return track.name
        case .albumName: return track.album.name
        case .artistName: return track.artistNames
        case .addedNewestFirst, .addedOldestFirst: return ""
        }
    }

    func sorted(_ tracks: [Track]) -> [Track] {
        switch self {
        case .addedNewestFirst: return tracks
        case .addedOldestFirst: return Array(tracks.reversed())
        case .songName, .albumName, .artistName: break
        }
        let entries = tracks.enumerated().map { idx, track -> (index: Int, track: Track, key: String, bucket: Int) in
            let key = sortKey(for: track)
            let letter = AlphabetIndex.initial(for: key)
            return (idx, track, key, AlphabetIndex.bucketOrder(letter))
        }
        return entries.sorted { lhs, rhs in
            if lhs.bucket != rhs.bucket { return lhs.bucket < rhs.bucket }
            let comparison = lhs.key.localizedStandardCompare(rhs.key)
            return comparison == .orderedSame ? lhs.index < rhs.index : comparison == .orderedAscending
        }.map(\.track)
    }

    func alphabetIndexData(for sortedTracks: [Track], filter: String = "", rowIDs: [String]? = nil) -> AlphabetIndexData? {
        guard filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              sortedTracks.count >= AlphabetIndexData.minimumTrackCount else {
            return nil
        }
        guard supportsAlphabetIndex else {
            return AlphabetIndexData.fromTracks(
                sortedTracks,
                filter: filter,
                rowIDs: rowIDs,
                keyExtractor: \.name,
                requiresAlphabetSort: true
            )
        }
        var sections: [AlphabetSection] = []
        var currentLetter: String?
        var currentFirstRowID = ""
        var currentCount = 0

        for (idx, track) in sortedTracks.enumerated() {
            let letter = AlphabetIndex.initial(for: sortKey(for: track))
            let rowID = (rowIDs != nil && rowIDs!.indices.contains(idx)) ? rowIDs![idx] : String(track.id)
            if letter == currentLetter {
                currentCount += 1
            } else {
                if let prev = currentLetter {
                    sections.append(AlphabetSection(letter: prev, firstRowID: currentFirstRowID, count: currentCount))
                }
                currentLetter = letter
                currentFirstRowID = rowID
                currentCount = 1
            }
        }
        if let prev = currentLetter {
            sections.append(AlphabetSection(letter: prev, firstRowID: currentFirstRowID, count: currentCount))
        }
        let data = AlphabetIndexData(sections: sections, totalCount: sortedTracks.count, requiresAlphabetSort: false)
        return data.isEnabled ? data : nil
    }
}
