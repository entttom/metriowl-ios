@testable import Core
import Foundation
import Testing

@Suite struct APIClientTests {
    let base = URL(string: "https://app.example.com")!

    func client(_ transport: ScriptedTransport, sleeper: RecordingSleeper = RecordingSleeper(), tokens: (any AccessTokenProvider)? = FixedTokens()) -> APIClient {
        APIClient(baseURL: base, transport: transport, tokens: tokens, sleeper: sleeper, language: { "de" })
    }

    @Test func sendsTokenLanguageAndPath() async throws {
        let transport = ScriptedTransport { _, _ in (200, [:], ScriptedTransport.json(#"{"data":{"x":1}}"#)) }
        struct X: Decodable { let x: Int }
        let value: X = try await client(transport).data(APIRequest(.reviewsReviewGet, path: ["id": "r 1"]))
        #expect(value.x == 1)
        let request = try #require(transport.sent.first)
        #expect(request.url?.absoluteString == "https://app.example.com/api/v1/reviews/r%201")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer at-1")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "de")
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == nil)
    }

    @Test func writesCarryAnIdempotencyKeyThatRetriesReuse() async throws {
        let transport = ScriptedTransport { _, index in
            index == 0 ? (429, ["Retry-After": "2"], Data()) : (200, [:], ScriptedTransport.json(#"{"data":{}}"#))
        }
        let sleeper = RecordingSleeper()
        try await client(transport, sleeper: sleeper).perform(APIRequest(.reviewsReviewClaim, path: ["id": "1"], body: Data("{}".utf8)))
        #expect(transport.count == 2)
        let keys = transport.sent.map { $0.value(forHTTPHeaderField: "Idempotency-Key") }
        #expect(keys[0] != nil)
        #expect(keys[0] == keys[1])
        #expect(sleeper.recorded == [2])
        #expect(transport.sent[0].value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    @Test func gives429UpAfterThreeWaits() async {
        let transport = ScriptedTransport { _, _ in (429, ["Retry-After": "1"], ScriptedTransport.json(#"{"error":"rate_limited"}"#)) }
        let sleeper = RecordingSleeper()
        await #expect(throws: APIError.rateLimited) {
            try await client(transport, sleeper: sleeper).perform(APIRequest(.homeSummaryGet))
        }
        #expect(sleeper.recorded.count == 3)
        #expect(transport.count == 4)
    }

    @Test func doesNotWaitForLongRetryAfter() async {
        let transport = ScriptedTransport { _, _ in (429, ["Retry-After": "600"], Data()) }
        await #expect(throws: APIError.rateLimited) {
            try await client(transport).perform(APIRequest(.homeSummaryGet))
        }
        #expect(transport.count == 1)
    }

    @Test func refreshesOnceAfter401() async throws {
        let transport = ScriptedTransport { request, _ in
            request.value(forHTTPHeaderField: "Authorization") == "Bearer at-2"
                ? (200, [:], ScriptedTransport.json(#"{"data":{}}"#)) : (401, [:], ScriptedTransport.json(#"{"error":"unauthorized"}"#))
        }
        try await client(transport).perform(APIRequest(.homeSummaryGet))
        #expect(transport.count == 2)
    }

    @Test func second401EndsTheSession() async {
        let transport = ScriptedTransport { _, _ in (401, [:], ScriptedTransport.json(#"{"error":"unauthorized"}"#)) }
        await #expect(throws: APIError.sessionEnded) {
            try await client(transport).perform(APIRequest(.homeSummaryGet))
        }
        #expect(transport.count == 2)
    }

    @Test(arguments: [
        (403, #"{"error":"forbidden","detail":"Nur Admins."}"#, APIError.forbidden(code: "forbidden", detail: "Nur Admins.")),
        (404, #"{"error":"not_found"}"#, APIError.notFound),
        (409, #"{"error":"idempotency_conflict","detail":"x"}"#, APIError.conflict(code: "idempotency_conflict", detail: "x")),
        (422, #"{"error":"validation_failed","fields":{"status":"must be one of no_reply, ignored"},"detail":"Die Eingabe ist ungültig."}"#,
         APIError.rejected(code: "validation_failed", detail: "Die Eingabe ist ungültig.", fields: ["status": ["must be one of no_reply, ignored"]])),
        (500, "oops", APIError.server(status: 500)),
    ])
    func mapsStatuses(status: Int, body: String, expected: APIError) async {
        let transport = ScriptedTransport { _, _ in (status, [:], Data(body.utf8)) }
        await #expect(throws: expected) {
            try await client(transport).perform(APIRequest(.homeSummaryGet))
        }
    }

    @Test func retriesOnceAfterTimeout() async throws {
        let transport = ScriptedTransport { _, index in
            if index == 0 { throw URLError(.timedOut) }
            return (200, [:], ScriptedTransport.json(#"{"data":{}}"#))
        }
        try await client(transport).perform(APIRequest(.homeSummaryGet))
        #expect(transport.count == 2)
    }

    @Test func secondTimeoutIsUnreachable() async {
        let transport = ScriptedTransport { _, _ in throw URLError(.timedOut) }
        await #expect(throws: APIError.unreachable) {
            try await client(transport).perform(APIRequest(.homeSummaryGet))
        }
    }

    @Test func offlineAndCertificate() async {
        await #expect(throws: APIError.offline) {
            try await client(ScriptedTransport { _, _ in throw URLError(.notConnectedToInternet) }).perform(APIRequest(.homeSummaryGet))
        }
        await #expect(throws: APIError.certificate) {
            try await client(ScriptedTransport { _, _ in throw URLError(.serverCertificateUntrusted) }).perform(APIRequest(.homeSummaryGet))
        }
    }

    @Test func messagesNeverShowCodes() {
        let errors: [APIError] = [.offline, .unreachable, .certificate, .sessionEnded, .notFound, .rateLimited, .server(status: 502),
                                  .invalidResponse, .forbidden(code: "forbidden", detail: nil)]
        for error in errors {
            #expect(!error.message.contains("502"))
            #expect(!error.message.isEmpty)
        }
        #expect(APIError.rejected(code: "x", detail: "Grund", fields: [:]).message == "Grund")
    }

    @Test func pageDecodesCursor() async throws {
        let transport = ScriptedTransport { _, _ in (200, [:], ScriptedTransport.json(#"{"data":[{"id":"a"}],"nextCursor":"c2"}"#)) }
        struct Row: Decodable, Sendable { let id: String }
        let page: Page<Row> = try await client(transport).page(APIRequest(.reviewsQueueList, query: ["limit": "1", "cursor": nil]))
        #expect(page.data.map(\.id) == ["a"])
        #expect(page.nextCursor == "c2")
        #expect(transport.sent.first?.url?.query == "limit=1")
    }

    @Test func parsesServerTimestamps() {
        #expect(JSONCoding.parseDate("2026-12-15T08:34:44.628998Z") != nil)
        #expect(JSONCoding.parseDate("2026-12-15T08:34:44Z") != nil)
        #expect(JSONCoding.parseDate("2026-11-17T15:20:41.000000Z") != nil)
        #expect(JSONCoding.parseDate("yesterday") == nil)
    }

    @Test func everyListedOperationHasAPath() throws {
        let listed = String(decoding: try Repo.data("Contract/operations.txt"), as: UTF8.self)
            .components(separatedBy: "\n").map { $0.components(separatedBy: "#")[0].trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        #expect(Set(listed) == Set(Operation.allCases.map(\.rawValue)))
        for operation in Operation.allCases { #expect(operation.path.hasPrefix("/v1/")) }
    }
}
