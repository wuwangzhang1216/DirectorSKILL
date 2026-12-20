import AppKit
import SwiftUI

/// The hidden title bar puts the native buttons outside SwiftUI's padding.
struct WindowButtonInsets: NSViewRepresentable {
    func makeNSView(context: Context) -> InsetView { InsetView() }
    func updateNSView(_ view: InsetView, context: Context) {}

    final class InsetView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            // AppKit lays out the standard buttons again on resize and when leaving full screen.
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification,
                         NSWindow.didExitFullScreenNotification] {
                center.removeObserver(self, name: name, object: nil)
                if let window {
                    center.addObserver(self, selector: #selector(positionButtons), name: name, object: window)
                }
            }
            positionButtons()
        }

        @objc private func positionButtons() {
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            for (index, type) in types.enumerated() {
                guard let button = window.standardWindowButton(type), let bar = button.superview else { continue }
                let leading = 16 + CGFloat(index) * 23
                let x = window.windowTitlebarLayoutDirection == .rightToLeft
                    ? bar.bounds.width - leading - button.frame.width : leading
                let top = min(15, max(0, bar.bounds.height - button.frame.height))
                let y = bar.isFlipped ? top : bar.bounds.height - top - button.frame.height
                button.setFrameOrigin(NSPoint(x: x, y: y))
            }
        }
    }
}

/// A neutral canvas. Only the writing surface, menus and hovered controls lift from it.
struct StudioPalette {
    let scheme: ColorScheme
    var dark: Bool { scheme == .dark }
    var canvas: Color { Color(white: dark ? 0.119 : 0.985) }
    var paper: Color { Color(white: dark ? 0.177 : 1.0) }
    var menu: Color { Color(white: dark ? 0.196 : 1.0) }
    var ink: Color { Color(white: dark ? 0.945 : 0.11) }
    var muted: Color { Color(white: dark ? 0.73 : 0.37) }
    var hint: Color { Color(white: dark ? 0.60 : 0.45) }
}

struct ComposerSurface: ViewModifier {
    var radius: CGFloat
    var focused: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale
    func body(content: Content) -> some View {
        let colors = StudioPalette(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let edge = contrast == .increased ? 0.5 : (focused ? 0.21 : 0.13)
        content.background {
            shape.fill(colors.paper)
                .shadow(color: .black.opacity(colors.dark ? 0.13 : 0.04), radius: 12, y: 4)
                .shadow(color: .black.opacity(colors.dark ? 0.09 : 0.05), radius: 2, y: 1)
        }
        .overlay {
            shape.strokeBorder(colors.ink.opacity(edge), lineWidth: 1 / scale)
                .allowsHitTesting(false)
        }
    }
}

/// Shared hit area and state feedback for toolbar icons, selectors and tabs.
struct QuietButton: ButtonStyle {
    var selected = false
    var round = false
    var inset: CGFloat = 9
    var height: CGFloat = 32
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    static func tool(selected: Bool = false) -> Self {
        Self(selected: selected, round: true, inset: 7, height: 32)
    }

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        let colors = StudioPalette(scheme: scheme)
        let active = enabled && hovering
        let shade = configuration.isPressed ? 0.15 : (active ? 0.09 : (selected ? 0.075 : 0))
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(selected || active ? colors.ink : colors.muted)
            .lineLimit(1)
            .padding(.horizontal, inset).frame(height: height)
            .background(
                colors.ink.opacity(shade),
                in: RoundedRectangle(cornerRadius: round ? height / 2 : 9, style: round ? .circular : .continuous)
            )
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: shade)
    }
}

struct ActionButton: ButtonStyle {
    var size: CGFloat = 32
    var round = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        let colors = StudioPalette(scheme: scheme)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(enabled ? colors.canvas : colors.muted)
            .padding(.horizontal, round ? 0 : 15)
            .frame(width: round ? size : nil, height: size)
            .background(Capsule().fill(colors.ink.opacity(enabled ? (hovering ? 0.87 : 1) : 0.105)))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: enabled)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
            .onHover { hovering = $0 }
    }
}

struct SendAction: View {
    let label: String
    let enabled: Bool
    var size: CGFloat = 32
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up").font(.system(size: size * 0.49, weight: .semibold))
        }.buttonStyle(ActionButton(size: size, round: true))
            .accessibilityLabel(label).disabled(!enabled)
    }
}

struct ToolIcon: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .regular))
                .frame(width: 18, height: 18)
        }.buttonStyle(QuietButton.tool())
            .accessibilityLabel(title).help(title)
    }
}

struct SelectorLabel: View {
    let title: String
    var icon: String? = nil
    var ratio: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon).font(.system(size: 14, weight: .regular)).frame(width: 16)
            }
            if let ratio { FrameSymbol(ratio: ratio) }
            Text(title)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .medium)).opacity(0.8)
        }.fixedSize()
    }
}

struct FrameSymbol: View {
    let ratio: String
    var body: some View {
        RoundedRectangle(cornerRadius: 2.4, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.25))
            .frame(
                width: ratio == "16:9" ? 16 : (ratio == "1:1" ? 13 : 10),
                height: ratio == "9:16" ? 16 : (ratio == "1:1" ? 13 : 10)
            )
            .frame(width: 16, height: 16).accessibilityHidden(true)
    }
}
