import AppKit
import SwiftUI

private enum KearsWorkbenchSection: String, CaseIterable, Identifiable {
    case phone
    case messages
    case recordings
    case lines
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .phone: return "电话"
        case .messages: return "短信"
        case .recordings: return "录音"
        case .lines: return "线路"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .phone: return "phone"
        case .messages: return "message"
        case .recordings: return "waveform"
        case .lines: return "simcard.2"
        case .settings: return "gearshape"
        }
    }
}

struct KearsWorkbenchView: View {
    @ObservedObject var store: KearsMockLabStore
    @State private var selection: KearsWorkbenchSection? = .lines

    var body: some View {
        NavigationSplitView {
            List(KearsWorkbenchSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.icon)
                    .tag(section)
                    .padding(.vertical, 3)
            }
            .safeAreaInset(edge: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("KEARS CellDock")
                        .font(.title2.bold())
                    Label(
                        store.runtimeMode.displayName,
                        systemImage: store.runtimeMode == .mock ? "hammer.fill" : "wrench.and.screwdriver.fill"
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 240)
        } detail: {
            Group {
                switch selection ?? .lines {
                case .phone: KearsPhonePage(store: store)
                case .messages: KearsMessagesPage(store: store)
                case .recordings: KearsRecordingsPage(store: store)
                case .lines: KearsLinesPage(store: store)
                case .settings: KearsSettingsPage(store: store)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                    Text(store.activityMessage)
                        .lineLimit(1)
                    Spacer()
                    Text(store.runtimeMode == .mock ? "NO HARDWARE" : "HARDWARE LAB · MANUAL CONNECT")
                        .font(.caption2.monospaced().weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(.bar)
            }
        }
        .frame(minWidth: 840, minHeight: 580)
        .onAppear {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }
}

private struct KearsPageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.largeTitle.bold())
            Text(subtitle).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct KearsLinePicker: View {
    @ObservedObject var store: KearsMockLabStore

    var body: some View {
        Picker("使用线路", selection: $store.selectedLineID) {
            ForEach(store.lines) { line in
                Text("\(line.displayName) · \(line.family.rawValue)")
                    .tag(line.id)
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 300)
    }
}

private struct KearsPhonePage: View {
    @ObservedObject var store: KearsMockLabStore
    @State private var number = "10086"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                KearsPageHeader(
                    title: "电话",
                    subtitle: store.runtimeMode == .mock
                        ? "模拟拨号、来电、接听与挂断流程。"
                        : "硬件适配预览；只有手动连接线路后才会发送通话指令。"
                )
                KearsLinePicker(store: store)

                if let activeCall = store.activeCall, let activeNumber = activeCall.call.number {
                    VStack(spacing: 16) {
                        Image(systemName: activeCall.call.phase == .incoming ? "phone.arrow.down.left.fill" : "phone.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.green)
                        Text(activeCall.call.phase == .incoming ? "模拟来电" : "模拟通话中")
                            .font(.headline)
                        Text(activeNumber).font(.title2.monospacedDigit())
                        Text(store.lineName(for: activeCall.lineID)).foregroundStyle(.secondary)
                        HStack {
                            if activeCall.call.phase == .incoming {
                                Button("接听") { Task { await store.answerCall() } }
                                    .buttonStyle(.borderedProminent)
                            }
                            Button("挂断") { Task { await store.hangUp() } }
                                .buttonStyle(.bordered)
                                .tint(.red)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        TextField("电话号码", text: $number)
                            .textFieldStyle(.roundedBorder)
                            .font(.title2.monospacedDigit())
                        HStack {
                            Button(store.selectedLine.isMock ? "模拟拨号" : "拨号", systemImage: "phone.fill") {
                                Task { await store.dial(number) }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("注入模拟来电", systemImage: "phone.arrow.down.left") {
                                store.simulateIncomingCall()
                            }
                            .buttonStyle(.bordered)
                            .disabled(!store.selectedLine.isMock)
                        }
                    }
                    .padding(22)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                }

                if !store.calls.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("最近模拟通话").font(.headline)
                        ForEach(store.calls.prefix(5)) { call in
                            HStack {
                                Image(systemName: call.isIncoming ? "phone.arrow.down.left" : "phone.arrow.up.right")
                                VStack(alignment: .leading) {
                                    Text(call.number)
                                    Text(store.lineName(for: call.lineID))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(call.startedAt, style: .time).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .padding(28)
        }
    }
}

private struct KearsMessagesPage: View {
    @ObservedObject var store: KearsMockLabStore
    @State private var recipient = "10010"
    @State private var messageBody = "这是一条 KEARS CellDock 模拟短信。"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            KearsPageHeader(
                title: "短信",
                subtitle: store.runtimeMode == .mock
                    ? "在任意 Mock 线路上模拟收发短信与验证码。"
                    : "硬件适配预览；只有手动连接线路后才会发送短信。"
            )
            KearsLinePicker(store: store)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("新短信").font(.headline)
                    TextField("收件人", text: $recipient)
                    TextEditor(text: $messageBody)
                        .font(.body)
                        .frame(minHeight: 110)
                        .padding(6)
                        .background(.background, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
                    HStack {
                        Button(store.selectedLine.isMock ? "模拟发送" : "发送", systemImage: "paperplane.fill") {
                            Task { await store.sendMessage(to: recipient, body: messageBody) }
                        }
                        .buttonStyle(.borderedProminent)
                        Button("注入收件", systemImage: "tray.and.arrow.down") {
                            store.simulateIncomingMessage()
                        }
                        .disabled(!store.selectedLine.isMock)
                    }
                }
                .frame(width: 300)
                .padding(18)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))

                List(store.selectedLineMessages) { message in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(message.address, systemImage: message.isIncoming ? "arrow.down.left" : "arrow.up.right")
                                .font(.headline)
                            Spacer()
                            Text(message.date, style: .time)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(message.body)
                        Text(message.isIncoming ? "收到" : "已发送")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
                .overlay {
                    if store.selectedLineMessages.isEmpty {
                        ContentUnavailableView("没有短信", systemImage: "message", description: Text("发送或注入一条模拟短信。"))
                    }
                }
            }
        }
        .padding(28)
    }
}

private struct KearsRecordingsPage: View {
    @ObservedObject var store: KearsMockLabStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            KearsPageHeader(title: "录音", subtitle: "挂断模拟通话后自动生成占位录音记录。")
            if store.recordings.isEmpty {
                ContentUnavailableView(
                    "还没有模拟录音",
                    systemImage: "waveform",
                    description: Text("先完成一通模拟电话；真实音频接入会在硬件阶段实现。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(store.recordings) { recording in
                    HStack(spacing: 14) {
                        Image(systemName: "waveform.circle.fill").font(.title2).foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(recording.number).font(.headline)
                            Text("\(store.lineName(for: recording.lineID)) · \(Int(recording.duration)) 秒")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(recording.date, style: .time).foregroundStyle(.secondary)
                        Button("播放") {}
                            .disabled(true)
                            .help("Mock 阶段只有录音元数据，不生成真实音频")
                    }
                    .padding(.vertical, 7)
                }
            }
        }
        .padding(28)
    }
}

private struct KearsLinesPage: View {
    @ObservedObject var store: KearsMockLabStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                KearsPageHeader(
                    title: "线路",
                    subtitle: store.runtimeMode == .mock
                        ? "预置 BeeSIM / DJI、联通 / EC20、电信 / EC20 三条线路。"
                        : "三个硬件 Adapter 已载入，但不会自动连接真实设备。"
                )
                HStack(alignment: .top, spacing: 14) {
                    ForEach(store.lines) { line in
                        Button {
                            store.selectLine(line.id)
                        } label: {
                            KearsLineCard(line: line, isSelected: store.selectedLineID == line.id)
                        }
                        .buttonStyle(.plain)
                    }
                }

                let line = store.selectedLine
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line.displayName).font(.title2.bold())
                            Text(line.isMock ? "\(line.family.rawValue) Mock Adapter" : "\(line.family.rawValue) Hardware Adapter")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(line.isMock ? "MOCK" : "HARDWARE")
                            .font(.caption.monospaced().weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.orange.opacity(0.16), in: Capsule())
                    }

