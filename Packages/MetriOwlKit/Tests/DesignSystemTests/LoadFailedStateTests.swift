import Core
import Strings
import Testing

@testable import DesignSystem

/// Spec mobile/app-experience, "Fehler und Leerzustände": the heading tells the device from the instance.
struct LoadFailedStateTests {
    @Test func offlineIsTheDevice() {
        #expect(LoadFailedState.heading(for: .offline, title: "Couldn't load reviews") == L("No connection"))
    }

    @Test func unreachableIsTheInstance() {
        #expect(LoadFailedState.heading(for: .unreachable, title: "Couldn't load reviews") == L("Instance not reachable"))
        #expect(LoadFailedState.heading(for: nil, title: "Couldn't load reviews") == L("Instance not reachable"))
    }

    @Test func otherCausesNameWhatFailed() {
        #expect(LoadFailedState.heading(for: .server(status: 500), title: "Couldn't load reviews") == "Couldn't load reviews")
        // The sentence never carries the status code.
        #expect(!APIError.server(status: 500).message.contains("500"))
    }
}
