import Foundation

@MainActor
protocol EC20TransportProtocol: AnyObject {
    var onUnsolicitedLine: ((String) -> Void)? { get set }

    func open() async throws
    func close() async
    func execute(_ command: String) async throws -> [String]
    func sendSMS(to number: String, body: String) async throws
}

enum EC20TransportError: LocalizedError, Equatable {
    case notConfigured
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "EC20 串口尚未配置；请等待实机到货后选择 AT 端口。"
        case .rejected(let message):
            return message
        }
    }
}

/// Safe default used by the hardware-lab preview. It never scans or opens a
/// device and therefore cannot send an AT command accidentally.
@MainActor
final class EC20UnconfiguredTransport: EC20TransportProtocol {
    var onUnsolicitedLine: ((String) -> Void)?

    func open() async throws { throw EC20TransportError.notConfigured }
    func close() async {}
    func execute(_ command: String) async throws -> [String] {
        throw EC20TransportError.notConfigured
    }
    func sendSMS(to number: String, body: String) async throws {
        throw EC20TransportError.notConfigured
    }
}
