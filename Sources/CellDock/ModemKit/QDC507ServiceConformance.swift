import Foundation

extension ModemService: QDC507ModemServiceProtocol {}
extension EUICCService: QDC507EUICCServiceProtocol {}

extension QDC507Adapter {
    convenience init(locationID: UInt32? = nil, displayName: String = "BeeSIM") {
        let modemService = ModemService(locationID: locationID)
        let euiccService = EUICCService(modemService: modemService)
        self.init(
            id: QDC507AdapterMapper.lineID(locationID: locationID),
            displayName: displayName,
            modemService: modemService,
            euiccService: euiccService
        )
    }
}

enum KearsHardwareAdapterFactory {
    @MainActor
    static func makeQDC507(
        locationID: UInt32? = nil,
        displayName: String = "BeeSIM"
    ) -> QDC507Adapter {
        QDC507Adapter(locationID: locationID, displayName: displayName)
    }
}

extension ModemRegistry {
    @discardableResult
    func registerQDC507(
        locationID: UInt32? = nil,
        displayName: String = "BeeSIM"
    ) -> QDC507Adapter {
        let adapter = KearsHardwareAdapterFactory.makeQDC507(
            locationID: locationID,
            displayName: displayName
        )
        register(adapter)
        return adapter
    }
}

extension KearsMockLabStore {
    /// Hardware composition hook for the next phase. Registration is harmless;
    /// the adapter does not touch USB until its `connect()` method is called.
    @discardableResult
    func attachQDC507Adapter(
        locationID: UInt32? = nil,
        displayName: String = "BeeSIM Hardware"
    ) -> QDC507Adapter {
        let adapter = registry.registerQDC507(
            locationID: locationID,
            displayName: displayName
        )
        activityMessage = "已注册 QDC507 Adapter 骨架，尚未连接真实硬件。"
        return adapter
    }
}
