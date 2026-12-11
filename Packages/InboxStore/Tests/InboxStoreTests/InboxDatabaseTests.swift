import GRDB
import Testing
@testable import InboxStore

@Suite struct InboxDatabaseTests {
    @Test func opensInMemory() throws {
        let queue = try InboxDatabase.inMemory()
        let answer = try queue.read { try Int.fetchOne($0, sql: "SELECT 1") }
        #expect(answer == 1)
    }
}
