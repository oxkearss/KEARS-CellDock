import Foundation

/// Hardware-neutral contract used by the KEARS communication UI.
///
/// QDC507 and EC20 adapters should implement this protocol without leaking USB,
/// serial-port, AT-command, or audio details into the app's views.
@MainActor
protocol ModemProtocol: AnyObject {
    var id: UUID { get }
    var snapshot: KearsLineSnapshot { get }
    var profiles: [KearsESIMProfile] { get }
    var activeProfileID: UUID? { get }

    func connect() async
    func disconnect() async
    func dial(_ number: String) async throws
    func answer() async throws
    func hangUp() async
    func sendSMS(to number: String, body: String) async throws
    func activateProfile(_ profileID: UUID) async throws
}

enum KearsModemFamily: String, Codable, CaseIterable, Sendable {
    case qdc507 = "QDC507"
    case ec20 = "EC20"
}

enum KearsLineState: String, Codable, Sendable {
    case offline
    case connecting
    case ready
    case switchingProfile
    case error
}

struct KearsLineSnapshot: Identifiable, Equatable, Sendable {
    let id: UUID
    var displayName: String
    var subtitle: String
    var family: KearsModemFamily
    var carrier: String
    var phoneNumber: String
    var state: KearsLineState
    var signalBars: Int
    var supportsESIM: Bool
    var isMock: Bool
}

struct KearsESIMProfile: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var carrier: String
    var countryCode: String
}

enum KearsModemError: LocalizedError, Equatable {
    case lineUnavailable
    case invalidNumber
    case emptyMessage
    case unsupportedFeature
    case profileNotFound

    var errorDescription: String? {
        switch self {
        case .lineUnavailable: return "当前线路不可用。"
        case .invalidNumber: return "请输入有效的电话号码。"
        case .emptyMessage: return "短信内容不能为空。"
        case .unsupportedFeature: return "当前模组不支持此功能。"
        case .profileNotFound: return "没有找到要切换的 eSIM Profile。"
        }
    }
}
