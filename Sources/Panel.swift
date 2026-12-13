import SwiftUI

private let accent = Color(red: 0.28, green: 0.36, blue: 0.88)

private func settings(_ url: String) {
    if let link = URL(string: "x-apple.systempreferences:" + url) {
        NSWorkspace.shared.open(link)
    }
}

struct Fader: View {
    let label: String
    let value: Int
    var limit = 100
    var tint = accent
    let set: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 14)
                let progress = Scale.position(value, limit: limit)
                let position = width * min(1,max(0,progress))
                ZStack(alignment: .leading) {
                    Capsule().fill(.secondary.opacity(0.16)).frame(height: 6)
                    Capsule().fill(tint).frame(width: min(position+7, width+14), height: 6)
                    if limit > 100 {
                        if value > 100 {
                            Capsule().fill(.orange).frame(width: position-width/2, height: 6)
                                .offset(x: width/2+7)
                        }
                        Capsule().fill(.primary.opacity(0.48)).frame(width: 1.5, height: 12)
                            .offset(x: width/2+6)
                    }
                    Circle().fill(.white).frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.black.opacity(0.14), lineWidth: 0.7))
                        .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                        .offset(x: position)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                    let fraction = min(1, max(0, (event.location.x-7) / width))
                    let newValue = Scale.value(fraction, limit: limit)
                    if newValue != value { set(newValue) }
                })
            }
            .frame(height: 24)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(value)%")
            .accessibilityAdjustableAction { direction in
                set(min(limit, max(0, value + (direction == .increment ? 1 : -1))))
            }
            Text("\(value)%").font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(value > 100 ? Color.orange : Color.primary)
                .frame(width: 46, alignment: .trailing)
        }
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    @State private var pinned = false
    @State private var help = false
    @State private var systemOpen = true

    var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 46, height: 46).padding(-4)
            VStack(alignment: .leading, spacing: 2) {
                Text("调音台").font(.system(size: 20, weight: .bold))
                Text(model.devices.first?.name ?? "正在读取设备…").font(.caption)
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button {
                pinned.toggle()
                NSApp.keyWindow?.level = pinned ? .floating : .normal
            } label: { Image(systemName: pinned ? "pin.fill" : "pin") }
                .buttonStyle(.borderless).help("窗口置顶")
            Toggle("应用混音", isOn: Binding(get: { model.enabled }, set: { _ in model.toggle() }))
                .toggleStyle(.switch).controlSize(.small).fixedSize()
        }
    }

    func deviceRow(_ index: Int, _ title: String, _ icon: String) -> some View {
        let dev = model.devices[index]
        return HStack(spacing: 10) {
            Button {
                model.adjustDevice(index, mute: dev.muted == 1 ? 0 : 1)
            } label: {
                Image(systemName: dev.muted == 1 ? (index == 1 ? "mic.slash.fill" : "speaker.slash.fill") : icon)
                    .frame(width: 24).foregroundStyle(dev.muted == 1 ? .orange : Color.secondary)
            }.buttonStyle(.plain).disabled(dev.muted < 0)
                .help(dev.muted < 0 ? "设备不支持静音开关" : "切换静音")
            Text(title).frame(width: 72, alignment: .leading)
            if dev.volume >= 0 {
                Fader(label: title, value: dev.volume) { model.adjustDevice(index, $0) }
            } else {
                Spacer()
                Text(dev.identifier == 0 ? dev.name : "此设备不支持调节").foregroundStyle(.secondary)
            }
        }.frame(height: 28).help(dev.name)
    }

    var hardware: some View {
        VStack(spacing: 7) {
            HStack {
                Button { systemOpen.toggle() } label: {
                    HStack {
                        Text("系统声音").font(.headline)
                        Image(systemName: systemOpen ? "chevron.up" : "chevron.down").font(.caption)
                    }
                }.buttonStyle(.plain)
                Spacer()
                Button("声音设置 ↗") { settings("com.apple.Sound-Settings.extension") }
                    .buttonStyle(.link).font(.caption)
            }
            if systemOpen {
                if model.devices.count == 2 {
                    deviceRow(0, "总音量", "speaker.wave.2.fill")
                    deviceRow(1, "麦克风", "mic.fill")
                }
                HStack(spacing: 10) {
                    Image(systemName: "bell.fill").frame(width: 24).foregroundStyle(.secondary)
                    Text("提示音").frame(width: 72, alignment: .leading)
                    if model.alertVolume >= 0 {
                        Fader(label: "提示音", value: model.alertVolume, set: model.setAlert)
                    } else {
                        Spacer()
                        Button("前往声音设置调节") { settings("com.apple.Sound-Settings.extension") }
                            .buttonStyle(.link)
                    }
                }.frame(height: 28)
            }
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    func row(_ track: Channel) -> some View {
        let value = model.levels[track.id] ?? 100
        let boosted = model.calling && model.boost == track.id && model.enabled
        return HStack(spacing: 12) {
            if let icon = track.icon {
                Image(nsImage: icon).resizable().frame(width: 38, height: 38)
            } else {
                Image(systemName: "music.note").font(.title2).frame(width: 38, height: 38)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            }
            VStack(spacing: 1) {
                HStack(spacing: 6) {
                    Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        .help(track.title)
                    Spacer(minLength: 1)
                    Circle().fill(track.failed ? .orange : (track.active && model.enabled ? .green : .secondary.opacity(0.4)))
                        .frame(width: 6, height: 6)
                    Text(boosted && track.active && !track.failed ? "\(track.status) · \(track.effective)%" : track.status)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).help(track.status)
                }
                Fader(label: track.title, value: value, limit: 600,
                      tint: track.id == weChat ? .green : accent) { model.set(track.id, $0) }
                    .help("中线为原声，向右可放大至 600% · 峰值保护会限制过响片段")
            }
            Button { model.mute(track.id) } label: {
                Image(systemName: value == 0 ? "speaker.slash.fill" : "speaker.wave.2")
                    .foregroundStyle(value == 0 ? .orange : Color.secondary)
                    .frame(width: 26, height: 28)
            }.buttonStyle(.plain).help(value == 0 ? "取消静音" : "静音")
        }.padding(.vertical, 10).padding(.horizontal, 14)
            .disabled(!model.enabled)
            .contextMenu {
                ForEach([50,100,150,200,300,400,600], id: \.self) { n in
                    Button(n == 100 ? "恢复原声 100%" : "\(n)%") { model.set(track.id, n) }
                }
            }
    }

    var applicationSection: some View {
        VStack(spacing: 9) {
            HStack {
                Text("应用音量").font(.headline)
                Text("原声 100% · 最高 600%").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("恢复原声", action: model.reset).buttonStyle(.link).font(.caption)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.channels) { track in
                        if track.id != model.channels.first?.id { Divider().padding(.leading, 62) }
                        row(track)
                    }
                }
            }.background(.background, in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Text("其他应用播放时自动显示 · 浏览器按整个应用调节")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    var compensation: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "phone.arrow.up.right").foregroundStyle(accent)
                Text("微信通话补偿").fontWeight(.medium)
                Spacer()
                Menu {
                    Button("关闭") { model.setBoost("") }
                    ForEach(model.channels.filter { $0.id != weChat }) { track in
                        Button(track.title) { model.setBoost(track.id) }
                    }
                } label: {
                    Text(model.boost.isEmpty ? "关闭" :
                            (model.channels.first { $0.id == model.boost }?.title ?? "等待应用播放"))
                        .lineLimit(1)
                }.frame(width: 165)
            }
            Text(model.calling && !model.boost.isEmpty && model.enabled ?
                 "微信正在使用麦克风，所选应用已启用补偿。" :
                 "微信使用麦克风时，所选应用音量 ×1.5，最高 600%。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(13).background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    var body: some View {
        VStack(spacing: 15) {
            header
            hardware
            applicationSection
            compensation
            if model.waitingForAudio {
                Text("正在等待系统音频响应。如有录音授权弹窗，请选择允许。")
                    .foregroundStyle(.secondary).font(.caption)
            }
            if !model.error.isEmpty { Text(model.error).foregroundStyle(.orange).font(.caption) }
            HStack(spacing: 12) {
                Button("使用说明", systemImage: "questionmark.circle") { help = true }
                    .popover(isPresented: $help) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("第一次使用").font(.headline)
                            Text("播放声音后拖动应用滑杆，允许 macOS 录制系统音频。音频仅在本机实时调节，不保存、不上传。")
                            Text("如无声，请先关闭应用混音，检查系统录音权限后重新打开调音台。微信和浏览器应使用系统默认输出。")
                            Text("通话补偿根据微信的麦克风活动判断，也可能在发语音时触发。超过 100% 时，显示的是目标增益。峰值保护会限制过响片段。请从小音量试起。")
                            Text("关窗后菜单栏仍可打开。退出会撤销应用混音，系统音量和麦克风设置保持不变。")
                        }.fixedSize(horizontal: false, vertical: true).frame(width: 300).padding(18)
                    }
                Button("录音权限 ↗") { settings("com.apple.preference.security?Privacy_ScreenCapture") }
                Spacer()
                Button("重新连接", systemImage: "arrow.clockwise", action: model.retry)
            }.buttonStyle(.link).font(.caption)
        }.padding(.horizontal, 20).padding(.bottom, 18).padding(.top, 8)
            .frame(minWidth: 460, idealWidth: 490, minHeight: 565, idealHeight: 700)
            .background(Color(nsColor: .windowBackgroundColor)).tint(accent)
    }
}
