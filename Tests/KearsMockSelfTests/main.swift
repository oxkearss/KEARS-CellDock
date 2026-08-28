import Combine
import Darwin
import Foundation

enum KearsMockSelfTestFailure: Error {
    case failed(String)
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw KearsMockSelfTestFailure.failed(message) }
}

@MainActor
private final class FakeEC20Transport: EC20TransportProtocol {
    var onUnsolicitedLine: ((String) -> Void)?
    private(set) var commands: [String] = []
    private(set) var sentMessages: [(number: String, body: String)] = []
    private(set) var isOpen = false

    func open() async throws { isOpen = true }
    func close() async { isOpen = false }

    func execute(_ command: String) async throws -> [String] {
        commands.append(command)
        switch command {
        case "AT": return ["OK"]
        case "AT+CPIN?": return ["+CPIN: READY", "OK"]
        case "AT+CSQ": return ["+CSQ: 19,99", "OK"]
        case "AT+COPS?": return ["+COPS: 0,0,\"China Unicom\",7", "OK"]
        case "AT+CNUM": return ["+CNUM: \"\",\"+8613000000002\",145", "OK"]
        case "AT+CLCC": return ["OK"]
        default: return ["OK"]
        }
    }

    func sendSMS(to number: String, body: String) async throws {
        sentMessages.append((number, body))
    }

    func emit(_ line: String) {
        onUnsolicitedLine?(line)
    }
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
            try expect(
                EC20ATParser.simState(from: ["+CPIN: SIM PIN", "OK"]) == .pinLocked,
                "EC20 SIM PIN response was not parsed"
            )
            try expect(
                EC20ATParser.signalBars(from: ["+CSQ:", "OK"]) == 0 &&
                    EC20ATParser.signalBars(from: ["+CSQ: 99,99", "OK"]) == 0 &&
                    EC20ATParser.signalBars(from: ["+CSQ: 19,99", "OK"]) == 4,
                "EC20 CSQ response was not mapped to signal bars"
            )
            try expect(
                EC20ATParser.operatorName(from: ["+COPS: 0,0,\"China Telecom\",7", "OK"]) ==
                    "China Telecom",
                "EC20 operator response was not parsed"
            )
            try expect(
                EC20ATParser.callSnapshot(from: [
                    "+CLCC: 1,1,4,0,0,\"10010\",129",
                    "OK"
                ]) == KearsCallSnapshot(phase: .incoming, number: "10010"),
                "EC20 incoming-call response was not parsed"
            )

            let ec20Transport = FakeEC20Transport()
            let ec20 = EC20Adapter(
                slot: 1,
                displayName: "中国联通",
                expectedCarrier: "China Unicom",
                transport: ec20Transport
            )
            await ec20.connect()
            try expect(ec20Transport.isOpen, "EC20 transport did not open")
            try expect(
                ec20.snapshot.state == .ready && ec20.snapshot.carrier == "China Unicom" &&
                    ec20.snapshot.phoneNumber == "+8613000000002" && ec20.simState == .ready &&
                    !ec20.snapshot.isMock,
                "EC20 adapter did not publish the queried hardware state"
            )
            try await ec20.sendSMS(to: "10010", body: "EC20 adapter test")
            try expect(ec20Transport.sentMessages.count == 1, "EC20 SMS was not delegated")
            try await ec20.dial("10086")
            try expect(
                ec20.callSnapshot == KearsCallSnapshot(phase: .dialing, number: "10086") &&
                    ec20Transport.commands.contains("ATD10086;"),
                "EC20 dial was not delegated"
            )
            await ec20.hangUp()
            try expect(ec20.callSnapshot == .idle, "EC20 hang-up did not clear the call")
            ec20Transport.emit("+CLIP: \"10000\",129")
            try expect(
                ec20.callSnapshot == KearsCallSnapshot(phase: .incoming, number: "10000"),
                "EC20 caller-ID URC was not handled"
            )
            await ec20.disconnect()
            try expect(!ec20Transport.isOpen && ec20.snapshot.state == .offline, "EC20 did not disconnect")

            let safeOfflineEC20 = EC20Adapter(
                slot: 2,
                displayName: "中国电信",
                expectedCarrier: "China Telecom"
            )
            await safeOfflineEC20.connect()
            try expect(
                safeOfflineEC20.snapshot.state == .offline,
                "unconfigured EC20 transport did not fail closed"
            )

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

            print("KEARS modem self-tests passed (EC20 parser/adapter, Mock events, registry, failures, persistence)")
        } catch {
            FileHandle.standardError.write(Data("KEARS Mock self-test failed: \(error)\n".utf8))
            Darwin.exit(1)
        }
    }
}
