import Combine
import Foundation

struct KearsMockMessage: Identifiable, Equatable {
    let id: UUID
    let lineID: UUID
    let address: String
    let body: String
    let date: Date
    let isIncoming: Bool
}

struct KearsMockCallRecord: Identifiable, Equatable {
    let id: UUID
    let lineID: UUID
    let number: String
    let startedAt: Date
    let isIncoming: Bool
    var endedAt: Date?
}

struct KearsMockRecording: Identifiable, Equatable {
    let id: UUID
    let lineID: UUID
    let number: String
    let date: Date
    let duration: TimeInterval
}

@MainActor
final class KearsMockLabStore: ObservableObject {
    @Published private(set) var modems: [MockModem]
    @Published var selectedLineID: UUID
    @Published private(set) var messages: [KearsMockMessage]
    @Published private(set) var calls: [KearsMockCallRecord] = []
    @Published private(set) var recordings: [KearsMockRecording] = []
    @Published var automaticallyRecordCalls = true
    @Published var activityMessage = "三条 Mock 线路已就绪，不需要连接真实硬件。"

    private var forwardedChanges: Set<AnyCancellable> = []

    init(modems: [MockModem]? = nil) {
        let resolvedModems = modems ?? MockModem.presets()
        precondition(!resolvedModems.isEmpty, "KearsMockLabStore requires at least one modem")
        self.modems = resolvedModems
        selectedLineID = resolvedModems[0].id
        messages = [
            KearsMockMessage(
                id: UUID(),
                lineID: resolvedModems[0].id,
                address: "BeeSIM",
                body: "欢迎进入 KEARS CellDock 模拟开发环境。",
                date: Date().addingTimeInterval(-180),
                isIncoming: true
            ),
            KearsMockMessage(
                id: UUID(),
                lineID: resolvedModems[min(1, resolvedModems.count - 1)].id,
                address: "10010",
                body: "模拟验证码：482913",
                date: Date().addingTimeInterval(-60),
                isIncoming: true
            ),
        ]
        forwardModemChanges()
    }

    var selectedModem: MockModem {
        modems.first(where: { $0.id == selectedLineID }) ?? modems[0]
    }

    var activeCallModem: MockModem? {
        modems.first(where: { $0.activeCallNumber != nil })
    }

    var selectedLineMessages: [KearsMockMessage] {
        messages.filter { $0.lineID == selectedLineID }.sorted { $0.date > $1.date }
    }

    func selectLine(_ id: UUID) {
        guard modems.contains(where: { $0.id == id }) else { return }
        selectedLineID = id
    }

    func dial(_ number: String) async {
        let modem = selectedModem
        do {
            try await modem.dial(number)
            calls.insert(
                KearsMockCallRecord(
                    id: UUID(),
                    lineID: modem.id,
                    number: modem.activeCallNumber ?? number,
                    startedAt: Date(),
                    isIncoming: false,
                    endedAt: nil
                ),
                at: 0
            )
            activityMessage = "已通过 \(modem.snapshot.displayName) 模拟拨号。"
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func simulateIncomingCall() {
        let modem = selectedModem
        modem.simulateIncomingCall(from: modem.snapshot.family == .qdc507 ? "+49 30 901820" : "10000")
        calls.insert(
            KearsMockCallRecord(
                id: UUID(),
                lineID: modem.id,
                number: modem.activeCallNumber ?? "未知号码",
                startedAt: Date(),
                isIncoming: true,
                endedAt: nil
            ),
            at: 0
        )
        activityMessage = "\(modem.snapshot.displayName) 收到一通模拟来电。"
    }

    func answerCall() async {
        guard let modem = activeCallModem else { return }
        do {
            try await modem.answer()
            activityMessage = "模拟通话已接通。"
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func hangUp() async {
        guard let modem = activeCallModem, let number = modem.activeCallNumber else { return }
        await modem.hangUp()
        if let index = calls.firstIndex(where: { $0.lineID == modem.id && $0.endedAt == nil }) {
            let startedAt = calls[index].startedAt
            calls[index].endedAt = Date()
            if automaticallyRecordCalls {
                recordings.insert(
                    KearsMockRecording(
                        id: UUID(),
                        lineID: modem.id,
                        number: number,
                        date: startedAt,
                        duration: max(8, Date().timeIntervalSince(startedAt))
                    ),
                    at: 0
                )
            }
        }
        activityMessage = automaticallyRecordCalls ? "模拟通话已结束，并生成一条录音记录。" : "模拟通话已结束。"
    }

    func sendMessage(to number: String, body: String) async {
        let modem = selectedModem
        do {
            try await modem.sendSMS(to: number, body: body)
            messages.insert(
                KearsMockMessage(
                    id: UUID(),
                    lineID: modem.id,
                    address: number,
                    body: body,
                    date: Date(),
                    isIncoming: false
                ),
                at: 0
            )
            activityMessage = "短信已由 \(modem.snapshot.displayName) 模拟发送。"
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func simulateIncomingMessage() {
        let modem = selectedModem
        messages.insert(
            KearsMockMessage(
                id: UUID(),
                lineID: modem.id,
                address: modem.snapshot.family == .qdc507 ? "BeeSIM" : "10001",
                body: "这是一条来自 \(modem.snapshot.displayName) 的模拟短信，验证码 726405。",
                date: Date(),
                isIncoming: true
            ),
            at: 0
        )
        activityMessage = "已注入一条模拟短信。"
    }

    func activateProfile(_ profileID: UUID) async {
        let modem = selectedModem
        do {
            try await modem.activateProfile(profileID)
            activityMessage = "BeeSIM Profile 已模拟切换为 \(modem.snapshot.carrier)。"
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func reset() {
        forwardedChanges.removeAll()
        modems = MockModem.presets()
        selectedLineID = modems[0].id
        messages.removeAll()
        calls.removeAll()
        recordings.removeAll()
        automaticallyRecordCalls = true
        activityMessage = "模拟数据已重置。"
        forwardModemChanges()
    }

    func lineName(for id: UUID) -> String {
        modems.first(where: { $0.id == id })?.snapshot.displayName ?? "未知线路"
    }

    private func forwardModemChanges() {
        for modem in modems {
            modem.objectWillChange
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &forwardedChanges)
        }
    }
}
