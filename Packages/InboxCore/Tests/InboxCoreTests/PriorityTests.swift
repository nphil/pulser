import Testing
@testable import InboxCore

@Suite struct PriorityTests {
    @Test func missingIsDefault() {
        #expect(Priority.normalised(nil) == 3)
    }

    @Test(arguments: [(0, 1), (1, 1), (4, 4), (5, 5), (9, 5), (-2, 1)])
    func clamps(raw: Int, expected: Int) {
        #expect(Priority.normalised(raw) == expected)
    }
}
