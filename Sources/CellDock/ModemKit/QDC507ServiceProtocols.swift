import Foundation

protocol QDC507ModemServiceProtocol: AnyObject {
    var onSnapshot: ((ModemSnapshot) -> Void)? { get set }
    var onMessages: (([SMSMessage], Bool) -> Void)? { get set }
    var onCallSnapshot: ((CallSnapshot) -> Void)? { get set }

    func start()
    func refresh()
    func shutdown(completion: @escaping (Bool) -> Void)
    func dial(_ rawNumber: String, completion: @escaping (ModemActionResult) -> Void)
    func answerCall(completion: @escaping (ModemActionResult) -> Void)
    func hangUp(completion: @escaping (ModemActionResult) -> Void)
    func sendMessage(
        to destination: String,
        body: String,
        completion: @escaping (SMSMessageSendResult) -> Void
    )
}

protocol QDC507EUICCServiceProtocol: AnyObject {
    var onSnapshot: ((EUICCSnapshot) -> Void)? { get set }

    func detect()
    func refresh()
    func enable(profile: ESIMProfile)
}
