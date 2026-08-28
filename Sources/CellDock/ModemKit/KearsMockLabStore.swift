import Combine
import Foundation

struct KearsMockMessage: Identifiable, Equatable, Codable {
    let id: UUID
    let lineID: UUID
    let address: String
    let body: String
    let date: Date
    let isIncoming: Bool
}

struct KearsMockCallRecord: Identifiable, Equatable, Codable {
    let id: UUID
    let lineID: UUID
    let number: String
    let startedAt: Date
    let isIncoming: Bool
    var endedAt: Date?
    var endedUnexpectedly: Bool?
}

struct KearsMockRecording: Identifiable, Equatable, Codable {
    let id: UUID
    let lineID: UUID
    let number: String
    let date: Date
    let duration: TimeInterval
}

struct KearsActiveCallState: Equatable {
    let lineID: UUID
    let call: KearsCallSnapshot
}

@MainActor
final class KearsMockLabStore: ObservableObject {
    let registry: ModemRegistry

    @Published private(set) var lines: [KearsLineSnapshot]
    @Published var selectedLineID: UUID {
        didSet { persistIfReady() }
    }
    @Published private(set) var messages: [KearsMockMessage]
    @Published private(set) var calls: [KearsMockCallRecord]
    @Published private(set) var recordings: [KearsMockRecording]
    @Published var automaticallyRecordCalls: Bool {
        didSet { persistIfReady() }
    }
    @Published var activityMessage: String
    @Published var runtimeMode: KearsWorkbenchMode = .mock

    private let persistenceStore: KearsMockPersistenceStore?
    private var subscriptions: Set<AnyCancellable> = []
    private var isReadyToPersist = false

    init(
        modems: [MockModem]? = nil,
        persistenceURL: URL? = KearsMockPersistenceStore.defaultFileURL()
    ) {
        let resolvedModems = modems ?? MockModem.presets()
        precondition(!resolvedModems.isEmpty, "KearsMockLabStore requires at least one modem")
        let persistenceStore = persistenceURL.map(KearsMockPersistenceStore.init(fileURL:))
        let restoredState: KearsMockPersistedState?
        var restorationMessage = "三条 Mock 线路已就绪，不需要连接真实硬件。"
        do {
            restoredState = try persistenceStore?.load()
            if restoredState != nil {
                restorationMessage = "已恢复上次 Mock 开发状态。"
            }
        } catch {
            restoredState = nil
            restorationMessage = "持久化文件无法读取，已使用默认 Mock 状态。"
        }

        if let restoredState {
            for modem in resolvedModems {
                guard let lineState = restoredState.lines.first(where: { $0.lineID == modem.id }) else {
                    continue
                }
                modem.restore(
                    activeProfileID: lineState.activeProfileID,
                    failureScenario: lineState.failureScenario
                )
            }
        }

        let adapters: [any ModemProtocol] = resolvedModems.map { $0 as any ModemProtocol }
        let resolvedRegistry = ModemRegistry(adapters: adapters)
        let initialSnapshots = resolvedRegistry.lineSnapshots
        registry = resolvedRegistry
        lines = initialSnapshots
        let restoredSelectedLineID = restoredState?.selectedLineID
        let validSelectedLineID = restoredSelectedLineID.flatMap { candidate in
            initialSnapshots.contains(where: { $0.id == candidate }) ? candidate : nil
        }
        selectedLineID = validSelectedLineID ?? resolvedModems[0].id
        messages = restoredState?.messages ?? Self.seedMessages(for: resolvedModems)
        calls = restoredState?.calls ?? []
        recordings = restoredState?.recordings ?? []
        automaticallyRecordCalls = restoredState?.automaticallyRecordCalls ?? true
        activityMessage = restorationMessage
        self.persistenceStore = persistenceStore

        registry.$lineSnapshots
            .sink { [weak self] snapshots in
                guard let self else { return }
                self.lines = snapshots
                if !snapshots.contains(where: { $0.id == self.selectedLineID }),
                   let first = snapshots.first {
                    self.selectedLineID = first.id
                }
            }
            .store(in: &subscriptions)
        registry.events
            .sink { [weak self] event in self?.handle(event) }
            .store(in: &subscriptions)

        isReadyToPersist = true
        persistCurrentState()
    }

    var selectedLine: KearsLineSnapshot {
        lines.first(where: { $0.id == selectedLineID }) ?? lines[0]
    }

    var selectedProfiles: [KearsESIMProfile] {
        registry.adapter(id: selectedLineID)?.profiles ?? []
    }

    var selectedActiveProfileID: UUID? {
        registry.adapter(id: selectedLineID)?.activeProfileID
    }

    var selectedSIMState: KearsSIMState {
        registry.adapter(id: selectedLineID)?.simState ?? .absent
    }

    var selectedFailureScenario: KearsMockFailureScenario {
        (registry.adapter(id: selectedLineID) as? MockModem)?.failureScenario ?? .none
    }

