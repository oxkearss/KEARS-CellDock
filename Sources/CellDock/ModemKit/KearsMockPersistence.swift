import Foundation

struct KearsPersistedLineState: Codable, Equatable {
    let lineID: UUID
    var activeProfileID: UUID?
    var failureScenario: KearsMockFailureScenario
}

struct KearsMockPersistedState: Codable, Equatable {
    static let currentVersion = 1

    var version = Self.currentVersion
    var selectedLineID: UUID
    var messages: [KearsMockMessage]
    var calls: [KearsMockCallRecord]
    var recordings: [KearsMockRecording]
    var automaticallyRecordCalls: Bool
    var lines: [KearsPersistedLineState]
}

struct KearsMockPersistenceStore {
    let fileURL: URL

    static func defaultFileURL(fileManager: FileManager = .default) -> URL {
        let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.temporaryDirectory
        return applicationSupport
            .appendingPathComponent("KEARS CellDock", isDirectory: true)
            .appendingPathComponent("mock-lab-state.json")
    }

    func load() throws -> KearsMockPersistedState? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        let state = try decoder.decode(KearsMockPersistedState.self, from: data)
        guard state.version == KearsMockPersistedState.currentVersion else { return nil }
        return state
    }

    func save(_ state: KearsMockPersistedState) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: fileURL, options: .atomic)
    }

    func remove() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
