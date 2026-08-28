import Combine
import Foundation

@MainActor
final class MockModem: ObservableObject, Identifiable, ModemProtocol {
    let id: UUID
    @Published private(set) var snapshot: KearsLineSnapshot
    @Published private(set) var profiles: [KearsESIMProfile]
    @Published private(set) var activeProfileID: UUID?
    @Published private(set) var simState: KearsSIMState = .ready
    @Published private(set) var callSnapshot: KearsCallSnapshot = .idle
    @Published private(set) var failureScenario: KearsMockFailureScenario = .none

    private let eventSubject = PassthroughSubject<KearsModemEvent, Never>()
    private let simulatedLatencyNanoseconds: UInt64
    private let normalSignalBars: Int

    var events: AnyPublisher<KearsModemEvent, Never> {
        eventSubject.eraseToAnyPublisher()
    }

    init(
        snapshot: KearsLineSnapshot,
        profiles: [KearsESIMProfile] = [],
        activeProfileID: UUID? = nil,
        simulatedLatencyNanoseconds: UInt64 = 350_000_000
    ) {
        id = snapshot.id
        self.snapshot = snapshot
        self.profiles = profiles
        self.activeProfileID = activeProfileID
        self.simulatedLatencyNanoseconds = simulatedLatencyNanoseconds
        normalSignalBars = max(snapshot.signalBars, 1)
    }

    func connect() async {
        snapshot.state = .connecting
        emit(.snapshotChanged(snapshot))
        await simulatedPause()
        failureScenario = .none
        simState = .ready
        snapshot.signalBars = normalSignalBars
        snapshot.state = .ready
        emit(.connected)
        emit(.simStateChanged(simState))
        emit(.signalChanged(snapshot.signalBars))
        emit(.snapshotChanged(snapshot))
    }

    func disconnect() async {
        endCurrentCall(unexpectedly: true)
        snapshot.state = .offline
        failureScenario = .offline
        emit(.disconnected)
        emit(.snapshotChanged(snapshot))
    }

    func dial(_ number: String) async throws {
        try validateServiceAvailability()
        let normalized = number.filter { $0.isNumber || $0 == "+" }
        guard normalized.filter(\.isNumber).count >= 3 else {
            throw KearsModemError.invalidNumber
        }
        callSnapshot = KearsCallSnapshot(phase: .dialing, number: normalized)
        emit(.outgoingCall(number: normalized, date: Date()))
        await simulatedPause()
        callSnapshot.phase = .connected
        emit(.callConnected(number: normalized))
        if failureScenario == .callDrop {
            await simulatedPause()
            endCurrentCall(unexpectedly: true)
        }
    }

    func answer() async throws {
        try validateServiceAvailability()
        guard callSnapshot.phase == .incoming, let number = callSnapshot.number else {
            throw KearsModemError.lineUnavailable
        }
        await simulatedPause()
        callSnapshot.phase = .connected
        emit(.callConnected(number: number))
        if failureScenario == .callDrop {
            await simulatedPause()
            endCurrentCall(unexpectedly: true)
        }
    }

    func hangUp() async {
        endCurrentCall(unexpectedly: false)
        await simulatedPause()
    }

