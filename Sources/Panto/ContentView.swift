import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: AppSettings

    @State private var library = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                source
                audio
                if settings.details {
                group("Zoom & Controls") {
                    if settings.microphone {
                        row("waveform", "Mic gain", .blue) {
                            Slider(value: $settings.gain, in: 0.1...2, step: 0.05) { Text("Mic gain") }
                                .labelsHidden().frame(width: 158)
                            Text(settings.gain.formatted(.percent.precision(.fractionLength(0))))
                                .monospacedDigit().foregroundStyle(.secondary).frame(width: 54, alignment: .trailing)
                        }
                        separator
                    }
                    row("cursorarrow.click.2", "Zoom on", .indigo) {
                        Picker("Zoom on", selection: $settings.trigger) {
                            ForEach(TriggerMode.allCases) { mode in
                                Text(LocalizedStringKey(mode.title)).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    if settings.trigger != .clicks {
                        separator
                        row("command", "Shortcut", .indigo) {
                            if state.phase == .idle {
                                HotKeyField(combo: $settings.hotKey)
                                    .frame(width: 156, height: 26)
                                    .help("Click and press a shortcut. Press Escape to cancel.")
                            } else { Text(settings.hotKey.label) }
                        }
                    }
                    separator
                    row("plus.magnifyingglass", "Zoom level", .indigo) {
                        Slider(value: $settings.zoom, in: 1.3...3, step: 0.1) { Text("Zoom level") }
                            .labelsHidden()
                            .frame(width: 158)
                        Text(settings.zoom.formatted(.number.precision(.fractionLength(1))) + "×")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                    }
                    separator
                    row("menubar.rectangle", "Controls", .gray) {
                        Picker("Controls", selection: Binding(get: { state.controls }, set: { settings.controls = $0 })) {
                            if state.selectedDisplay?.supportsNotch == true {
                                Text("Notch").tag(AppSettings.Controls.notch)
                            }
                            Text("Floating bar").tag(AppSettings.Controls.floating)
                            Text("Menu bar only").tag(AppSettings.Controls.menu)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                HStack(spacing: 16) {
                    Toggle("Editable cursor", isOn: $settings.editable)
                        .help("Store motion separately. The raw video will have no pointer.")
                    Toggle("Clean desktop", isOn: $state.target.clean)
                        .disabled(state.target.mode == .window || state.target.mode == .application)
                        .help("Exclude desktop icons and Notification Center from display capture.")
                    Toggle("3 s", isOn: $settings.countdownEnabled).help("Countdown")
                }
                .toggleStyle(.checkbox)
                }
                if state.showingPreview {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(.black)
                        if let image = state.preview {
                            Image(decorative: image, scale: 1).resizable().scaledToFit()
                        } else { ProgressView() }
                    }
                    .frame(height: 142)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(state.phase != .idle)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 18)

            if !state.hasScreenPermission || state.screenAccessStuck {
                HStack(spacing: 10) {
                    Image(systemName: "lock.display").foregroundStyle(.orange)
                    Text(state.screenAccessStuck
                         ? "Already allowed Panto, but it still asks? macOS may remember another copy. Reset access, then allow it again."
                         : "Allow Screen Recording in System Settings, then reopen Panto.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if state.screenAccessStuck {
                        Button("Reset & Reopen", action: state.resetScreenAccess).disabled(!state.canOpen)
                    }
                    Button("Settings…") { state.openPrivacy("ScreenCapture") }
                }
                .font(.callout)
                .padding(12)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
            }
            Divider()
            footer
        }
        .frame(width: 582)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refreshEnvironment()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            state.refreshDisplays()
        }
        .task(id: "\(settings.selectedDisplayID ?? 0)-\(state.target.mode.rawValue)-\(state.hasScreenPermission)") {
            await state.updateSources()
        }
        .onDisappear { state.showingPreview = false }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { event in
            if (event.object as? NSWindow)?.identifier?.rawValue == "recorder" { state.showingPreview = false }
        }
        .onChange(of: settings.selectedDisplayID) {
            state.target.choice = nil
            state.target.area = nil
            state.showingPreview = false
        }
        .task(id: "\(state.showingPreview)-\(state.target)-\(state.phase)") { await state.updatePreview() }
        .alert("Panto", isPresented: Binding(get: { state.message != nil }, set: { if !$0 { state.message = nil } })) {
            Button("OK") { state.message = nil }
        } message: { Text(state.message ?? "") }
    }

    private var source: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(CaptureMode.allCases, id: \.self) { mode in
                    let active = mode == state.target.mode
                    Button {
                        guard !active else { return }
                        state.allDisplays = false
                        state.target = CaptureTarget(mode: mode, clean: state.target.clean)
                        state.showingPreview = false
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: mode.symbol).font(.system(size: 21, weight: .medium)).frame(height: 26)
                            Text(LocalizedStringKey(mode.rawValue)).font(.callout.weight(.medium)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                        .foregroundStyle(active ? Color.accentColor : .secondary)
                        .background(active ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
                Divider().frame(height: 34)
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { settings.details.toggle() }
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.title2)
                        .frame(width: 40, height: 40)
                        .background(.primary.opacity(settings.details ? 0.09 : 0.035), in: Circle())
                }.buttonStyle(.plain).help("Recording settings").accessibilityLabel("Recording settings")
            }
            HStack {
                if let display = state.selectedDisplay {
                    Picker("Display", selection: $settings.selectedDisplayID) {
                        ForEach(state.displays) { item in Text(item.name).tag(Optional(item.id)) }
                    }.labelsHidden().frame(maxWidth: 220)
                    if state.target.mode == .display {
                        if state.displays.count > 1 {
                            Toggle("All displays", isOn: $state.allDisplays).toggleStyle(.checkbox)
                        } else {
                            Text("\(String(display.pixelWidth)) × \(String(display.pixelHeight))  ·  60 fps")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    } else if state.target.mode == .area {
                        Button { state.chooseArea() } label: {
                            if let area = state.target.area {
                                Text("\(Int(area.width)) × \(Int(area.height))")
                            } else { Text("Select area…") }
                        }
                    } else {
                        Picker("Source", selection: $state.target.choice) {
                            Text("Choose…").tag(CaptureChoice?.none)
                            ForEach(state.choices) { choice in Text(choice.name).tag(Optional(choice)) }
                        }.labelsHidden()
                        Button { Task { await state.updateSources() } } label: {
                            Image(systemName: "arrow.clockwise")
                        }.buttonStyle(.borderless).help("Refresh sources")
                    }
                } else { Text("No display connected") }
                Spacer(minLength: 2)
                Button { state.showingPreview.toggle() } label: {
                    Image(systemName: state.showingPreview ? "eye.slash" : "eye").font(.title3)
                }.buttonStyle(.borderless).help("Preview").accessibilityLabel("Preview")
                    .disabled(!state.target.ready || !state.hasScreenPermission)
            }
            if state.allDisplays && state.target.mode == .display {
                Text("One file per display. Preview, audio and camera use the selected display.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var audio: some View {
        HStack(spacing: 10) {
            device("Mac audio", "speaker.wave.2.fill", $settings.systemAudio)
            device("Microphone", "mic.fill", $settings.microphone)
            device("Camera", "video.fill", $state.webcam)
        }
    }

    private func device(_ name: LocalizedStringKey, _ icon: String, _ value: Binding<Bool>) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(value.wrappedValue ? Color.accentColor : .secondary)
            if icon == "mic.fill" && value.wrappedValue && state.microphoneDenied {
                Button("Allow access") { state.openPrivacy("Microphone") }.buttonStyle(.link)
            } else { Text(name).font(.callout).lineLimit(1).minimumScaleFactor(0.8) }
            Spacer(minLength: 1)
            Toggle(name, isOn: value).labelsHidden()
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 42)
        .background(value.wrappedValue ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.045),
                    in: RoundedRectangle(cornerRadius: 11))
    }

    private func group<Rows: View>(_ name: LocalizedStringKey, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(.headline).padding(.leading, 3)
            VStack(spacing: 0) { rows() }
                .padding(.vertical, 3)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.58), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.09)))
        }
    }

    private func row<Control: View>(_ icon: String, _ title: LocalizedStringKey, _ tint: Color,
                                    @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 23, height: 23)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)
            Text(title).font(.body)
            Spacer(minLength: 4)
            control()
        }
        .padding(.horizontal, 13)
        .frame(height: 42)
    }

    private var separator: some View { Divider().padding(.leading, 46) }

    private var footer: some View {
        HStack(spacing: 14) {
            Button { library.toggle() } label: {
                Label("Projects", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(.borderless).disabled(!state.canOpen)
            .popover(isPresented: $library) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Recent projects").font(.headline)
                    if state.recent.isEmpty { Text("No projects yet").foregroundStyle(.secondary) }
                    ScrollView {
                        ForEach(state.recent, id: \.self) { path in
                            let url = URL(fileURLWithPath: path)
                            Button { library = false; state.open(url) } label: {
                                HStack {
                                    Image(systemName: "film").foregroundStyle(.indigo)
                                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }
                                .padding(8).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain).help(path)
                            .contextMenu {
                                Button("Remove from Recents") { state.forgetRecent(path) }
                            }
                        }
                    }
                    .frame(height: min(300, CGFloat(state.recent.count) * 44))
                }.padding(16).frame(width: 340)
            }
            Button(action: state.openRecordingsFolder) {
                Label("Recordings", systemImage: "folder").labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help("Open Movies/Panto")
            Button(action: state.openRecording) {
                Label("Open Recording…", systemImage: "film.stack").labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .disabled(!state.canOpen)
            .help("Open Recording…")
            if state.lastURL != nil {
                Button(action: state.revealLast) {
                    Label("Reveal last recording", systemImage: "arrow.up.forward.square").labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help("Reveal last recording in Finder")
            }
            Spacer()
            if case .recording(let date) = state.phase {
                RecordingClock(counter: state.zoomCounter, start: date)
                    .padding(6).background(.black, in: Capsule())
                Button(state.paused ? "Resume" : "Pause", action: state.togglePause)
            }
            Button(action: state.toggle) {
                HStack(spacing: 7) {
                    if state.countdown > 0 { Text(String(state.countdown)).monospacedDigit() } else if state.isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: state.isRecording ? "stop.fill" : "record.circle")
                    }
                    switch state.phase {
                    case .opening: Text("Opening…")
                    case .starting: Text(state.countdown > 0 ? "Cancel" : "Starting…")
                    case .finishing: Text("Saving…")
                    case .recording: Text("Stop & Edit")
                    case .idle: Text(state.hasScreenPermission ? "Start Recording" : "Allow Recording")
                    }
                }
                .font(.body.weight(.semibold))
                .frame(minWidth: 136)
            }
            .buttonStyle(RecordButtonStyle())
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!state.isRecording && !state.canStart && state.countdown == 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.bar)
    }
}

private struct RecordButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 15)
            .frame(height: 34)
            .foregroundStyle(.white)
            .background(Color(red: 0.84, green: 0.13, blue: 0.19).gradient, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.09 : 0)
            .opacity(enabled ? 1 : 0.65)
    }
}

struct MenuBarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Button(state.isRecording ? "Stop and Edit" : "Start Recording", action: state.toggle)
            .disabled(!state.isRecording && !state.canStart)
        Button(state.paused ? "Resume" : "Pause", action: state.togglePause).disabled(!state.isRecording)
        Button("Zoom Now", action: state.manualZoom).disabled(!state.isRecording || state.paused)
        Divider()
        Button("Show Panto", action: state.showWindow)
        Button("Recordings", action: state.openRecordingsFolder)
        if state.lastURL != nil { Button("Reveal Last Recording", action: state.revealLast) }
        Divider()
        Button("Quit Panto") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
