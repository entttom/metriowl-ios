@testable import Core
import Foundation
import OSLog
import Testing

/// Spec mobile/app-connection, "Schutz der Daten auf dem Gerät", scenario "Diagnoseprotokoll" (task 5.8): the log of
/// the app holds no content, no credentials and no instance address. The test drives the paths that log (errors,
/// undecodable answers, refresh) with content in every answer and reads back what this process logged.
@Suite struct LogPrivacyTests {
    static let host = "secret-instance.example.com"
    static let content = "Der Kunde schreibt etwas Vertrauliches"

    @Test func logHoldsNoContentNoCredentialsNoAddress() async throws {
        let since = Date().addingTimeInterval(-1)
        let client = APIClient(
            baseURL: URL(string: "https://\(Self.host)")!,
            transport: ScriptedTransport { request, index in
                switch request.url?.path ?? "" {
                case let path where path.contains("/reviews/"):
                    // An answer the app cannot decode, carrying review text.
                    return (200, [:], ScriptedTransport.json(#"{"data":{"body":"\#(Self.content)"}}"#))
                default:
                    return index % 2 == 0
                        ? (404, [:], ScriptedTransport.json(#"{"error":"not_found","detail":"\#(Self.content)"}"#))
                        : (403, [:], ScriptedTransport.json(#"{"error":"forbidden","detail":"\#(Self.content)"}"#))
                }
            }, tokens: FixedTokens(), sleeper: RecordingSleeper(), language: { "de" })
        struct Strict: Decodable { let number: Int }
        _ = try? await client.data(APIRequest(.reviewsReviewGet, path: ["id": "1"])) as Strict
        try? await client.perform(APIRequest(.homeSummaryGet))
        try? await client.perform(APIRequest(.supportConversationsList))

        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let entries = try store.getEntries(at: store.position(date: since))
            .compactMap { $0 as? OSLogEntryLog }
            .filter { $0.subsystem == AppLog.subsystem }
            .map(\.composedMessage)
        #expect(!entries.isEmpty, "the paths above log something, or the test proves nothing")
        for message in entries {
            #expect(!message.contains(Self.host), "\(message)")
            #expect(!message.contains("Vertrauliches"), "\(message)")
            #expect(!message.contains("at-1"), "\(message)")
            #expect(!message.contains("Bearer"), "\(message)")
        }
    }
}
