import Foundation

enum QDC507AdapterMapper {
    static func lineID(locationID: UInt32?) -> UUID {
        UUID(uuidString: String(
            format: "C5070000-0000-0000-0000-0000%08X",
            locationID ?? 0
        ))!
    }

    static func lineSnapshot(
        id: UUID,
        displayName: String,
        modem: ModemSnapshot,
        euicc: EUICCSnapshot
    ) -> KearsLineSnapshot {
        let carrier = modem.operatorName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCarrier = carrier?.isEmpty == false ? carrier! : "运营商待识别"
        return KearsLineSnapshot(
            id: id,
            displayName: displayName,
            subtitle: "QDC507 · \(resolvedCarrier)",
            family: .qdc507,
            carrier: resolvedCarrier,
            phoneNumber: modem.simPhoneNumber ?? "号码待读取",
            state: lineState(modem.state),
            signalBars: modem.signalBars,
            supportsESIM: euicc.cardKind == .eUICC,
            isMock: false
        )
    }

    static func lineState(_ state: ModemConnectionState) -> KearsLineState {
        switch state {
        case .disconnected: return .offline
        case .connecting: return .connecting
        case .connected: return .ready
        case .error: return .error
        }
    }

    static func simState(_ state: SIMState) -> KearsSIMState {
        switch state {
        case .ready: return .ready
        case .absent: return .absent
        case .pinRequired, .pukRequired: return .pinLocked
        case .unavailable, .initializing, .queryFailed: return .unknown
        }
    }

    static func callSnapshot(_ native: CallSnapshot) -> KearsCallSnapshot {
        let phase: KearsCallPhase
        switch native.phase {
        case .incoming: phase = .incoming
        case .dialing, .alerting: phase = .dialing
        case .active, .ending, .recovering: phase = .connected
        case .unavailable, .idle, .error: phase = .idle
        }
        return KearsCallSnapshot(phase: phase, number: native.number)
    }

    static func profiles(_ snapshot: EUICCSnapshot) -> [KearsESIMProfile] {
        snapshot.profiles.map { profile in
            KearsESIMProfile(
                id: profileID(iccid: profile.iccid),
                name: profile.displayName,
                carrier: profile.serviceProviderName ?? profile.profileName ?? "eSIM",
                countryCode: "eSIM"
            )
        }
    }

    static func activeProfileID(_ snapshot: EUICCSnapshot) -> UUID? {
        snapshot.profiles.first(where: \.isEnabled).map { profileID(iccid: $0.iccid) }
    }

    static func profileID(iccid: String) -> UUID {
        let digits = iccid.filter(\.isHexDigit).uppercased()
        let payload = "51" + String(digits.suffix(30))
        let padded = String(repeating: "0", count: max(0, 32 - payload.count)) + payload
        let hex = String(padded.suffix(32))
        let part1 = String(hex.prefix(8))
        let part2 = String(hex.dropFirst(8).prefix(4))
        let part3 = String(hex.dropFirst(12).prefix(4))
        let part4 = String(hex.dropFirst(16).prefix(4))
        let part5 = String(hex.dropFirst(20).prefix(12))
        let formatted = "\(part1)-\(part2)-\(part3)-\(part4)-\(part5)"
        return UUID(uuidString: formatted)!
    }
}
