import Foundation

/// Pure EC20/Quectel AT response parsing. Keeping this logic free of serial I/O
/// lets us validate firmware response variants before a physical modem arrives.
enum EC20ATParser {
    static func isSuccessful(_ lines: [String]) -> Bool {
        lines.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines) == "OK" } &&
            !lines.contains { normalized($0).contains("ERROR") }
    }

    static func simState(from lines: [String]) -> KearsSIMState {
        guard let line = lines.first(where: { normalized($0).hasPrefix("+CPIN:") }) else {
            return .unknown
        }
        let value = normalized(line)
        if value.contains("READY") { return .ready }
        if value.contains("SIM PIN") || value.contains("SIM PUK") { return .pinLocked }
        if value.contains("NOT INSERTED") || value.contains("ABSENT") { return .absent }
        return .unknown
    }

    static func signalBars(from lines: [String]) -> Int {
        guard let line = lines.first(where: { normalized($0).hasPrefix("+CSQ:") }),
              let payload = line.split(separator: ":", maxSplits: 1).last,
              let firstField = payload.split(separator: ",", maxSplits: 1).first,
              let rawRSSI = Int(firstField
                .trimmingCharacters(in: .whitespacesAndNewlines)),
              (0...31).contains(rawRSSI) else {
            return 0
        }
        let dBm = -113 + (rawRSSI * 2)
        switch dBm {
        case ...(-121): return 0
        case -120...(-111): return 1
        case -110...(-101): return 2
        case -100...(-91): return 3
        default: return 4
        }
    }

    static func operatorName(from lines: [String]) -> String? {
        guard let line = lines.first(where: { normalized($0).hasPrefix("+COPS:") }) else {
            return nil
        }
        return quotedFields(in: line).first?.nilIfEmpty
    }

    static func phoneNumber(from lines: [String]) -> String? {
        guard let line = lines.first(where: { normalized($0).hasPrefix("+CNUM:") }) else {
            return nil
        }
        let fields = quotedFields(in: line)
        guard fields.count >= 2 else { return nil }
        return fields[1].nilIfEmpty
    }

    static func callSnapshot(from lines: [String]) -> KearsCallSnapshot {
        let calls = lines.compactMap(parseCLCCLine)
        if let active = calls.first(where: { $0.phase == .connected }) { return active }
        if let incoming = calls.first(where: { $0.phase == .incoming }) { return incoming }
        if let dialing = calls.first(where: { $0.phase == .dialing }) { return dialing }
        return .idle
    }

    static func callerID(from line: String) -> String? {
        guard normalized(line).hasPrefix("+CLIP:") else { return nil }
        return quotedFields(in: line).first?.nilIfEmpty
    }

    private static func parseCLCCLine(_ line: String) -> KearsCallSnapshot? {
        guard normalized(line).hasPrefix("+CLCC:"),
              let payload = line.split(separator: ":", maxSplits: 1).last else {
            return nil
        }
        let fields = csvFields(in: String(payload))
        guard fields.count >= 3, let status = Int(fields[2]) else { return nil }
        let phase: KearsCallPhase
        switch status {
        case 0, 1: phase = .connected
        case 2, 3: phase = .dialing
        case 4, 5: phase = .incoming
        default: phase = .idle
        }
        let number = fields.count > 5 ? fields[5].nilIfEmpty : nil
        return KearsCallSnapshot(phase: phase, number: number)
    }

    private static func quotedFields(in value: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var isQuoted = false
        for character in value {
            if character == "\"" {
                if isQuoted {
                    fields.append(current)
                    current = ""
                }
                isQuoted.toggle()
            } else if isQuoted {
                current.append(character)
            }
        }
        return fields
    }

    private static func csvFields(in value: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var isQuoted = false
        for character in value {
            if character == "\"" {
                isQuoted.toggle()
            } else if character == ",", !isQuoted {
                fields.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            } else {
                current.append(character)
            }
        }
        fields.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        return fields
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
