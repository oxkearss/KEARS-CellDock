import Combine
import Foundation

/// Hardware-neutral EC20 adapter. Serial discovery and byte transport are
/// injected separately, so constructing this type never accesses hardware.
@MainActor
final class EC20Adapter: ObservableObject, Identifiable, ModemProtocol {
    let id: UUID
    @Published private(set) var snapshot: KearsLineSnapshot
    @Published private(set) var profiles: [KearsESIMProfile] = []
    @Published private(set) var activeProfileID: UUID?
    @Published private(set) var simState: KearsSIMState = .unknown
    @Published private(set) var callSnapshot: KearsCallSnapshot = .idle

    private let displayName: String
    private let expectedCarrier: String
    private let transport: any EC20TransportProtocol
    private let eventSubject = PassthroughSubject<KearsModemEvent, Never>()
    private var isOpen = false

    var events: AnyPublisher<KearsModemEvent, Never> {
        eventSubject.eraseToAnyPublisher()
    }

    init(
        slot: Int,
        displayName: String,
        expectedCarrier: String,
        transport: any EC20TransportProtocol
    ) {
        id = Self.lineID(slot: slot)
        self.displayName = displayName
        self.expectedCarrier = expectedCarrier
        self.transport = transport
        snapshot = KearsLineSnapshot(
            id: Self.lineID(slot: slot),
            displayName: displayName,
            subtitle: "EC20 · 等待配置 AT 串口",
            family: .ec20,
            carrier: expectedCarrier,
            phoneNumber: "号码待读取",
            state: .offline,
            signalBars: 0,
            supportsESIM: false,
            isMock: false
        )
        transport.onUnsolicitedLine = { [weak self] line in
            self?.handleUnsolicitedLine(line)
        }
    }

    convenience init(
        slot: Int,
        displayName: String,
        expectedCarrier: String
    ) {
        self.init(
            slot: slot,
            displayName: displayName,
            expectedCarrier: expectedCarrier,
            transport: EC20UnconfiguredTransport()
        )
    }

    func connect() async {
        guard !isOpen else {
            await refreshHardwareState()
            return
        }
        snapshot.state = .connecting
        emit(.snapshotChanged(snapshot))
        do {
            try await transport.open()
            let attention = try await transport.execute("AT")
            guard EC20ATParser.isSuccessful(attention) else {
                throw EC20TransportError.rejected("EC20 AT 端口没有返回 OK。")
            }
            isOpen = true
            await refreshHardwareState()
            emit(.connected)
        } catch {
            await transport.close()
            isOpen = false
            snapshot.state = .offline
            emit(.snapshotChanged(snapshot))
            emit(.operationFailed(error.localizedDescription))
        }
    }

    func disconnect() async {
        await transport.close()
        isOpen = false
        endCall(unexpectedly: true)
        snapshot.state = .offline
        snapshot.signalBars = 0
        simState = .unknown
        emit(.disconnected)
        emit(.snapshotChanged(snapshot))
    }

    func dial(_ number: String) async throws {
        try validateServiceAvailability()
        let normalized = number.filter { $0.isNumber || $0 == "+" }
        guard normalized.filter(\.isNumber).count >= 3 else {
            throw KearsModemError.invalidNumber
        }
        let response = try await transport.execute("ATD\(normalized);")
        try requireSuccess(response, action: "EC20 拨号失败。")
        callSnapshot = KearsCallSnapshot(phase: .dialing, number: normalized)
        emit(.outgoingCall(number: normalized, date: Date()))
    }

    func answer() async throws {
        try validateServiceAvailability()
        guard callSnapshot.phase == .incoming else { throw KearsModemError.lineUnavailable }
        let response = try await transport.execute("ATA")
        try requireSuccess(response, action: "EC20 接听失败。")
        callSnapshot.phase = .connected
        emit(.callConnected(number: callSnapshot.number ?? "未知号码"))
    }

    func hangUp() async {
        guard isOpen else { return }
        do {
            let response = try await transport.execute("ATH")
            try requireSuccess(response, action: "EC20 挂断失败。")
            endCall(unexpectedly: false)
        } catch {
            emit(.operationFailed(error.localizedDescription))
        }
    }