    func sendSMS(to number: String, body: String) async throws {
        try validateServiceAvailability()
        guard number.filter(\.isNumber).count >= 3 else { throw KearsModemError.invalidNumber }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KearsModemError.emptyMessage
        }
        if failureScenario == .smsFailure {
            let message = "模拟故障：短信发送失败。"
            emit(.operationFailed(message))
            throw KearsModemError.simulatedFailure(message)
        }
        await simulatedPause()
        emit(.smsSent(number: number, body: body, date: Date()))
    }

    func activateProfile(_ profileID: UUID) async throws {
        try validateServiceAvailability()
        guard snapshot.supportsESIM else { throw KearsModemError.unsupportedFeature }
        guard let profile = profiles.first(where: { $0.id == profileID }) else {
            throw KearsModemError.profileNotFound
        }
        if failureScenario == .profileFailure {
            let message = "模拟故障：BeeSIM Profile 切换失败。"
            emit(.operationFailed(message))
            throw KearsModemError.simulatedFailure(message)
        }
        snapshot.state = .switchingProfile
        emit(.snapshotChanged(snapshot))
        await simulatedPause()
        activeProfileID = profileID
        snapshot.carrier = profile.carrier
        snapshot.subtitle = "BeeSIM · \(profile.name)"
        snapshot.state = .ready
        emit(.profileChanged(profileID))
        emit(.snapshotChanged(snapshot))
    }

    func simulateIncomingCall(from number: String) throws {
        try validateServiceAvailability()
        guard callSnapshot.phase == .idle else { throw KearsModemError.lineUnavailable }
        callSnapshot = KearsCallSnapshot(phase: .incoming, number: number)
        emit(.incomingCall(number: number, date: Date()))
    }

    func simulateIncomingSMS(from number: String, body: String) throws {
        try validateServiceAvailability()
        emit(.smsReceived(number: number, body: body, date: Date()))
    }

    func setFailureScenario(_ scenario: KearsMockFailureScenario) {
        failureScenario = scenario
        switch scenario {
        case .none, .smsFailure, .profileFailure, .callDrop:
            snapshot.state = .ready
            snapshot.signalBars = normalSignalBars
            simState = .ready
        case .offline:
            endCurrentCall(unexpectedly: true)
            snapshot.state = .offline
        case .noSignal:
            endCurrentCall(unexpectedly: true)
            snapshot.state = .ready
            snapshot.signalBars = 0
            simState = .ready
        case .simAbsent:
            endCurrentCall(unexpectedly: true)
            snapshot.state = .ready
            snapshot.signalBars = normalSignalBars
            simState = .absent
        case .pinLocked:
            endCurrentCall(unexpectedly: true)
            snapshot.state = .ready
            snapshot.signalBars = normalSignalBars
            simState = .pinLocked
        }
        emit(.simStateChanged(simState))
        emit(.signalChanged(snapshot.signalBars))
        emit(.snapshotChanged(snapshot))
    }

    func restore(activeProfileID: UUID?, failureScenario: KearsMockFailureScenario) {
        if let activeProfileID,
           let profile = profiles.first(where: { $0.id == activeProfileID }) {
            self.activeProfileID = activeProfileID
            snapshot.carrier = profile.carrier
            snapshot.subtitle = "BeeSIM · \(profile.name)"
        }
        setFailureScenario(failureScenario)
    }

    private func validateServiceAvailability() throws {
        guard snapshot.state == .ready else { throw KearsModemError.lineUnavailable }
        guard snapshot.signalBars > 0 else { throw KearsModemError.noSignal }
        switch simState {
        case .unknown: throw KearsModemError.simUnavailable
        case .ready: break
        case .absent: throw KearsModemError.simUnavailable
        case .pinLocked: throw KearsModemError.simPINLocked
        }
    }

    private func endCurrentCall(unexpectedly: Bool) {
        guard callSnapshot.phase != .idle, let number = callSnapshot.number else { return }
        callSnapshot = .idle
        emit(.callEnded(number: number, date: Date(), unexpectedly: unexpectedly))
    }

    private func emit(_ kind: KearsModemEvent.Kind) {
        eventSubject.send(KearsModemEvent(lineID: id, kind: kind))
    }

    private func simulatedPause() async {
        try? await Task.sleep(nanoseconds: simulatedLatencyNanoseconds)
    }
}

extension MockModem {
    static func presets(simulatedLatencyNanoseconds: UInt64 = 350_000_000) -> [MockModem] {
        let germany = KearsESIMProfile(
            id: UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!,
            name: "Germany O2",
            carrier: "O2 DE",
            countryCode: "DE"
        )
        let georgia = KearsESIMProfile(
            id: UUID(uuidString: "A0000000-0000-0000-0000-000000000002")!,
            name: "Georgia",
            carrier: "Magticom",
            countryCode: "GE"
        )
        let travel = KearsESIMProfile(
            id: UUID(uuidString: "A0000000-0000-0000-0000-000000000003")!,
            name: "Travel Backup",
            carrier: "BeeSIM Global",
            countryCode: "GLOBAL"
        )

        return [
            MockModem(
                snapshot: KearsLineSnapshot(
                    id: UUID(uuidString: "B0000000-0000-0000-0000-000000000001")!,
                    displayName: "BeeSIM",
                    subtitle: "DJI · Germany O2",
                    family: .qdc507,
                    carrier: germany.carrier,
                    phoneNumber: "+49 151 0000 0001",
                    state: .ready,
                    signalBars: 4,
                    supportsESIM: true,
                    isMock: true
                ),
                profiles: [germany, georgia, travel],
                activeProfileID: germany.id,
                simulatedLatencyNanoseconds: simulatedLatencyNanoseconds
            ),
            MockModem(
                snapshot: KearsLineSnapshot(
                    id: UUID(uuidString: "B0000000-0000-0000-0000-000000000002")!,
                    displayName: "中国联通",
                    subtitle: "EC20 · 联通",
                    family: .ec20,
                    carrier: "China Unicom",
                    phoneNumber: "+86 130 0000 0002",
                    state: .ready,
                    signalBars: 3,
                    supportsESIM: false,
                    isMock: true
                ),
                simulatedLatencyNanoseconds: simulatedLatencyNanoseconds
            ),
            MockModem(
                snapshot: KearsLineSnapshot(
                    id: UUID(uuidString: "B0000000-0000-0000-0000-000000000003")!,
                    displayName: "中国电信",
                    subtitle: "EC20 · 电信",
                    family: .ec20,
                    carrier: "China Telecom",
                    phoneNumber: "+86 133 0000 0003",
                    state: .ready,
                    signalBars: 2,
                    supportsESIM: false,
                    isMock: true
                ),
                simulatedLatencyNanoseconds: simulatedLatencyNanoseconds
            ),
        ]
    }
}
