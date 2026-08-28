import Combine
import Foundation

@MainActor
final class MockModem: ObservableObject, Identifiable, ModemProtocol {
    let id: UUID
    @Published private(set) var snapshot: KearsLineSnapshot
    @Published private(set) var profiles: [KearsESIMProfile]
    @Published private(set) var activeProfileID: UUID?
    @Published private(set) var activeCallNumber: String?
    @Published private(set) var isIncomingCall = false

    private let simulatedLatencyNanoseconds: UInt64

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
    }

    func connect() async {
        snapshot.state = .connecting
        await simulatedPause()
        snapshot.state = .ready
    }

    func disconnect() async {
        activeCallNumber = nil
        isIncomingCall = false
        snapshot.state = .offline
    }

    func dial(_ number: String) async throws {
        guard snapshot.state == .ready else { throw KearsModemError.lineUnavailable }
        let normalized = number.filter { $0.isNumber || $0 == "+" }
        guard normalized.filter(\.isNumber).count >= 3 else {
            throw KearsModemError.invalidNumber
        }
        isIncomingCall = false
        activeCallNumber = normalized
        await simulatedPause()
    }

    func answer() async throws {
        guard snapshot.state == .ready, activeCallNumber != nil, isIncomingCall else {
            throw KearsModemError.lineUnavailable
        }
        isIncomingCall = false
        await simulatedPause()
    }

    func hangUp() async {
        activeCallNumber = nil
        isIncomingCall = false
        await simulatedPause()
    }

    func sendSMS(to number: String, body: String) async throws {
        guard snapshot.state == .ready else { throw KearsModemError.lineUnavailable }
        guard number.filter(\.isNumber).count >= 3 else { throw KearsModemError.invalidNumber }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KearsModemError.emptyMessage
        }
        await simulatedPause()
    }

    func activateProfile(_ profileID: UUID) async throws {
        guard snapshot.supportsESIM else { throw KearsModemError.unsupportedFeature }
        guard let profile = profiles.first(where: { $0.id == profileID }) else {
            throw KearsModemError.profileNotFound
        }
        snapshot.state = .switchingProfile
        await simulatedPause()
        activeProfileID = profileID
        snapshot.carrier = profile.carrier
        snapshot.subtitle = "BeeSIM · \(profile.name)"
        snapshot.state = .ready
    }

    func simulateIncomingCall(from number: String) {
        guard snapshot.state == .ready else { return }
        activeCallNumber = number
        isIncomingCall = true
    }

    func updateSignal(bars: Int) {
        snapshot.signalBars = min(max(bars, 0), 4)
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