    func sendSMS(to number: String, body: String) async throws {
        try validateServiceAvailability()
        guard number.filter(\.isNumber).count >= 3 else { throw KearsModemError.invalidNumber }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KearsModemError.emptyMessage
        }
        do {
            try await transport.sendSMS(to: number, body: body)
            emit(.smsSent(number: number, body: body, date: Date()))
        } catch {
            emit(.operationFailed(error.localizedDescription))
            throw KearsModemError.hardwareFailure(error.localizedDescription)
        }
    }

    func activateProfile(_ profileID: UUID) async throws {
        throw KearsModemError.unsupportedFeature
    }

    func refreshHardwareState() async {
        guard isOpen else { return }
        let previousSnapshot = snapshot
        let previousSIMState = simState
        let previousCall = callSnapshot

        let simLines = (try? await transport.execute("AT+CPIN?")) ?? []
        let signalLines = (try? await transport.execute("AT+CSQ")) ?? []
        let operatorLines = (try? await transport.execute("AT+COPS?")) ?? []
        let numberLines = (try? await transport.execute("AT+CNUM")) ?? []
        let callLines = (try? await transport.execute("AT+CLCC")) ?? []

        simState = EC20ATParser.simState(from: simLines)
        snapshot.signalBars = EC20ATParser.signalBars(from: signalLines)
        snapshot.carrier = EC20ATParser.operatorName(from: operatorLines) ?? expectedCarrier
        snapshot.phoneNumber = EC20ATParser.phoneNumber(from: numberLines) ?? "号码待读取"
        snapshot.subtitle = "EC20 · \(snapshot.carrier)"
        snapshot.state = .ready
        callSnapshot = EC20ATParser.callSnapshot(from: callLines)

        if previousSIMState != simState { emit(.simStateChanged(simState)) }
        if previousSnapshot.signalBars != snapshot.signalBars { emit(.signalChanged(snapshot.signalBars)) }
        if previousSnapshot != snapshot { emit(.snapshotChanged(snapshot)) }
        emitCallTransition(from: previousCall, to: callSnapshot)
    }

    static func lineID(slot: Int) -> UUID {
        let normalizedSlot = UInt64(max(slot, 0))
        return UUID(uuidString: String(
            format: "EC200000-0000-0000-0000-%012llX",
            normalizedSlot
        ))!
    }

    private func handleUnsolicitedLine(_ line: String) {
        let normalized = line.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if normalized == "RING" {
            guard callSnapshot.phase == .idle else { return }
            callSnapshot = KearsCallSnapshot(phase: .incoming, number: "未知号码")
            emit(.incomingCall(number: "未知号码", date: Date()))
        } else if let number = EC20ATParser.callerID(from: line) {
            let wasIncoming = callSnapshot.phase == .incoming
            callSnapshot = KearsCallSnapshot(phase: .incoming, number: number)
            if !wasIncoming { emit(.incomingCall(number: number, date: Date())) }
        } else if normalized == "NO CARRIER" || normalized == "BUSY" || normalized == "NO ANSWER" {
            endCall(unexpectedly: normalized != "NO CARRIER")
        } else if normalized.hasPrefix("+CSQ:") {
            let previous = snapshot.signalBars
            snapshot.signalBars = EC20ATParser.signalBars(from: [line])
            if previous != snapshot.signalBars {
                emit(.signalChanged(snapshot.signalBars))
                emit(.snapshotChanged(snapshot))
            }
        }
    }

    private func emitCallTransition(from previous: KearsCallSnapshot, to current: KearsCallSnapshot) {
        let number = current.number ?? previous.number ?? "未知号码"
        if current.phase == .incoming, previous.phase != .incoming {
            emit(.incomingCall(number: number, date: Date()))
        } else if current.phase == .dialing, previous.phase == .idle {
            emit(.outgoingCall(number: number, date: Date()))
        }
        if current.phase == .connected, previous.phase != .connected {
            emit(.callConnected(number: number))
        }
        if previous.phase != .idle, current.phase == .idle {
            emit(.callEnded(number: number, date: Date(), unexpectedly: false))
        }
    }

    private func validateServiceAvailability() throws {
        guard isOpen, snapshot.state == .ready else { throw KearsModemError.lineUnavailable }
        guard snapshot.signalBars > 0 else { throw KearsModemError.noSignal }
        switch simState {
        case .ready: break
        case .pinLocked: throw KearsModemError.simPINLocked
        case .unknown, .absent: throw KearsModemError.simUnavailable
        }
    }

    private func requireSuccess(_ lines: [String], action: String) throws {
        guard EC20ATParser.isSuccessful(lines) else {
            throw KearsModemError.hardwareFailure(action)
        }
    }

    private func endCall(unexpectedly: Bool) {
        guard callSnapshot.phase != .idle else { return }
        let number = callSnapshot.number ?? "未知号码"
        callSnapshot = .idle
        emit(.callEnded(number: number, date: Date(), unexpectedly: unexpectedly))
    }

    private func emit(_ kind: KearsModemEvent.Kind) {
        eventSubject.send(KearsModemEvent(lineID: id, kind: kind))
    }
}
