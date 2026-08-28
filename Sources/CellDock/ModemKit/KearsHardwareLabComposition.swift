import Foundation

extension KearsMockLabStore {
    /// Replaces the three simulated adapters with disconnected hardware
    /// adapters. This only constructs objects; it does not scan USB, open a
    /// serial port, or send AT/APDU commands.
    func enterHardwareLabPreview() {
        let adapters: [any ModemProtocol] = [
            KearsHardwareAdapterFactory.makeQDC507(
                displayName: "BeeSIM / DJI"
            ),
            EC20Adapter(
                slot: 1,
                displayName: "中国联通",
                expectedCarrier: "China Unicom"
            ),
            EC20Adapter(
                slot: 2,
                displayName: "中国电信",
                expectedCarrier: "China Telecom"
            )
        ]
        runtimeMode = .hardwareLab
        registry.replaceAll(with: adapters)
        if let first = registry.lineSnapshots.first {
            selectedLineID = first.id
        }
        activityMessage = "已载入三个离线硬件 Adapter；尚未扫描或连接设备。"
    }

    func returnToMockWorkbench() async {
        for line in lines where !line.isMock {
            await registry.adapter(id: line.id)?.disconnect()
        }
        let modems = MockModem.presets()
        runtimeMode = .mock
        registry.replaceAll(with: modems.map { $0 as any ModemProtocol })
        selectedLineID = modems[0].id
        activityMessage = "已安全断开硬件 Adapter，并恢复三条 Mock 线路。"
    }
}
