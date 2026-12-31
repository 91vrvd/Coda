import Foundation
import Testing
@testable import CodaCore

@Suite("Cross-Platform Music Social Module Tests")
struct SocialModuleTests {

    @Test("Link parser recognizes NetEase, QQ, KuGou, KuWo, Migu, Qishui URLs and UIDs")
    func linkParserRecognition() {
        let ne1 = SocialLinkParser.parse("分享周杰伦的主页 https://music.163.com/#/user/home?id=32953014")
        #expect(ne1?.platform == .netease)
        #expect(ne1?.uid == "32953014")
        #expect(ne1?.isShortLink == false)

        let neShort = SocialLinkParser.parse("https://163cn.tv/abc123")
        #expect(neShort?.platform == .netease)
        #expect(neShort?.isShortLink == true)

        let qq1 = SocialLinkParser.parse("https://y.qq.com/n/ryqq/profile?uin=oKEA7i4kowv57n**")
        #expect(qq1?.platform == .qq)
        #expect(qq1?.uid == "oKEA7i4kowv57n**")

        let qqUID = SocialLinkParser.parse("oKEA7i4kowv57n**")
        #expect(qqUID?.platform == .qq)
        #expect(qqUID?.uid == "oKEA7i4kowv57n**")

        let kg = SocialLinkParser.parse("https://www.kugou.com/singer/3520.html")
        #expect(kg?.platform == .kugou)
        #expect(kg?.uid == "author:3520")

        let kw = SocialLinkParser.parse("https://www.kuwo.cn/singer_detail/336")
        #expect(kw?.platform == .kuwo)
        #expect(kw?.uid == "artist:336")

        let mg = SocialLinkParser.parse("https://music.migu.cn/v3/music/artist/112")
        #expect(mg?.platform == .migu)
        #expect(mg?.uid == "112")

        let qs = SocialLinkParser.parse("https://qishui.douyin.com/s/iAbCdE/")
        #expect(qs?.platform == .qishui)
        #expect(qs?.isShortLink == true)

        let rawUID = SocialLinkParser.parse("uid:9003")
        #expect(rawUID?.platform == .netease)
        #expect(rawUID?.uid == "9003")
    }

    @Test("Allow-listed host validation blocks SSRF redirects")
    func hostAllowList() {
        #expect(SocialLinkParser.isAllowedHost("music.163.com") == true)
        #expect(SocialLinkParser.isAllowedHost("u.y.qq.com") == true)
        #expect(SocialLinkParser.isAllowedHost("complexsearch.kugou.com") == true)
        #expect(SocialLinkParser.isAllowedHost("qishui.douyin.com") == true)
        #expect(SocialLinkParser.isAllowedHost("evil.example.com") == false)
        #expect(SocialLinkParser.isAllowedHost("127.0.0.1") == false)
    }

    @Test("Composite IDs never merge same-name users across platforms")
    func noCrossPlatformMerge() {
        let u1 = SocialUser(platform: .netease, uid: "123", nickname: "周杰伦")
        let u2 = SocialUser(platform: .qq, uid: "123", nickname: "周杰伦")
        let u3 = SocialUser(platform: .kugou, uid: "123", nickname: "周杰伦")
        let ids = Set([u1.id, u2.id, u3.id])
        #expect(ids.count == 3)
        #expect(u1.id == "netease:123")
        #expect(u2.id == "qq:123")
        #expect(u3.id == "kugou:123")
    }

    @Test("NetEase user and event JSON parsing handles song shares & reposts")
    func neteaseParsing() {
        let userDict: [String: Any] = [
            "userId": 32953014,
            "nickname": "周杰伦-",
            "avatarUrl": "http://p1.music.126.net/test.jpg",
            "signature": "哎哟不错哦",
            "followeds": 12000,
            "follows": 5,
        ]
        let user = NeteaseSocialAdapter.parseUser(userDict)
        #expect(user?.id == "netease:32953014")
        #expect(user?.avatarURL?.hasPrefix("https://") == true)
        #expect(user?.followerCount == 12000)

        let eventDict: [String: Any] = [
            "id": 999888,
            "type": 18,
            "eventTime": 1_740_926_026_494,
            "user": userDict,
            "json": #"{"msg":"推荐好歌","song":{"id":1482106409,"name":"Cold","artists":[{"name":"Chris Stapleton"}],"album":{"id":1,"name":"Cold","picUrl":"http://p3.music.126.net/c.jpg"},"duration":309854}}"#,
            "info": ["threadId": "A_EV_2_999888_32953014", "likedCount": 12, "commentCount": 3, "shareCount": 1],
        ]
        let post = NeteaseSocialAdapter.parseEvent(eventDict, depth: 0)
        #expect(post?.kind == .song)
        #expect(post?.track?.title == "Cold")
        #expect(post?.commentCount == 3)
        #expect(post?.canViewComments == true)
    }

