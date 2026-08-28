import Combine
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
        let testDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KearsMockSelfTests-\(UUID().uuidString)", isDirectory: true)
        let persistenceURL = testDirectory.appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: testDirectory) }

        do {
            let store = KearsMockLabStore(
                modems: MockModem.presets(simulatedLatencyNanoseconds: 0),
                persistenceURL: persistenceURL
            )
            try expect(store.lines.count == 3, "expected three registered lines")
            try expect(
                store.lines.map(\.displayName) == ["BeeSIM", "中国联通", "中国电信"],
                "preset line order or names changed"
            )
            try expect(store.selectedLine.family == .qdc507, "BeeSIM was not selected")
            try expect(store.selectedProfiles.count == 3, "BeeSIM profiles were not seeded")

            let georgia = store.selectedProfiles[1]
            await store.activateProfile(georgia.id)
            try expect(store.selectedActiveProfileID == georgia.id, "profile switch failed")
            try expect(store.selectedLine.carrier == "Magticom", "profile carrier did not update")

            let messageCount = store.messages.count
            await store.sendMessage(to: "10010", body: "mock test")
            try expect(store.messages.count == messageCount + 1, "mock SMS event was not recorded")

            await store.dial("10086")
            try expect(store.activeCall?.call.number == "10086", "mock call did not start")
            await store.hangUp()
            try expect(store.activeCall == nil, "mock call did not end")
            try expect(store.recordings.count == 1, "mock recording metadata was not created")

            store.setFailureScenario(.noSignal)
            let noSignalMessageCount = store.messages.count
            await store.sendMessage(to: "10010", body: "must fail")
            try expect(store.messages.count == noSignalMessageCount, "no-signal SMS unexpectedly succeeded")
            try expect(store.activityMessage.contains("没有蜂窝信号"), "no-signal failure was not surfaced")

            store.setFailureScenario(.smsFailure)
            await store.sendMessage(to: "10010", body: "must also fail")
            try expect(store.messages.count == noSignalMessageCount, "simulated SMS failure unexpectedly succeeded")

            store.setFailureScenario(.callDrop)
            store.automaticallyRecordCalls = true
            let recordingCount = store.recordings.count
            await store.dial("10000")
            try expect(store.activeCall == nil, "call-drop scenario left an active call")
            try expect(store.recordings.count == recordingCount + 1, "dropped call was not finalized")
            try expect(store.calls.first?.endedUnexpectedly == true, "dropped call was not marked unexpected")

            store.setFailureScenario(.profileFailure)
            let activeProfileBeforeFailure = store.selectedActiveProfileID
            await store.activateProfile(store.selectedProfiles[2].id)
            try expect(
                store.selectedActiveProfileID == activeProfileBeforeFailure,
                "failed profile switch changed the active profile"
            )

            store.setFailureScenario(.offline)
            try expect(store.selectedLine.state == .offline, "offline scenario did not disconnect line")
            await store.reconnectSelectedLine()
            try expect(
                store.selectedLine.state == .ready && store.selectedFailureScenario == .none,
                "mock reconnect did not restore normal state"
            )

            store.setFailureScenario(.simAbsent)
            let missingSIMMessageCount = store.messages.count
            await store.sendMessage(to: "10010", body: "missing SIM")
            try expect(store.messages.count == missingSIMMessageCount, "missing-SIM SMS succeeded")
            try expect(store.activityMessage.contains("没有检测到 SIM"), "missing SIM was not surfaced")

            store.selectLine(store.lines[2].id)
            store.automaticallyRecordCalls = false
            store.setFailureScenario(.pinLocked)
            store.simulateIncomingMessage()
            try expect(FileManager.default.fileExists(atPath: persistenceURL.path), "state was not persisted")

            let restoredStore = KearsMockLabStore(
                modems: MockModem.presets(simulatedLatencyNanoseconds: 0),
                persistenceURL: persistenceURL
            )
            try expect(restoredStore.selectedLineID == store.selectedLineID, "selected line was not restored")
            try expect(!restoredStore.automaticallyRecordCalls, "recording setting was not restored")
            try expect(restoredStore.messages == store.messages, "messages were not restored")
            try expect(restoredStore.calls == store.calls, "calls were not restored")
            try expect(restoredStore.recordings == store.recordings, "recordings were not restored")
            try expect(restoredStore.selectedFailureScenario == .pinLocked, "failure state was not restored")

            let removedID = restoredStore.lines[1].id
            let removedAdapter = restoredStore.registry.unregister(id: removedID)
            try expect(removedAdapter != nil, "registry did not remove adapter")
            try expect(restoredStore.lines.count == 2, "registry removal did not update lines")
            if let removedAdapter {
                restoredStore.registry.register(removedAdapter)
            }
            try expect(restoredStore.lines.count == 3, "registry did not re-register adapter")

            print("KEARS Mock self-tests passed (events, registry, failures, persistence)")
        } catch {
            FileHandle.standardError.write(Data("KEARS Mock self-test failed: \(error)\n".utf8))
            Darwin.exit(1)
        }
    }
}