    var activeCall: KearsActiveCallState? {
        for line in lines {
            guard let adapter = registry.adapter(id: line.id),
                  adapter.callSnapshot.phase != .idle else { continue }
            return KearsActiveCallState(lineID: line.id, call: adapter.callSnapshot)
        }
        return nil
    }

    var selectedLineMessages: [KearsMockMessage] {
        messages.filter { $0.lineID == selectedLineID }.sorted { $0.date > $1.date }
    }

    var persistenceFilePath: String {
        persistenceStore?.fileURL.path ?? "已关闭持久化"
    }

    func selectLine(_ id: UUID) {
        guard lines.contains(where: { $0.id == id }) else { return }
        selectedLineID = id
    }

    func dial(_ number: String) async {
        guard let adapter = registry.adapter(id: selectedLineID) else { return }
        do {
            try await adapter.dial(number)
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func simulateIncomingCall() {
        guard let modem = registry.adapter(id: selectedLineID) as? MockModem else { return }
        do {
            try modem.simulateIncomingCall(
                from: modem.snapshot.family == .qdc507 ? "+49 30 901820" : "10000"
            )
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func answerCall() async {
        guard let activeCall,
              let adapter = registry.adapter(id: activeCall.lineID) else { return }
        do {
            try await adapter.answer()
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func hangUp() async {
        guard let activeCall,
              let adapter = registry.adapter(id: activeCall.lineID) else { return }
        await adapter.hangUp()
    }

    func sendMessage(to number: String, body: String) async {
        guard let adapter = registry.adapter(id: selectedLineID) else { return }
        do {
            try await adapter.sendSMS(to: number, body: body)
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func simulateIncomingMessage() {
        guard let modem = registry.adapter(id: selectedLineID) as? MockModem else { return }
        do {
            try modem.simulateIncomingSMS(
                from: modem.snapshot.family == .qdc507 ? "BeeSIM" : "10001",
                body: "这是一条来自 \(modem.snapshot.displayName) 的模拟短信，验证码 726405。"
            )
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func activateProfile(_ profileID: UUID) async {
        guard let adapter = registry.adapter(id: selectedLineID) else { return }
        do {
            try await adapter.activateProfile(profileID)
        } catch {
            activityMessage = error.localizedDescription
        }
    }

    func setFailureScenario(_ scenario: KearsMockFailureScenario) {
        guard let modem = registry.adapter(id: selectedLineID) as? MockModem else { return }
        modem.setFailureScenario(scenario)
        activityMessage = scenario == .none
            ? "\(modem.snapshot.displayName) 已恢复正常状态。"
            : "已启用故障场景：\(scenario.displayName)。"
        persistCurrentState()
    }

    func reconnectSelectedLine() async {
        guard let adapter = registry.adapter(id: selectedLineID) else { return }
        await adapter.connect()
        if adapter.snapshot.isMock {
            activityMessage = "\(adapter.snapshot.displayName) 已模拟重新连接。"
        } else if adapter.snapshot.state == .ready {
            activityMessage = "\(adapter.snapshot.displayName) 已连接。"
        }
    }

    func reset() {
        isReadyToPersist = false
        try? persistenceStore?.remove()
        let resetModems = MockModem.presets()
        registry.replaceAll(with: resetModems.map { $0 as any ModemProtocol })
        lines = registry.lineSnapshots
        selectedLineID = resetModems[0].id
        messages = Self.seedMessages(for: resetModems)
        calls.removeAll()
        recordings.removeAll()
        automaticallyRecordCalls = true
        activityMessage = "模拟数据和故障状态已重置。"
        isReadyToPersist = true
        persistCurrentState()
    }

    func lineName(for id: UUID) -> String {
        lines.first(where: { $0.id == id })?.displayName ?? "未知线路"
    }

    private func handle(_ event: KearsModemEvent) {
        switch event.kind {
        case .snapshotChanged:
            break
        case .connected:
            activityMessage = "\(lineName(for: event.lineID)) 已连接。"
        case .disconnected:
            activityMessage = "\(lineName(for: event.lineID)) 已离线。"
        case .simStateChanged(let state):
            if state != .ready {
                activityMessage = "\(lineName(for: event.lineID))：\(state.displayName)。"
            }
        case .signalChanged(let bars):
            if bars == 0 {
                activityMessage = "\(lineName(for: event.lineID)) 当前无信号。"
            }
        case .outgoingCall(let number, let date):
            calls.insert(
                KearsMockCallRecord(
                    id: UUID(),
                    lineID: event.lineID,
                    number: number,
                    startedAt: date,
                    isIncoming: false,
                    endedAt: nil,
                    endedUnexpectedly: nil
                ),
                at: 0
            )
            activityMessage = isMockLine(event.lineID)
                ? "已通过 \(lineName(for: event.lineID)) 模拟拨号。"
                : "已通过 \(lineName(for: event.lineID)) 拨号。"
        case .incomingCall(let number, let date):
            calls.insert(
                KearsMockCallRecord(
                    id: UUID(),
                    lineID: event.lineID,
                    number: number,
                    startedAt: date,
                    isIncoming: true,
                    endedAt: nil,
                    endedUnexpectedly: nil
                ),
                at: 0
            )
            activityMessage = isMockLine(event.lineID)
                ? "\(lineName(for: event.lineID)) 收到一通模拟来电。"
                : "\(lineName(for: event.lineID)) 收到来电。"
        case .callConnected:
            activityMessage = isMockLine(event.lineID) ? "模拟通话已接通。" : "通话已接通。"
        case .callEnded(let number, let date, let unexpectedly):
            finishCall(
                lineID: event.lineID,
                number: number,
                endedAt: date,
                unexpectedly: unexpectedly
            )
        case .smsSent(let number, let body, let date):
            messages.insert(
                KearsMockMessage(
                    id: UUID(),
                    lineID: event.lineID,
                    address: number,
                    body: body,
                    date: date,
                    isIncoming: false
                ),
                at: 0
            )
            activityMessage = isMockLine(event.lineID)
                ? "短信已由 \(lineName(for: event.lineID)) 模拟发送。"
                : "短信已由 \(lineName(for: event.lineID)) 发送。"
        case .smsReceived(let number, let body, let date):
            messages.insert(
                KearsMockMessage(
                    id: UUID(),
                    lineID: event.lineID,
                    address: number,
                    body: body,
                    date: date,
                    isIncoming: true
                ),
                at: 0
            )
            activityMessage = isMockLine(event.lineID) ? "已注入一条模拟短信。" : "收到一条短信。"
        case .profileChanged:
            let carrier = lines.first(where: { $0.id == event.lineID })?.carrier ?? "新运营商"
            activityMessage = isMockLine(event.lineID)
                ? "BeeSIM Profile 已模拟切换为 \(carrier)。"
                : "BeeSIM Profile 已切换为 \(carrier)。"
        case .operationFailed(let message):
            activityMessage = message
        }
        persistCurrentState()
    }

    private func finishCall(
        lineID: UUID,
        number: String,
        endedAt: Date,
        unexpectedly: Bool
    ) {
        if let index = calls.firstIndex(where: { $0.lineID == lineID && $0.endedAt == nil }) {
            let startedAt = calls[index].startedAt
            calls[index].endedAt = endedAt
            calls[index].endedUnexpectedly = unexpectedly
            if automaticallyRecordCalls, isMockLine(lineID) {
                recordings.insert(
                    KearsMockRecording(
                        id: UUID(),
                        lineID: lineID,
                        number: number,
                        date: startedAt,
                        duration: max(8, endedAt.timeIntervalSince(startedAt))
                    ),
                    at: 0
                )
            }
        }
        if unexpectedly {
            activityMessage = isMockLine(lineID) ? "模拟通话已异常中断。" : "通话已异常中断。"
        } else {
            activityMessage = automaticallyRecordCalls && isMockLine(lineID)
                ? "模拟通话已结束，并生成一条录音记录。"
                : (isMockLine(lineID) ? "模拟通话已结束。" : "通话已结束。")
        }
    }

    private func isMockLine(_ id: UUID) -> Bool {
        lines.first(where: { $0.id == id })?.isMock ?? false
    }

    private func persistIfReady() {
        guard isReadyToPersist else { return }
        persistCurrentState()
    }

    private func persistCurrentState() {
        guard isReadyToPersist, let persistenceStore else { return }
        let lineStates = lines.map { line -> KearsPersistedLineState in
            let adapter = registry.adapter(id: line.id)
            return KearsPersistedLineState(
                lineID: line.id,
                activeProfileID: adapter?.activeProfileID,
                failureScenario: (adapter as? MockModem)?.failureScenario ?? .none
            )
        }
        let state = KearsMockPersistedState(
            selectedLineID: selectedLineID,
            messages: messages,
            calls: calls,
            recordings: recordings,
            automaticallyRecordCalls: automaticallyRecordCalls,
            lines: lineStates
        )
        do {
            try persistenceStore.save(state)
        } catch {
            activityMessage = "Mock 状态保存失败：\(error.localizedDescription)"
        }
    }

    private static func seedMessages(for modems: [MockModem]) -> [KearsMockMessage] {
        [
            KearsMockMessage(
                id: UUID(),
                lineID: modems[0].id,
                address: "BeeSIM",
                body: "欢迎进入 KEARS CellDock 模拟开发环境。",
                date: Date().addingTimeInterval(-180),
                isIncoming: true
            ),
            KearsMockMessage(
                id: UUID(),
                lineID: modems[min(1, modems.count - 1)].id,
                address: "10010",
                body: "模拟验证码：482913",
                date: Date().addingTimeInterval(-60),
                isIncoming: true
            ),
        ]
    }
}

extension KearsSIMState {
    var displayName: String {
        switch self {
        case .unknown: return "SIM 状态未知"
        case .ready: return "SIM 就绪"
        case .absent: return "SIM 未插入"
        case .pinLocked: return "SIM PIN 锁定"
        }
    }
}
