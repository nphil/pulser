import GRDB

public enum InboxDatabase {
    /// An empty in-memory database, for tests.
    public static func inMemory() throws -> DatabaseQueue {
        try DatabaseQueue()
    }
}
