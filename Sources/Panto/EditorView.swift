import SwiftUI
import AVFoundation
// MARK: - Video surface

final class PlayerNSView: NSView {
    private let playerLayer = AVPlayerLayer()

    var player: AVPlayer? {
        didSet {
            playerLayer.player = player
            playerLayer.videoGravity = .resizeAspect
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        playerLayer.backgroundColor = NSColor.black.cgColor
        layer = playerLayer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerNSView {
        let view = PlayerNSView()
        view.player = player
        return view
    }

    func updateNSView(_ nsView: PlayerNSView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

// MARK: - Editor
struct EditorView: View {
    @ObservedObject var model: EditorModel
    @State private var inspector = true

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 12) {
                    preview
                    playback
                }
                .padding(14)
                .background(.primary.opacity(0.045))
                if inspector {
                    Divider()
                    Inspector(model: model)
                        .frame(width: 248)
                        .disabled(!model.canEdit)
                }
            }
            Divider()
            TimelineView(model: model).padding(.horizontal, 16).padding(.top, 10)
            if model.isExporting {
                HStack {
                    Text("Exporting…")
                    ProgressView(value: model.progress)
                    Text(model.progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    Button("Cancel", action: model.cancelExport)
                }
                .frame(height: 34).padding(14)
            } else { controls.padding(14) }
        }
        .frame(minWidth: 820, minHeight: 490)
        .alert("Could not save project", isPresented: Binding(get: { model.saveError != nil }, set: { _ in })) {
            Button("Retry") { model.save() }
            Button("Close without saving", role: .destructive) { model.onClose?() }
        } message: { Text(model.saveError ?? "") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: model.close) { Label("Projects", systemImage: "chevron.backward") }
                .keyboardShortcut(.escape, modifiers: [])
            Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                .truncationMode(.middle).help(model.status)
            Spacer()
            if model.preparing {
                if model.transcribing { ProgressView(value: model.progress).frame(width: 100) }
                else { ProgressView().controlSize(.small) }
                Button("Cancel", action: model.cancelPreparation)
            }
            else {
                Button { model.save() } label: {
                    Label(model.saving ? "Saving…" : "Saved", systemImage: model.saving ? "clock" : "checkmark.circle")
                }.buttonStyle(.borderless).keyboardShortcut("s")
                Button(action: model.togglePreview) {
                    Label(model.previewing ? "Edit" : "Preview", systemImage: model.previewing ? "pencil" : "eye")
                }
            }
            Button { inspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.right").labelStyle(.iconOnly)
            }.help("Inspector")
        }
        .disabled(model.isExporting)
    }

    private var preview: some View {
        GeometryReader { geo in
            let rect = AVMakeRect(aspectRatio: model.size, insideRect: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                PlayerView(player: model.player)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)
                if model.canEdit {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        if let index = model.selected, model.shots.indices.contains(index) {
                            let shot = model.shots[index]
                            if model.currentTime >= shot.start - 0.04 && model.currentTime <= shot.end {
                                Circle().stroke(.white, lineWidth: 2)
                                    .background(.indigo.opacity(0.6), in: Circle())
                                    .shadow(radius: 3)
                                    .frame(width: 22, height: 22)
                                    .position(x: shot.x * rect.width, y: shot.y * rect.height)
                            }
                        }
                    }
                    .frame(width: rect.width, height: rect.height)
                    .contentShape(Rectangle())
                    .onTapGesture { point in
                        model.addShot(at: CGPoint(x: point.x / rect.width, y: point.y / rect.height))
                    }
                    .offset(x: rect.minX, y: rect.minY)
                    .help("Click to add a zoom at the playhead")
                }
            }
        }
        .background(.black)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var playback: some View {
        HStack(spacing: 10) {
            Button(action: model.togglePlay) {
                Label(model.isPlaying ? "Pause" : "Play", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly)
                    .frame(width: 22)
            }
            .keyboardShortcut(.space, modifiers: [])
            .buttonStyle(.borderless)
            Text("\(model.timecode(model.currentTime)) / \(model.timecode(model.playbackDuration))")
                .monospacedDigit()
            Spacer()
            Text(model.previewing ? "Preview with zooms" : "Click the video to add a zoom. Drag a block to move it.")
                .font(.callout).lineLimit(2)
                .foregroundStyle(.secondary)
        }
        .disabled(model.isExporting || model.preparing)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Group {
                Button("Undo", systemImage: "arrow.uturn.backward", action: model.undo)
                    .disabled(!model.canUndo).keyboardShortcut("z").help("Undo zoom edit")
                Button("Redo", systemImage: "arrow.uturn.forward", action: model.redo)
                    .disabled(!model.canRedo).keyboardShortcut("z", modifiers: [.command, .shift]).help("Redo zoom edit")
                Divider().frame(height: 18)
                Button("Add zoom", systemImage: "plus") { model.addShot(at: CGPoint(x: 0.5, y: 0.5)) }
                    .help("Add a centered zoom")
                Button("Delete", systemImage: "trash", action: model.deleteSelected)
                    .disabled(model.selected == nil).keyboardShortcut(.delete, modifiers: []).help("Delete selected zoom")
                Divider().frame(height: 18)
                Menu {
                    Button("Trim before playhead") { model.removeRange(0, model.currentTime) }
                    Button("Trim after playhead") { model.removeRange(model.currentTime, model.duration) }
                    Divider()
                    Button("Set cut start") { model.mark = model.currentTime }
                    Button("Remove to playhead") {
                        if let start = model.mark { model.removeRange(start, model.currentTime) }
                    }.disabled(model.mark == nil)
                    Button("Restore removed video") {
                        model.checkpoint()
                        model.plan.cuts = []
                        model.mark = nil
                    }.disabled(model.plan.cuts.isEmpty)
                } label: { Label("Trim", systemImage: "scissors") }
                .menuStyle(.borderlessButton).fixedSize().labelStyle(.titleAndIcon)
                Spacer()
                Text("Zoom").foregroundStyle(.secondary)
                Slider(value: $model.zoom, in: 1.3...3, step: 0.1) { Text("Zoom") } onEditingChanged: { if $0 { model.checkpoint() } }
                    .labelsHidden()
                    .frame(width: 144)
                Text(model.zoom.formatted(.number.precision(.fractionLength(1))) + "×")
                    .monospacedDigit().frame(width: 40)
            }
            .labelStyle(.iconOnly)
            .disabled(!model.canEdit)

            Button("Export MP4", action: model.export)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.preparing)
                .keyboardShortcut(.return, modifiers: .command)
        }
        .frame(height: 34)
    }
}