    @Test("QQ Music search user and MomentTab feed parsing works")
    func qqParsing() {
        let userDict: [String: Any] = [
            "encrypt_uin": "oKEA7i4kowv57n**",
            "title": "<em>周杰伦</em>",
            "pic": "http://y.gtimg.cn/test.jpg",
            "fans_num": 22250,
            "diss_num": 22,
            "identify_title": "歌单达人",
        ]
        let user = QQMusicSocialAdapter.parseSearchUser(userDict)
        #expect(user?.id == "qq:oKEA7i4kowv57n**")
        #expect(user?.nickname == "周杰伦")
        #expect(user?.avatarURL?.hasPrefix("https://") == true)

        let feedDict: [String: Any] = [
            "id": 58394913,
            "v_cell": [
                ["cell_type": 10, "creator": ["encrypt_uin": "owSFoivANKnioz**", "nick": "QQ音乐官方歌单", "avatar": "http://y.gtimg.cn/a.png", "time": 1718544971]],
                ["cell_type": 20, "text": ["content2": "节日快乐~"]],
                ["cell_type": 120, "playlist": ["mid": "9247767461", "title": "父爱如歌", "cover": "http://qpic.y.qq.com/c.jpg", "author": "音乐能量站"]],
                ["cell_type": 60, "stat": ["fav_cnt": 28, "comment_cnt": 2]],
            ],
        ]
        let post = QQMusicSocialAdapter.parseFeed(feedDict, fallbackEUIN: "owSFoivANKnioz**")
        #expect(post?.kind == .playlist)
        #expect(post?.playlist?.playlistID == "9247767461")
        #expect(post?.likeCount == 28)
        #expect(post?.commentCount == 2)
    }

    @Test("KuWo single-quoted JSON normalizer handles embedded quotes")
    func kuwoJsonNormalizer() {
        let raw = "{'HIT':'1','abslist':[{'name':'It\\'s OK','id':'123'}]}"
        let fixed = SocialHTTPClient.normalizeSingleQuotedJSON(raw)
        let data = fixed.data(using: .utf8)!
        let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(parsed?["HIT"] as? String == "1")
    }

    @Test("FollowStore persists, filters, tracks unread updates, and marks read")
    @MainActor
    func followStoreLifecycle() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("coda-social-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = SocialFollowStore(fileURL: tmp)

        let u1 = SocialUser(platform: .netease, uid: "1", nickname: "网易云音乐", bio: "官方")
        let u2 = SocialUser(platform: .qq, uid: "owSF**", nickname: "QQ音乐官方歌单", bio: "歌单")
        store.follow(u1)
        store.follow(u2)
        #expect(store.follows.count == 2)
        #expect(store.filteredFollows(platform: .netease).count == 1)
        #expect(store.filteredFollows(query: "官方").count == 2)

        store.updateLatestEventTimestamp(userID: u1.id, latestTimeMS: 1000)
        #expect(store.totalUnreadCount == 0) // Initial baseline seen
        store.updateLatestEventTimestamp(userID: u1.id, latestTimeMS: 2000)
        #expect(store.totalUnreadCount == 1)
        store.markUserRead(id: u1.id)
        #expect(store.totalUnreadCount == 0)

        // Reload from disk verifies persistence
        let reloaded = SocialFollowStore(fileURL: tmp)
        #expect(reloaded.follows.count == 2)
    }

    @Test("TTL cache expires entries properly")
    func cacheTTL() async {
        let cache = SocialResponseCache()
        await cache.set("k1", value: "hello", ttl: 0.05)
        #expect(await cache.get("k1", as: String.self) == "hello")
        try? await Task.sleep(nanoseconds: 80_000_000)
        #expect(await cache.get("k1", as: String.self) == nil)
    }

    @Test("SyncedSocialFollow preserves distinct platform identities")
    func syncedSocialFollowIdentity() {
        let f1 = SyncedSocialFollow(record: SocialFollowRecord(user: SocialUser(platform: .netease, uid: "42", nickname: "A")))
        let f2 = SyncedSocialFollow(record: SocialFollowRecord(user: SocialUser(platform: .qq, uid: "42", nickname: "A")))
        #expect(f1.id != f2.id)
        #expect(f1.contentDigest != f2.contentDigest)
    }
}
