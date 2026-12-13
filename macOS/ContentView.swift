import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presetName = ""

    @State private var canvasAspect = 1.5

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let engine = model.engine {
                MetalCanvas(engine: engine, frameRatePreference: model.frameRatePreference, powerPolicy: model.powerPolicy, activity: model.noteActivity, becameInactive: model.applicationBecameInactive)
                    .id(ObjectIdentifier(engine))
                    .onGeometryChange(for: CGFloat.self) { size in
                        size.size.width / max(size.size.height, 1)
                    } action: { canvasAspect = $0 }
                    .ignoresSafeArea()
                    .accessibilityLabel("\(selectedSceneName) procedural scene")

                controls
                    .padding(22)
                    .opacity(model.controlsVisible ? 1 : 0)
                    .allowsHitTesting(model.controlsVisible)
                    .accessibilityHidden(!model.controlsVisible)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: model.controlsVisible)
            } else if let error = model.renderingError {
                VStack(spacing: 12) {
                    Text("Rendering unavailable").font(.headline)
                    Text(error).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Retry", action: model.retry)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(32)
            } else {
                ProgressView("Preparing renderer…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.black)
        .onHover { if $0 { model.noteActivity() } }
        .alert("Save Current Preset", isPresented: $model.showingSavePreset) {
            TextField("Preset name", text: $presetName)
            Button("Cancel", role: .cancel) { presetName = "" }
            Button("Save") { if model.savePreset(named: presetName) { presetName = "" } }
                .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Saves the current seed and \(selectedSceneName) parameters.")
        }
    }

    private var controls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("STILL").font(.system(size: 11, weight: .semibold, design: .rounded)).tracking(2.2)
                    Spacer()
                    Button(action: model.newVariation) { Image(systemName: "shuffle") }
                        .buttonStyle(.plain).accessibilityLabel("New Variation")
                        .help("New Variation (⌘N)")
                }


                VStack(alignment: .leading, spacing: 6) {
                    Text("Space").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Picker("Space", selection: sceneBinding) {
                        ForEach(model.scenes) { scene in Text(scene.name).tag(Optional(scene.id)) }
                    }
                    .labelsHidden()
                    .accessibilityLabel("Procedural space")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Preset").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Picker("Preset", selection: presetBinding) {
                            Text("Custom").tag(String?.none)
                            ForEach(model.presets) { preset in Text(preset.name).tag(Optional(preset.id)) }
                        }
                        .labelsHidden().accessibilityLabel("\(selectedSceneName) preset")
                        Button { model.showingSavePreset = true; model.noteActivity() } label: { Image(systemName: "plus") }
                            .buttonStyle(.plain).accessibilityLabel("Save current preset")
                        if model.selectedPreset?.hasPrefix("user.") == true {
                            Button(role: .destructive, action: model.deleteSelectedUserPreset) { Image(systemName: "trash") }
                                .buttonStyle(.plain).accessibilityLabel("Delete selected preset")
                        }
                    }
                }

                Divider().overlay(.white.opacity(0.08))

                if model.selectedScene == "frost" {
                    frostControls
                } else if model.selectedScene == "liquid" {
                    LiquidControls(model: model, aspect: canvasAspect) { descriptor in
                        parameterControl(descriptor)
                    }
                } else {
                    ForEach(model.descriptors) { parameterControl($0) }
                }

                Divider().overlay(.white.opacity(0.08))

                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Picker("Quality", selection: Binding(get: { model.quality }, set: model.setQuality)) {
                            Text("Auto").tag(UInt32(0)); Text("Eco").tag(UInt32(1)); Text("Balanced").tag(UInt32(2)); Text("High").tag(UInt32(3))
                        }
                        .accessibilityLabel("Rendering quality")
                        Picker("Frame rate", selection: Binding(get: { model.frameRatePreference }, set: model.setFrameRatePreference)) {
                            ForEach(FrameRatePreference.allCases, id: \.rawValue) { rate in
                                Text(rate.title).tag(rate.rawValue)
                            }
                        }
                        .accessibilityLabel("Frame rate preference")
                    }
                    Picker("Power", selection: Binding(get: { model.powerPolicy }, set: model.setPowerPolicy)) {
                        Text("Automatic").tag(0); Text("Quality First").tag(1); Text("Efficiency").tag(2)
                    }
                    .accessibilityLabel("Power policy")
                    .frame(maxWidth: .infinity)
                    if model.controlsVisible, let engine = model.engine {
                        FrameRateReadout(engine: engine)
                            .id(model.frameRatePreference)
                    }
                }
                .labelsHidden().controlSize(.small)
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
        .frame(width: 274)
        .frame(maxHeight: 590)
        .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.09), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(selectedSceneName) controls")
    }

    private var presetBinding: Binding<String?> {
        Binding(get: { model.selectedPreset }, set: { if let id = $0 { model.selectPreset(id) } })
    }

    private func parameterControl(_ descriptor: ParameterPresentation, label: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label ?? descriptor.name).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Text(model.values[descriptor.id, default: descriptor.defaultValue], format: .number.precision(.fractionLength(2)))
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
            }
            Slider(value: Binding(get: { model.values[descriptor.id] ?? descriptor.defaultValue }, set: { model.set(descriptor.id, to: $0) }), in: descriptor.range)
                .tint(Color.white.opacity(0.72))
                .accessibilityLabel(label ?? descriptor.name)
                .accessibilityValue(Text(model.values[descriptor.id, default: descriptor.defaultValue], format: .number.precision(.fractionLength(2))))
        }
    }

    private var frostControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("LIGHT BEHIND GLASS")
                .font(.system(size: 9, weight: .semibold)).tracking(1.4).foregroundStyle(.tertiary)
            ForEach(model.descriptors.filter { ["frost.brightness", "frost.motion"].contains($0.id) }) { parameterControl($0) }
            ForEach(1...3, id: \.self) { index in
                VStack(alignment: .leading, spacing: 10) {
                    ColorPicker("Light \(index)", selection: model.lightColor(prefix: "frost.light\(index)."), supportsOpacity: false)
                        .font(.system(size: 11, weight: .medium))
                        .accessibilityLabel("Light \(index) color")
                    if let power = model.descriptors.first(where: { $0.id == "frost.light\(index).power" }) {
                        parameterControl(power, label: "Light \(index) intensity")
                    }
                    DisclosureGroup("Position & shape") {
                        VStack(spacing: 10) {
                            ForEach(model.descriptors.filter { $0.id.hasPrefix("frost.light\(index).") && !["red", "green", "blue", "power"].contains($0.id.components(separatedBy: ".").last ?? "") }) {
                                parameterControl($0, label: "Light \(index) \($0.name.lowercased())")
                            }
                        }.padding(.top, 8)
                    }
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .padding(10)
                .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
            }
            DisclosureGroup("Glass material") {
                VStack(spacing: 12) {
                    ForEach(model.descriptors.filter { ["frost.diffusion", "frost.frost", "frost.grain", "frost.ambient"].contains($0.id) }) { parameterControl($0) }
                }.padding(.top, 10)
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private var sceneBinding: Binding<String?> {
        Binding(get: { model.selectedScene }, set: { if let id = $0 { model.selectScene(id) } })
    }

    private var selectedSceneName: String {
        model.scenes.first(where: { $0.id == model.selectedScene })?.name ?? "Still"
    }
}

private extension AppModel {
    func lightColor(prefix: String) -> Binding<Color> {
        return Binding(get: {
            Color(.sRGB, red: self.values[prefix + "red", default: 0],
                  green: self.values[prefix + "green", default: 0],
                  blue: self.values[prefix + "blue", default: 0], opacity: 1)
        }, set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            self.setColor(prefix: prefix, red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
        })
    }
}

private struct FrameRateReadout: View {
    let engine: EngineController
    @State private var rates: (render: Int, window: Int)?

    var body: some View {
        HStack {
            Text("Render \(rates.map { String($0.render) } ?? "–") fps")
            Spacer()
            Text("Window \(rates.map { String($0.window) } ?? "–") fps")
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .help("Render counts all scene frames. Window counts frames submitted to the display.")
        .task(id: ObjectIdentifier(engine)) {
            var previous = await engine.frameSample()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                let current = await engine.frameSample()
                guard !Task.isCancelled else { return }
                rates = previous.flatMap { current?.rates(since: $0) }
                previous = current
            }
        }
    }
}

private struct LiquidControls<Control: View>: View {
    @ObservedObject var model: AppModel
    let aspect: CGFloat
    @ViewBuilder let control: (ParameterPresentation) -> Control
    @State private var lights = false
    @State private var selected = 1
    @State private var dragOrigin: CGPoint?

    private var kind: String { lights ? "light" : "drop" }
    private var countID: String { "liquid." + kind + "s" }
    private var count: Int { Int(model.values[countID, default: 0].rounded()) }
    private var countRange: ClosedRange<Int> {
        guard let range = model.descriptors.first(where: { $0.id == countID })?.range else { return count...count }
        return Int(range.lowerBound)...Int(range.upperBound)
    }
    private var active: Int { min(selected, max(count, 1)) }
    private func prefix(_ slot: Int) -> String { "liquid.\(kind)\(slot)." }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Edit objects", selection: $lights) {
                Text("Drops").tag(false)
                Text("Lights").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
            HStack {
                Text(lights ? "Light sources" : "Water drops")
                Spacer()
                Stepper(value: Binding(get: { count }, set: {
                    if $0 > count { selected = $0 }
                    model.set(countID, to: Double($0))
                }), in: countRange) { Text("\(count)").monospacedDigit() }
            }
            if count > 0 {
                positionMap
                Picker(lights ? "Light" : "Drop", selection: Binding(get: { active }, set: { selected = $0 })) {
                    ForEach(1...count, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                if lights {
                    ColorPicker("Color", selection: model.lightColor(prefix: prefix(active)), supportsOpacity: false)
                }
                ForEach(fields.filter { ["size", "power", "stretch"].contains(suffix($0)) }) { control($0) }
                if lights {
                    group("Lamp & movement", ["angle", "height", "drift", "rate", "sweep", "oval", "width"])
                    group("Light shaping", ["sections", "gap", "split", "diffusion", "opening", "pinholes", "flag"])
                        .help("Spill control reduces stray light around the beam and keeps the reflected core bright.")
                } else {
                    group("Shape & movement", ["angle", "contour", "diagonal", "flow", "drift", "rate"])
                    group("Spray", ["spray", "direction", "fan", "range", "bead", "delay"])
                        .help("Raise Spray amount to release droplets from this drop. Launch phase shifts the burst relative to the waves.")
                    group("Edge waves", ["immersion", "reach", "wake", "spacing", "propagation", "pulse", "group", "phase"])
                        .help("Immersion sinks the drop into a continuous film. Wave reach sets how far the ripples travel in the film. Negative wave speeds draw waves inward. Set Pulse speed to zero to hold the pulse in place as crests pass through. Pulse phase shifts its position.")
                }
                group("Position & audio response", ["x", "y", "response"])
            }
            Divider()
            ForEach(model.descriptors.filter { ["liquid.motion", "liquid.fusion", "liquid.refraction", "liquid.depth", "liquid.waves", "liquid.crown", "liquid.bursts", "liquid.grain", "liquid.mirror", "liquid.dispersion"].contains($0.id) }) {
                if $0.id == "liquid.dispersion" {
                    control($0).help("Use Plate reflection to see the light split into colors on curved water.")
                } else {
                    control($0)
                }
            }
        }
        .font(.system(size: 11, weight: .medium))
    }

    private var fields: [ParameterPresentation] {
        model.descriptors.filter { $0.id.hasPrefix(prefix(active)) }
    }

    private func group(_ title: String, _ keys: [String]) -> some View {
        let parameters = fields
        return DisclosureGroup(title) {
            VStack(spacing: 10) {
                ForEach(keys.compactMap { key in parameters.first { suffix($0) == key } }) { field in
                    if suffix(field) == "sections" {
                        let sections = Int((model.values[field.id] ?? field.defaultValue).rounded())
                        Stepper(value: Binding(get: { sections }, set: {
                            model.set(field.id, to: Double($0))
                        }), in: Int(field.range.lowerBound)...Int(field.range.upperBound)) {
                            HStack {
                                Text(field.name)
                                Spacer()
                                Text("\(sections)").monospacedDigit()
                            }
                        }
                    } else {
                        control(field)
                    }
                }
            }.padding(.top, 8)
        }
    }

    private func suffix(_ descriptor: ParameterPresentation) -> String {
        String(descriptor.id.split(separator: ".").last ?? "")
    }

    private func point(_ slot: Int, in size: CGSize) -> CGPoint {
        CGPoint(x: model.values[prefix(slot) + "x", default: 0.5] * size.width,
                y: model.values[prefix(slot) + "y", default: 0.5] * size.height)
    }

    private var positionMap: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.35))
                Path { path in
                    for portion in [0.25, 0.5, 0.75] {
                        path.move(to: CGPoint(x: size.width * portion, y: 0))
                        path.addLine(to: CGPoint(x: size.width * portion, y: size.height))
                        path.move(to: CGPoint(x: 0, y: size.height * portion))
                        path.addLine(to: CGPoint(x: size.width, y: size.height * portion))
                    }
                }.stroke(.white.opacity(0.08), lineWidth: 0.5)
                ForEach(1..<(count + 1), id: \.self) { slot in
                    let color = lights ? model.lightColor(prefix: prefix(slot)).wrappedValue : Color(white: 0.7)
                    ZStack {
                        Circle().fill(color)
                        Circle().strokeBorder(slot == active ? Color.white : .white.opacity(0.35), lineWidth: slot == active ? 2 : 1)
                        Text("\(slot)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .shadow(color: .black, radius: 1)
                    }
                    .frame(width: 19, height: 19)
                    .position(point(slot, in: size))
                    .zIndex(slot == active ? 1 : 0)
                }
            }
            .coordinateSpace(name: "liquidMap")
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("liquidMap")).onChanged { event in
                var slot = active
                if dragOrigin == nil {
                    let nearest = (1...count).min { a, b in
                        distance(point(a, in: size), event.startLocation) < distance(point(b, in: size), event.startLocation)
                    }
                    // When handles overlap, the numbered picker brings the
                    // chosen one to the front and gives it the first drag.
                    if distance(point(active, in: size), event.startLocation) <= 9.5 {
                        dragOrigin = point(active, in: size)
                    } else if let nearest, distance(point(nearest, in: size), event.startLocation) < 14 {
                        slot = nearest
                        dragOrigin = point(slot, in: size)
                    } else {
                        dragOrigin = event.startLocation
                    }
                    selected = slot
                }
                // Picking a handle must not move it or turn its preset into Custom.
                guard let origin = dragOrigin else { return }
                let position = CGPoint(x: origin.x + event.translation.width,
                                       y: origin.y + event.translation.height)
                guard position != point(slot, in: size) else { return }
                model.setPosition(prefix: prefix(slot), x: position.x / max(size.width, 1),
                                  y: position.y / max(size.height, 1))
            }.onEnded { _ in dragOrigin = nil })
            .help("Drag a numbered point to position its " + kind)
            .accessibilityHidden(true)
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxHeight: 180)
        .padding(9)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
