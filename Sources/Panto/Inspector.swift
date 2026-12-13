import SwiftUI

struct Inspector: View {
    @ObservedObject var model: EditorModel

    private func binding<T>(_ path: WritableKeyPath<EditPlan, T>) -> Binding<T> {
        Binding(get: { model.plan[keyPath: path] }, set: { value in
            model.checkpoint()
            model.plan[keyPath: path] = value
        })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                if let index = model.selected, model.shots.indices.contains(index) {
                    shot(index)
                    Divider()
                }
                Picker("Motion", selection: Binding(get: { model.plan.motionProfile ?? .natural }, set: { profile in
                    model.checkpoint()
                    model.plan.motionProfile = profile
                })) {
                    ForEach(MotionProfile.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                if model.audioTrackCount == 2 {
                    Toggle("Lower Mac audio during speech", isOn: Binding(get: { model.plan.ducking ?? false }, set: {
                        model.checkpoint()
                        model.plan.ducking = $0
                    })).help("Use track 2 as narration and reduce track 1 while speaking.")
                }
                Divider()
                Label("Canvas", systemImage: "rectangle.inset.filled").font(.headline)
                Picker("Format", selection: binding(\.preset)) {
                    ForEach(ExportPreset.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }.labelsHidden()
                Picker("Background", selection: binding(\.background)) {
                    ForEach(Backdrop.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                slider("Padding", $model.plan.inset, 0...0.18)
                slider("Corners", $model.plan.corner, 0...0.12)
                Toggle("Shadow", isOn: binding(\.shadow))
                if !model.metadata.path.isEmpty {
                    Divider()
                    Label("Cursor", systemImage: "cursorarrow").font(.headline)
                    Picker("Style", selection: binding(\.pointer)) {
                        ForEach(PointerStyle.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    slider("Size", $model.plan.pointerSize, 0.6...3)
                    Toggle("Smooth motion", isOn: binding(\.smoothing)).disabled(model.plan.motionProfile == .off)
                    Toggle("Hide when idle", isOn: binding(\.autoHide))
                    Toggle("Click rings", isOn: binding(\.ripple))
                }
                if model.metadata.cameraFile != nil {
                    Divider()
                    Toggle("Camera", isOn: binding(\.cameraVisible))
                    slider("Size", $model.plan.cameraSize, 0.12...0.42)
                }
                Divider()
                CaptionControls(model: model)
            }
            .padding(15).controlSize(.small)
        }
    }

    private func slider(_ name: LocalizedStringKey, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(name).lineLimit(1)
            Slider(value: value, in: range) { Text(name) } onEditingChanged: { if $0 { model.checkpoint() } }
                .labelsHidden()
            Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func shot(_ index: Int) -> some View {
        let value = model.shots[index]
        return VStack(alignment: .leading, spacing: 10) {
            Label("Selected zoom", systemImage: "plus.magnifyingglass").font(.headline)
            HStack {
                Slider(value: Binding(get: {
                    guard model.shots.indices.contains(index) else { return model.zoom }
                    return model.shots[index].strength ?? model.zoom
                }, set: { if model.shots.indices.contains(index) { model.plan.shots[index].strength = $0 } }),
                       in: 1.1...4, step: 0.1) { Text("Zoom") } onEditingChanged: { if $0 { model.checkpoint() } }
                Text((value.strength ?? model.zoom).formatted(.number.precision(.fractionLength(1))) + "×").monospacedDigit()
            }
            Stepper(value: Binding(get: { value.end - value.start }, set: { length in
                guard model.shots.indices.contains(index) else { return }
                model.checkpoint()
                model.plan.shots[index].end = min(model.duration, value.start + length)
            }), in: 0.05...max(0.05, model.duration - value.start), step: 0.1) {
                Text("Duration") + Text("  " + (value.end - value.start).formatted(.number.precision(.fractionLength(2))) + " s").monospacedDigit()
            }
            Button("Use global zoom") {
                model.checkpoint()
                model.plan.shots[index].strength = nil
            }.disabled(value.strength == nil)
        }
    }
}
