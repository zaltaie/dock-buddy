import AppKit
import SwiftUI

/// A folder's look, after Arc's theme editor: named swatches in a row, your own colors on a
/// pad, and a dice for a surprise. Customizing is one row, not a settings page.
struct LookRow: View {
    @Binding var look: TileLook
    let apps: [URL]
    @State private var editing = false
    @State private var rolls = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(LookPreset.all) { preset in
                Swatch(look: preset.look, selected: look == preset.look) {
                    withAnimation(.snappy(duration: 0.2)) { look = preset.look }
                }
                .help(preset.name)
                .accessibilityLabel(preset.name)
                .accessibilityIdentifier("look-\(preset.name)")
            }
            Swatch(look: nil, selected: LookPreset.named(look) == nil) { editing = true }
                .help("Your Colors")
                .accessibilityLabel("Your Colors")
                .accessibilityIdentifier("look-custom")
                .popover(isPresented: $editing, arrowEdge: .bottom) {
                    LookEditor(look: $look, apps: apps)
                }
            Button {
                rolls += 1
                withAnimation(.snappy(duration: 0.25)) { look = LookPreset.random() }
            } label: {
                Image(systemName: "dice.fill")
                    .font(.title3)
                    .symbolEffect(.bounce, value: rolls)
            }
            .buttonStyle(.borderless)
            .help("Surprise Me")
            .accessibilityLabel("Surprise Me")
            .accessibilityIdentifier("look-dice")
            .padding(.leading, 4)
        }
    }
}

