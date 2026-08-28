import Combine
import Foundation

/// Owns modem adapters and forwards their events through one stable stream.
/// The registry deliberately stores protocol existentials so future QDC507 and
/// EC20 adapters can coexist with MockModem without changing the UI layer.
@MainActor
final class ModemRegistry: ObservableObject {
    @Published private(set) var lineSnapshots: [KearsLineSnapshot] = []

    private var adapters: [UUID: any ModemProtocol] = [:]
    private var orderedIDs: [UUID] = []
    private var subscriptions: [UUID: AnyCancellable] = [:]
    private let eventSubject = PassthroughSubject<KearsModemEvent, Never>()

    var events: AnyPublisher<KearsModemEvent, Never> {
        eventSubject.eraseToAnyPublisher()
    }

    init(adapters: [any ModemProtocol] = []) {
        for adapter in adapters {
            register(adapter)
        }
    }

    func register(_ adapter: any ModemProtocol) {
        let id = adapter.id
        if adapters[id] == nil {
            orderedIDs.append(id)
        }
        adapters[id] = adapter
        subscriptions[id] = adapter.events.sink { [weak self] event in
            guard let self else { return }
            self.refreshSnapshots()
            self.eventSubject.send(event)
        }
        refreshSnapshots()
    }

    @discardableResult
    func unregister(id: UUID) -> (any ModemProtocol)? {
        subscriptions[id] = nil
        orderedIDs.removeAll { $0 == id }
        let removed = adapters.removeValue(forKey: id)
        refreshSnapshots()
        if removed != nil {
            eventSubject.send(KearsModemEvent(lineID: id, kind: .disconnected))
        }
        return removed
    }

    func adapter(id: UUID) -> (any ModemProtocol)? {
        adapters[id]
    }

    func replaceAll(with newAdapters: [any ModemProtocol]) {
        subscriptions.removeAll()
        adapters.removeAll()
        orderedIDs.removeAll()
        for adapter in newAdapters {
            register(adapter)
        }
    }

    private func refreshSnapshots() {
        lineSnapshots = orderedIDs.compactMap { adapters[$0]?.snapshot }
    }
}
