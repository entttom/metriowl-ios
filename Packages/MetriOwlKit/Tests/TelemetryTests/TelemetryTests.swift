import Core
import Foundation
import Synchronization
import Testing

@testable import Telemetry

/// Spec mobile/app-experience, "Nutzungsanalyse der App".
@Suite(.serialized)
struct TelemetryTests {
    final class Sent: Sendable {
        let names = Mutex<[String]>([])
        func send(_ name: String) { names.withLock { $0.append(name) } }
        var all: [String] { names.withLock { $0 } }
    }

    func defaults() -> UserDefaults {
        let name = "telemetry-tests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    let configuration = TelemetryConfiguration(appKey: "A-SH-1234567890", host: "https://maker.example.com")

    @Test func onByDefaultAndSendsOnlyTheEventName() {
        let sent = Sent()
        let telemetry = Telemetry(configuration: configuration, defaults: defaults(), send: { sent.send($0) })
        telemetry.track(.reviewAnswered)
        #expect(sent.all == ["review_answered"])
    }

    /// Scenario "Abschalten".
    @Test func switchedOffSendsNothing() {
        let sent = Sent()
        let store = defaults()
        TelemetrySettings.setEnabled(false, store)
        let telemetry = Telemetry(configuration: configuration, defaults: store, send: { sent.send($0) })
        telemetry.track(.reviewAnswered)
        telemetry.track(.supportReplySent)
        #expect(sent.all.isEmpty)
        TelemetrySettings.setEnabled(true, store)
        telemetry.track(.supportReplySent)
        #expect(sent.all == ["support_reply_sent"])
    }

    /// Scenario "Instanz des Teams": without the maker's instance nothing is sent, and only https counts.
    @Test func withoutTheMakersInstanceNothingIsSent() {
        let sent = Sent()
        let telemetry = Telemetry(configuration: nil, defaults: defaults(), send: { sent.send($0) })
        telemetry.track(.signedIn)
        #expect(sent.all.isEmpty)
        #expect(!telemetry.isAvailable)
        #expect(TelemetryConfiguration(appKey: "A-SH-1", host: "http://maker.example.com") == nil)
        #expect(TelemetryConfiguration(appKey: "", host: "https://maker.example.com") == nil)
        #expect(TelemetryConfiguration(appKey: nil, host: nil) == nil)
    }

    /// Scenario "Was gemeldet wird": event names are fixed words without content, app, person or instance.
    @Test func eventNamesCarryNoContent() {
        for event in UsageEvent.allCases {
            #expect(event.rawValue.allSatisfy { $0.isLowercase || $0 == "_" }, "\(event.rawValue)")
            #expect(!event.rawValue.contains("."))
        }
    }

    /// The areas record through `Usage`; the app connects the client.
    @Test func usageReachesTheConnectedClient() {
        let sent = Sent()
        let telemetry = Telemetry(configuration: configuration, defaults: defaults(), send: { sent.send($0) })
        telemetry.connect()
        Usage.record(.widgetPlaced)
        Usage.connect(nil)
        Usage.record(.helpOpened)
        #expect(sent.all == ["widget_placed"])
    }
}
