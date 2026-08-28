import Combine
import Foundation

/// Bridges the existing, hardware-tested QDC507 services into ModemProtocol.
/// It owns its service callbacks, so it should use a dedicated ModemService
/// instance rather than one already managed by AppState.
@MainActor
final class QDC507Adapter: ObservableObject, Identifiable, ModemProtocol {
    let id: UUID
    @Published private(set) var snapshot: KearsLineSnapshot
    @Published private(set) var profiles: [KearsESIMProfile] = []
    @Published private(set) var activeProfileID: UUID?
    @Published private(set) var simState: KearsSIMState = .unknown
    @Published private(set) var callSnapshot: KearsCallSnapshot = .idle

    private let displayName: String
    private let modemService: any QDC507ModemServiceProtocol
    private let euiccService: (any QDC507EUICCServiceProtocol)?
    private let eventSubject = PassthroughSubject<KearsModemEvent, Never>()
    private var nativeModemSnapshot = ModemSnapshot()
    private var nativeCallSnapshot = CallSnapshot()
    private var nativeEUICCSnapshot = EUICCSnapshot.empty
    private var isStarted = false
    private var didRequestEUICCDetection = false
    private var pendingProfileActivation: PendingProfileActivation?
    private var profileTimeoutTask: Task<Void, Never>?

    private struct PendingProfileActivation {
        let profileID: UUID
        let continuation: CheckedContinuation<Void, Error>
    }

    var events: AnyPublisher<KearsModemEvent, Never> {
        eventSubject.eraseToAnyPublisher()
    }

    init(
        id: UUID,
        displayName: String = "BeeSIM",
        modemService: any QDC507ModemServiceProtocol,
        euiccService: (any QDC507EUICCServiceProtocol)? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.modemService = modemService
        self.euiccService = euiccService
        snapshot = QDC507AdapterMapper.lineSnapshot(
            id: id,
            displayName: displayName,
            modem: nativeModemSnapshot,
            euicc: nativeEUICCSnapshot
        )
        configureCallbacks()
    }

    func connect() async {
        guard !isStarted else {
            modemService.refresh()
            return
        }
        isStarted = true
        snapshot.state = .connecting
        emit(.snapshotChanged(snapshot))
        modemService.start()
    }

    func disconnect() async {
        guard isStarted else {
            transitionToDisconnected()
            return
        }
        await withCheckedContinuation { continuation in
            modemService.shutdown { [weak self] _ in
                self?.isStarted = false
                self?.transitionToDisconnected()
                continuation.resume()
            }
        }
    }