struct TimelineView: View {
    @ObservedObject var model: EditorModel
    @State private var dragStart: Double?
    @State private var magnification = 1.0
    @State private var offset = 0.0
    private var visible: Double { model.duration / magnification }
    private var maximum: Double { max(1, model.duration - visible) }
    private var start: Double { min(offset, max(0, model.duration - visible)) }

    private func focus(_ time: Double) {
        offset = max(0, min(time - visible / 2, model.duration - visible))
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Label(model.timecode(model.cuts.length), systemImage: "film")
                    .monospacedDigit()
                if !model.plan.cuts.isEmpty { Text("Red sections are removed").foregroundStyle(.red) }
                Spacer()
                if magnification > 1 {
                    Slider(value: $offset, in: 0...maximum) { Text("Scroll timeline") }.labelsHidden().frame(width: 180)
                    Button { focus(model.sourceTime) } label: { Image(systemName: "scope") }.help("Go to playhead")
                }
                Button { magnification = max(1, magnification / 2); focus(model.sourceTime) } label: {
                    Image(systemName: "minus.magnifyingglass")
                }.disabled(magnification == 1)
                Text(magnification.formatted(.number.precision(.fractionLength(0))) + "×").monospacedDigit()
                Button { magnification = min(max(2, model.duration), magnification * 2); focus(model.sourceTime) } label: {
                    Image(systemName: "plus.magnifyingglass")
                }.disabled(magnification >= max(2, model.duration))
            }
            .font(.callout).controlSize(.small).buttonStyle(.borderless)
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.primary.opacity(0.055)).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                            model.pause()
                            model.seekSource(start + value.location.x / width * visible)
                        })
                    ForEach(0..<10, id: \.self) { tick in
                        let t = start + Double(tick) / 10 * visible
                        Text(visible < 20 ? String(format: "%.2fs", t) : model.timecode(t))
                            .monospacedDigit().font(.caption2).foregroundStyle(.secondary)
                            .offset(x: CGFloat(tick) / 10 * width + 5, y: 4).allowsHitTesting(false)
                    }
                    ForEach(Array(model.shots.enumerated()), id: \.offset) { index, shot in
                        if shot.end >= start && shot.start <= start + visible {
                            shotBar(shot, index: index, width: width)
                        }
                    }
                    ForEach(Array(model.plan.cuts.enumerated()), id: \.offset) { _, span in
                        Rectangle().fill(.red.opacity(0.35)).frame(width: span.length / visible * width)
                            .offset(x: (span.start - start) / visible * width).allowsHitTesting(false)
                    }
                    if let mark = model.mark {
                        Rectangle().fill(.orange).frame(width: 3)
                            .offset(x: (mark - start) / visible * width).allowsHitTesting(false)
                    }
                    Rectangle().fill(.red).frame(width: 2)
                        .overlay(alignment: .top) { Circle().fill(.red).frame(width: 8, height: 8) }
                        .offset(x: (model.sourceTime - start) / visible * (width - 2))
                        .allowsHitTesting(false)
                }
                .coordinateSpace(name: "timeline")
                .clipShape(RoundedRectangle(cornerRadius: 9))
            }.frame(height: 62)
        }
        .onChange(of: model.sourceTime) { _, time in
            if model.isPlaying && (time < start || time > start + visible) { focus(time) }
        }
        .disabled(model.isExporting || model.preparing)
    }

    private func shotBar(_ shot: ZoomShot, index: Int, width: CGFloat) -> some View {
        let startX = (shot.start - start) / visible * width
        let barWidth = max((shot.end - shot.start) / visible * width, 5)
        let selected = model.selected == index
        return RoundedRectangle(cornerRadius: 6)
            .fill(.indigo.opacity(selected ? 1 : 0.52))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(selected ? 0.9 : 0.2), lineWidth: 2))
            .overlay {
                if barWidth > 42 {
                    Image(systemName: "plus.magnifyingglass").foregroundStyle(.white).font(.callout.bold())
                }
            }
            .frame(width: barWidth, height: 36)
            .contentShape(Rectangle())
            .onTapGesture { model.select(index) }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("timeline"))
                .onChanged { value in
                    guard model.canEdit else { return }
                    if dragStart == nil {
                        model.pause()
                        model.checkpoint()
                        dragStart = shot.start
                    }
                    let delta = value.translation.width / width * visible
                    model.moveShot(index, to: (dragStart ?? shot.start) + delta)
                }
                .onEnded { _ in
                    if dragStart != nil { model.select(index) }
                    dragStart = nil
                }
            )
            .accessibilityLabel(Text("Zoom") + Text(" \(index + 1)"))
            .accessibilityValue(model.timecode(shot.start))
            .accessibilityAction { model.select(index) }
            .offset(x: startX, y: 21)
    }
}
