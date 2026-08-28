import Darwin
import Foundation

enum KearsMockSelfTestFailure: Error {
    case failed(String)
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw KearsMockSelfTestFailure.failed(message) }
}

@main
enum KearsMockSelfTests {
    @MainActor
    static func main() async {
        do {
            let store = KearsMockLabStore(
                modems: MockModem.presets(simulatedLatencyNanoseconds: 0)
            )
            try expect(store.modems.count == 3, "expected three preset lines")
            try expect(
                store.modems.map { $0.snapshot.displayName } == ["BeeSIM", "中国联通", "中国电信"],
                "preset line order or names changed"
            )
            try expect(store.selectedModem.snapshot.family == .qdc507, "BeeSIM was not selected")
            try expect(store.selectedModem.profiles.count == 3, "BeeSIM profiles were not seeded")

            let georgia = store.selectedModem.profiles[1]
            await store.activateProfile(georgia.id)
            try expect(store.selectedModem.activeProfileID == georgia.id, "profile switch failed")
            try expect(store.selectedModem.snapshot.carrier == "Magticom", "profile carrier did not update")

            let messageCount = store.messages.count
            await store.sendMessage(to: "10010", body: "mock test")
            try expect(store.messages.count == messageCount + 1, "mock SMS was not recorded")

            await store.dial("10086")
            try expect(store.activeCallModem?.activeCallNumber == "10086", "mock call did not start")
            await store.hangUp()
            try expect(store.activeCallModem == nil, "mock call did not end")
            try expect(store.recordings.count == 1, "mock recording metadata was not created")

            print("KEARS Mock self-tests passed")
        } catch {
            FileHandle.standardError.write(Data("KEARS Mock self-test failed: \(error)\n".utf8))
            Darwin.exit(1)
        }
    }
}
