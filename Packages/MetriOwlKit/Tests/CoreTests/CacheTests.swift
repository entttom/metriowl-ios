@testable import Core
import Foundation
import Testing

/// Task 4.4: cache per account, out of backups, deleted at sign-out, never amounts after financial access ends.
@Suite struct CacheTests {
    func cache() -> ResponseCache {
        ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "cache-\(UUID().uuidString)"))
    }

    func summary() throws -> HomeSummary {
        let data = try Repo.data("Contract/home-summary.example.json")
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let body = try JSONSerialization.data(withJSONObject: ["data": object["data"]!])
        return try JSONCoding.decoder.decode(DataEnvelope<HomeSummary>.self, from: body).data
    }

    @Test func decodesTheRecordedSummary() throws {
        let value = try summary()
        #expect(value.reviews?.open ?? 0 > 0)
        #expect(value.rating?.trend.count == 14)
        #expect(value.sales?.earnings?.currency == "EUR")
        #expect(value.hasAmounts)
    }

    @Test func storesPerAccountAndDeletesOnSignOut() throws {
        let cache = cache()
        let value = try summary()
        cache.write(value, account: "a1", key: "home")
        cache.write(value, account: "a2", key: "home")
        let read = try #require(cache.read(HomeSummary.self, account: "a1", key: "home")?.value)
        #expect(read.reviews == value.reviews)
        #expect(read.sales == value.sales)
        #expect(abs(read.generatedAt.timeIntervalSince(value.generatedAt)) < 0.001)
        #expect(cache.isExcludedFromBackup(account: "a1"))
        cache.deleteAccount("a1")
        #expect(cache.read(HomeSummary.self, account: "a1", key: "home") == nil)
        #expect(cache.read(HomeSummary.self, account: "a2", key: "home") != nil)
    }

    @Test func withoutAmountsRemovesEveryAmount() throws {
        let stripped = try summary().withoutAmounts()
        #expect(!stripped.hasAmounts)
        #expect(stripped.sales?.amountsWithheld == true)
        #expect(stripped.sales?.trend.isEmpty == false)
        let text = String(decoding: try JSONCoding.encoder.encode(stripped), as: UTF8.self)
        #expect(!text.contains("earnings"))
        #expect(!text.contains("EUR"))
    }
}