    func dial(_ number: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            modemService.dial(number) { result in
                continuation.resume(with: Self.result(from: result))
            }
        }
    }

    func answer() async throws {
        try await withCheckedThrowingContinuation { continuation in
            modemService.answerCall { result in
                continuation.resume(with: Self.result(from: result))
            }
        }
    }

    func hangUp() async {
        await withCheckedContinuation { continuation in
            modemService.hangUp { [weak self] result in
                if case .failure(let message) = result {
                    self?.emit(.operationFailed(message))
                }
                continuation.resume()
            }
        }
    }

    func sendSMS(to number: String, body: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            modemService.sendMessage(to: number, body: body) { [weak self] result in
                switch result {
                case .success:
                    self?.emit(.smsSent(number: number, body: body, date: Date()))
                    continuation.resume()
                case .failure(let message, _):
                    self?.emit(.operationFailed(message))
                    continuation.resume(throwing: KearsModemError.hardwareFailure(message))
                }
            }
        }
    }

    func activateProfile(_ profileID: UUID) async throws {
        guard pendingProfileActivation == nil else {
            throw KearsModemError.hardwareFailure("另一项 eSIM 操作仍在进行。")
        }
        guard let euiccService else { throw KearsModemError.unsupportedFeature }
        guard let nativeProfile = nativeEUICCSnapshot.profiles.first(where: {
            QDC507AdapterMapper.profileID(iccid: $0.iccid) == profileID
        }) else {
            throw KearsModemError.profileNotFound
        }

        try await withCheckedThrowingContinuation { continuation in
            pendingProfileActivation = PendingProfileActivation(
                profileID: profileID,
                continuation: continuation
            )
            profileTimeoutTask?.cancel()
            profileTimeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                guard !Task.isCancelled else { return }
                self?.finishProfileActivation(
                    .failure(KearsModemError.hardwareFailure("eSIM Profile 切换超时。"))
                )
            }
            euiccService.enable(profile: nativeProfile)
        }
    }

    func refreshHardwareState() {
        modemService.refresh()
        if nativeEUICCSnapshot.cardKind == .unknown {
            euiccService?.detect()
        } else {
            euiccService?.refresh()
        }
    }

    private func configureCallbacks() {
        modemService.onSnapshot = { [weak self] value in self?.handleModemSnapshot(value) }
        modemService.onMessages = { [weak self] messages, isInitial in
            self?.handleMessages(messages, isInitial: isInitial)
        }
        modemService.onCallSnapshot = { [weak self] value in self?.handleCallSnapshot(value) }
        euiccService?.onSnapshot = { [weak self] value in self?.handleEUICCSnapshot(value) }
    }

    private func handleModemSnapshot(_ value: ModemSnapshot) {
        let previous = snapshot
        let previousSIMState = simState
        nativeModemSnapshot = value
        simState = QDC507AdapterMapper.simState(value.simState)
        snapshot = QDC507AdapterMapper.lineSnapshot(
            id: id,
            displayName: displayName,
            modem: value,
            euicc: nativeEUICCSnapshot
        )

        if previous.state != snapshot.state {
            switch snapshot.state {
            case .ready: emit(.connected)
            case .offline: emit(.disconnected)
            case .connecting, .switchingProfile, .error: break
            }
        }
        if previousSIMState != simState {
            emit(.simStateChanged(simState))
        }
        if previous.signalBars != snapshot.signalBars {
            emit(.signalChanged(snapshot.signalBars))
        }
        if previous != snapshot {
            emit(.snapshotChanged(snapshot))
        }

        if snapshot.state == .ready,
           !didRequestEUICCDetection,
           nativeEUICCSnapshot.cardKind == .unknown {
            didRequestEUICCDetection = true
            euiccService?.detect()
        } else if snapshot.state == .offline {
            didRequestEUICCDetection = false
        }
    }

    private func handleMessages(_ messages: [SMSMessage], isInitial: Bool) {
        guard !isInitial else { return }
        for message in messages where !message.isOutgoing {
            emit(.smsReceived(
                number: message.peerAddress,
                body: message.body,
                date: message.timestamp
            ))
        }
    }

    private func handleCallSnapshot(_ value: CallSnapshot) {
        let previousNative = nativeCallSnapshot
        let previous = callSnapshot
        nativeCallSnapshot = value
        callSnapshot = QDC507AdapterMapper.callSnapshot(value)
        let number = value.number ?? previousNative.number ?? "未知号码"

        if callSnapshot.phase == .incoming, previous.phase != .incoming {
            emit(.incomingCall(number: number, date: value.startedAt ?? Date()))
        } else if callSnapshot.phase == .dialing, previous.phase == .idle {
            emit(.outgoingCall(number: number, date: value.startedAt ?? Date()))
        }
        if callSnapshot.phase == .connected, previous.phase != .connected {
            emit(.callConnected(number: number))
        }
        if previous.phase != .idle, callSnapshot.phase == .idle {
            let unexpectedly = value.lastEndReason == .deviceDisconnected || value.lastEndReason == .failed
            emit(.callEnded(number: number, date: Date(), unexpectedly: unexpectedly))
        }
        objectWillChange.send()
    }

    private func handleEUICCSnapshot(_ value: EUICCSnapshot) {
        nativeEUICCSnapshot = value
        profiles = QDC507AdapterMapper.profiles(value)
        let previousActiveProfileID = activeProfileID
        activeProfileID = QDC507AdapterMapper.activeProfileID(value)
        let previousSnapshot = snapshot
        snapshot = QDC507AdapterMapper.lineSnapshot(
            id: id,
            displayName: displayName,
            modem: nativeModemSnapshot,
            euicc: value
        )
        if previousSnapshot != snapshot {
            emit(.snapshotChanged(snapshot))
        }
        if activeProfileID != previousActiveProfileID, let activeProfileID {
            emit(.profileChanged(activeProfileID))
        }

        guard let pending = pendingProfileActivation, !value.operation.isBusy else { return }
        if let error = value.lastError {
            finishProfileActivation(.failure(KearsModemError.hardwareFailure(error)))
        } else if activeProfileID == pending.profileID {
            finishProfileActivation(.success(()))
        } else {
            finishProfileActivation(.failure(KearsModemError.hardwareFailure(
                "模块未确认目标 eSIM Profile 已启用。"
            )))
        }
    }

    private func finishProfileActivation(_ result: Result<Void, Error>) {
        guard let pending = pendingProfileActivation else { return }
        pendingProfileActivation = nil
        profileTimeoutTask?.cancel()
        profileTimeoutTask = nil
        if case .failure(let error) = result {
            emit(.operationFailed(error.localizedDescription))
        }
        pending.continuation.resume(with: result)
    }

    private func transitionToDisconnected() {
        let wasDisconnected = snapshot.state == .offline
        nativeModemSnapshot = ModemSnapshot()
        nativeCallSnapshot = CallSnapshot()
        snapshot = QDC507AdapterMapper.lineSnapshot(
            id: id,
            displayName: displayName,
            modem: nativeModemSnapshot,
            euicc: nativeEUICCSnapshot
        )
        callSnapshot = .idle
        simState = .unknown
        if !wasDisconnected { emit(.disconnected) }
        emit(.snapshotChanged(snapshot))
    }

    private func emit(_ kind: KearsModemEvent.Kind) {
        eventSubject.send(KearsModemEvent(lineID: id, kind: kind))
    }

    private static func result(from value: ModemActionResult) -> Result<Void, Error> {
        switch value {
        case .success: return .success(())
        case .failure(let message): return .failure(KearsModemError.hardwareFailure(message))
        }
    }
}
