import Combine
import Foundation

/// Hardware-neutral contract used by the KEARS communication UI.
///
/// QDC507 and EC20 adapters should implement this protocol without leaking USB,
/// serial-port, AT-command, APDU, or audio details into app views.
@MainActor
protocol ModemProtocol: AnyObject {
    var id: UUID { get }
    var snapshot: KearsLineSnapshot { get }
    var profiles: [KearsESIMProfile] { get }
    var activeProfileID: UUID? { get }
    var simState: KearsSIMState { get }
    var callSnapshot: KearsCallSnapshot { get }
    var events: AnyPublisher<KearsModemEvent, Never> { get }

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

enum KearsWorkbenchMode: String, Sendable {
    case mock
    case hardwareLab

    var displayName: String {
        switch self {
        case .mock: return "Mock 开发模式"
        case .hardwareLab: return "硬件适配预览"
        }
    }
}

enum KearsLineState: String, Codable, Sendable {
    case offline
    case connecting
    case ready
    case switchingProfile
    case error
}

enum KearsSIMState: String, Codable, Sendable {
    case unknown
    case ready
    case absent
    case pinLocked
}

enum KearsCallPhase: String, Codable, Sendable {
    case idle
    case dialing
    case incoming
    case connected
}

struct KearsCallSnapshot: Equatable, Codable, Sendable {
    var phase: KearsCallPhase = .idle
    var number: String?

    static let idle = KearsCallSnapshot()
}

struct KearsLineSnapshot: Identifiable, Equatable, Codable, Sendable {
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

struct KearsESIMProfile: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    var name: String
    var carrier: String
    var countryCode: String
}

struct KearsModemEvent: Equatable, Sendable {
    let lineID: UUID
    let kind: Kind

    enum Kind: Equatable, Sendable {
        case snapshotChanged(KearsLineSnapshot)
        case connected
        case disconnected
        case simStateChanged(KearsSIMState)
        case signalChanged(Int)
        case outgoingCall(number: String, date: Date)
        case incomingCall(number: String, date: Date)
        case callConnected(number: String)
        case callEnded(number: String, date: Date, unexpectedly: Bool)
        case smsSent(number: String, body: String, date: Date)
        case smsReceived(number: String, body: String, date: Date)
        case profileChanged(UUID)
        case operationFailed(String)
    }
}

enum KearsMockFailureScenario: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case offline
    case noSignal
    case simAbsent
    case pinLocked
    case smsFailure
    case profileFailure
    case callDrop

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "正常"
        case .offline: return "设备拔出/离线"
        case .noSignal: return "无信号"
        case .simAbsent: return "SIM 未插入"
        case .pinLocked: return "SIM PIN 锁定"
        case .smsFailure: return "短信发送失败"
        case .profileFailure: return "Profile 切换失败"
        case .callDrop: return "通话异常中断"
        }
    }

    var detail: String {
        switch self {
        case .none: return "线路按正常状态运行。"
        case .offline: return "模拟 USB 模组被拔出。"
        case .noSignal: return "线路在线，但没有蜂窝信号。"
        case .simAbsent: return "模块在线，但检测不到 SIM。"
        case .pinLocked: return "SIM 需要输入 PIN 后才能使用。"
        case .smsFailure: return "拨号正常，但所有短信发送都会失败。"
        case .profileFailure: return "BeeSIM Profile 切换会返回失败。"
        case .callDrop: return "拨号接通后会自动异常挂断。"
        }
    }
}

enum KearsModemError: LocalizedError, Equatable {
    case lineUnavailable
    case noSignal
    case simUnavailable
    case simPINLocked
    case invalidNumber
    case emptyMessage
    case unsupportedFeature
    case profileNotFound
    case simulatedFailure(String)
    case hardwareFailure(String)

    var errorDescription: String? {
        switch self {
        case .lineUnavailable: return "当前线路不可用。"
        case .noSignal: return "当前线路没有蜂窝信号。"
        case .simUnavailable: return "当前线路没有检测到 SIM 卡。"
        case .simPINLocked: return "SIM 卡已被 PIN 锁定。"
        case .invalidNumber: return "请输入有效的电话号码。"
        case .emptyMessage: return "短信内容不能为空。"
        case .unsupportedFeature: return "当前模组不支持此功能。"
        case .profileNotFound: return "没有找到要切换的 eSIM Profile。"
        case .simulatedFailure(let message): return message
        case .hardwareFailure(let message): return message
        }
    }
}