/// A round sample of a look; nil draws the color wheel that opens your own colors.
struct Swatch: View {
    let look: TileLook?
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                if let look {
                    LookSurface(look: look, shape: Circle())
                } else {
                    Circle().fill(Pad.rainbow)
                }
                Circle().strokeBorder(.quaternary, lineWidth: 1)   // keeps dark swatches visible on a dark row
            }
            .frame(width: 22, height: 22)
            .padding(4)
            .overlay { Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2) }
            .scaleEffect(hovering && !reduceMotion ? 1.12 : 1)
            .contentShape(Circle())
        }
        .buttonStyle(.press)   // grows on hover, sinks while pressed, rings when chosen
        .onHover { over in withAnimation(.snappy(duration: 0.15)) { hovering = over } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Your own colors: drag a dot across the pad (hue across, strong to soft down), add a
/// second dot for a gradient, and add grain. With VoiceOver each dot is adjustable.
struct LookEditor: View {
    @Binding var look: TileLook
    let apps: [URL]
    @State private var rolls = 0

    private var dots: [TileLook.Dot] {
        look.kind == .color && !look.dots.isEmpty ? look.dots : [TileLook.Dot(hue: 0.08, vivid: 0.7)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                FolderTileView(apps: apps, look: look, size: 72)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LookPreset.named(look) ?? "Your Colors")
                        .font(.headline)
                    Text("Drag a dot. Add a second one for a gradient.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ColorPad(dots: Binding(
                get: { dots },
                set: { look = TileLook(kind: .color, dots: $0, grain: look.grain) }))
                .frame(height: 140)

            HStack(spacing: 8) {
                ControlGroup {
                    Button("Remove Color", systemImage: "minus") {
                        withAnimation(.snappy) { look = TileLook(kind: .color, dots: Array(dots.prefix(1)), grain: look.grain) }
                    }
                    .disabled(dots.count < 2)
                    .accessibilityIdentifier("pad-remove")
                    Button("Add Color", systemImage: "plus") {
                        let first = dots[0]
                        let second = TileLook.Dot(hue: (first.hue + 0.12).truncatingRemainder(dividingBy: 1), vivid: min(1, first.vivid + 0.15))
                        withAnimation(.snappy) { look = TileLook(kind: .color, dots: [first, second], grain: look.grain) }
                    }
                    .disabled(dots.count >= TileLook.maxDots)
                    .accessibilityIdentifier("pad-add")
                }
                .labelStyle(.iconOnly)
                .fixedSize()
                Spacer()
                Button {
                    rolls += 1
                    withAnimation(.snappy(duration: 0.25)) { look = LookPreset.random() }
                } label: {
                    Label("Surprise Me", systemImage: "dice.fill")
                        .symbolEffect(.bounce, value: rolls)
                }
                .accessibilityIdentifier("pad-dice")
            }

            LabeledContent("Grain") {
                Slider(value: $look.grain, in: 0...1)
                    .accessibilityIdentifier("pad-grain")
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}

struct ColorPad: View {
    @Binding var dots: [TileLook.Dot]
    @State private var size = CGSize(width: 268, height: 140)
    @State private var dragging: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(Pad.hues)
            shape.fill(Pad.softening)
            ForEach(dots.indices, id: \.self) { i in
                Circle()
                    .fill(dots[i].color)
                    .frame(width: 20, height: 20)
                    .overlay { Circle().strokeBorder(Pad.dotRing, lineWidth: 3) }
                    .shadow(color: Pad.dotShadow, radius: 3, y: 1)
                    .scaleEffect(dragging == i && !reduceMotion ? 1.3 : 1)
                    .animation(.snappy(duration: 0.15), value: dragging)
                    // Each dot is its own element, before it's placed, so VoiceOver finds it where
                    // it is: up and down move it across the hues, two actions make it stronger or softer.
                    .accessibilityElement()
                    .accessibilityLabel(dots.count > 1 ? "Color \(i + 1)" : "Color")
                    .accessibilityValue("Hue \(Int(dots[i].hue * 360)) degrees, strength \(Int(dots[i].vivid * 100)) percent")
                    .accessibilityAdjustableAction { nudge(i, hue: $0 == .increment ? 0.04 : -0.04) }
                    .accessibilityAction(named: "Stronger") { nudge(i, vivid: 0.1) }
                    .accessibilityAction(named: "Softer") { nudge(i, vivid: -0.1) }
                    .position(x: dots[i].hue * size.width, y: (1 - dots[i].vivid) * size.height)
            }
        }
        .clipShape(shape)
        .contentShape(shape)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if dragging == nil { dragging = nearest(to: drag.startLocation) }
                    if let i = dragging, dots.indices.contains(i) { dots[i] = dot(at: drag.location) }
                }
                .onEnded { _ in dragging = nil })
        .pointerStyle(.grabIdle)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Color Pad")
        .accessibilityIdentifier("pad")
    }

    /// Moves a dot without the pointer: along the hues, which wrap round, or stronger and softer.
    private func nudge(_ i: Int, hue: Double = 0, vivid: Double = 0) {
        guard dots.indices.contains(i) else { return }
        dots[i] = TileLook.Dot(hue: min(0.999, (dots[i].hue + hue + 1).truncatingRemainder(dividingBy: 1)),
                               vivid: min(1, max(0, dots[i].vivid + vivid)))
    }

    private func nearest(to point: CGPoint) -> Int? {
        dots.indices.min { a, b in
            hypot(dots[a].hue * size.width - point.x, (1 - dots[a].vivid) * size.height - point.y)
                < hypot(dots[b].hue * size.width - point.x, (1 - dots[b].vivid) * size.height - point.y)
        }
    }

    private func dot(at point: CGPoint) -> TileLook.Dot {
        TileLook.Dot(hue: min(0.999, max(0, point.x / max(1, size.width))),
                     vivid: min(1, max(0, 1 - point.y / max(1, size.height))))
    }
}

/// A grid cell you can click: it lights under the pointer, dips when pressed and holds a
/// tint while chosen. Used by the menu bar launcher.
struct CellStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        Cell(configuration: configuration, selected: selected)
    }

    private struct Cell: View {
        let configuration: Configuration
        let selected: Bool
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .background {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(selected ? AnyShapeStyle(.tint.opacity(0.25))
                              : AnyShapeStyle(configuration.isPressed ? Color.pressed : hovering ? Color.hovered : Color.clear))
                }
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}