                    LabeledContent("号码", value: line.phoneNumber)
                    LabeledContent("运营商", value: line.carrier)
                    LabeledContent("模组", value: line.family.rawValue)
                    LabeledContent("SIM", value: store.selectedSIMState.displayName)
                    LabeledContent("状态", value: line.state.displayName)
                }
                .padding(20)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))

                if line.isMock {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("故障模拟").font(.title3.bold())
                        Picker(
                            "场景",
                            selection: Binding(
                                get: { store.selectedFailureScenario },
                                set: { store.setFailureScenario($0) }
                            )
                        ) {
                            ForEach(KearsMockFailureScenario.allCases) { scenario in
                                Text(scenario.displayName).tag(scenario)
                            }
                        }
                        .pickerStyle(.menu)
                        Text(store.selectedFailureScenario.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if line.state == .offline {
                            Button("模拟重新连接", systemImage: "arrow.clockwise") {
                                Task { await store.reconnectSelectedLine() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(20)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("手动硬件连接").font(.title3.bold())
                        Text("仅点击下面按钮时才尝试连接。EC20 当前未配置串口，因此会安全地保持离线。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("尝试连接所选设备", systemImage: "cable.connector") {
                            Task { await store.reconnectSelectedLine() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(20)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                }

                if line.supportsESIM {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("BeeSIM Profiles").font(.title3.bold())
                        Text(line.isMock
                            ? "切换过程完全由 MockModem 模拟，不发送 APDU 或 AT 指令。"
                            : "真实 Profile 切换只会在手动连接 QDC507 后执行。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(store.selectedProfiles) { profile in
                            HStack {
                                Image(systemName: store.selectedActiveProfileID == profile.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(store.selectedActiveProfileID == profile.id ? .green : .secondary)
                                VStack(alignment: .leading) {
                                    Text(profile.name).font(.headline)
                                    Text("\(profile.carrier) · \(profile.countryCode)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(store.selectedActiveProfileID == profile.id ? "当前" : (line.isMock ? "模拟切换" : "切换")) {
                                    Task { await store.activateProfile(profile.id) }
                                }
                                .disabled(store.selectedActiveProfileID == profile.id || line.state == .switchingProfile)
                            }
                            .padding(12)
                            .background(.background, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(20)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(28)
        }
    }
}

private struct KearsLineCard: View {
    let line: KearsLineSnapshot
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: line.family == .qdc507 ? "antenna.radiowaves.left.and.right" : "simcard")
                    .font(.title2)
                Spacer()
                Circle()
                    .fill(line.state == .ready ? .green : .orange)
                    .frame(width: 9, height: 9)
            }
            Text(line.displayName).font(.headline)
            Text(line.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 3) {
                ForEach(1...4, id: \.self) { bar in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(bar <= line.signalBars ? Color.accentColor : Color.secondary.opacity(0.2))
                        .frame(width: 4, height: CGFloat(5 + bar * 3))
                }
                Text(line.state.displayName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2))
    }
}

struct KearsSettingsPage: View {
    @ObservedObject var store: KearsMockLabStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                KearsPageHeader(title: "设置", subtitle: "开发模式、安全开关与项目来源信息。")
                GroupBox("运行模式") {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledContent("当前模式", value: store.runtimeMode.displayName)
                        if store.runtimeMode == .mock {
                            Text("硬件适配预览只加载三个离线 Adapter，不扫描 USB、不打开串口，也不发送 AT/APDU 指令。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("进入硬件适配预览", systemImage: "wrench.and.screwdriver") {
                                store.enterHardwareLabPreview()
                            }
                        } else {
                            Text("所有真实连接都必须在线路页面手动触发。返回 Mock 时会先断开已连接的 Adapter。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("安全返回 Mock 模式", systemImage: "arrow.uturn.backward") {
                                Task { await store.returnToMockWorkbench() }
                            }
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox("模拟行为") {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("通话结束后生成模拟录音记录", isOn: $store.automaticallyRecordCalls)
                        LabeledContent("硬件访问", value: store.runtimeMode == .mock ? "不需要" : "仅手动连接")
                        LabeledContent("已注册线路", value: "\(store.lines.count)")
                        LabeledContent("状态保存", value: "已启用")
                        Text(store.persistenceFilePath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Button("重置全部模拟数据", role: .destructive) { store.reset() }
                            .disabled(store.runtimeMode != .mock)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox("项目来源") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("主线：celldock/celldock-for-mac")
                        Text("硬件模式参考：imbbbbb/celldock-for-mac")
                        Text("第三方许可：docs/THIRD_PARTY_NOTICES.md")
                    }
                    .font(.callout)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(28)
        }
    }
}

private extension KearsLineState {
    var displayName: String {
        switch self {
        case .offline: return "离线"
        case .connecting: return "连接中"
        case .ready: return "就绪"
        case .switchingProfile: return "切换 Profile"
        case .error: return "异常"
        }
    }
}
