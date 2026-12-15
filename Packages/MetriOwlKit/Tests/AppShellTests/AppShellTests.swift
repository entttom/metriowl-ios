@testable import AppShell
import Testing

@Suite struct AppShellTests {
    @Test func areasInOrder() {
        #expect(AppTab.allCases == [.today, .reviews, .support, .numbers, .search])
    }
}
