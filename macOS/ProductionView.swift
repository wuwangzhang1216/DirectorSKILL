import SwiftUI

/// A restrained sweep with a quiet interval, following OpenAI Apps SDK UI's ShimmerText.
struct ThinkingText: View {
    private let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase

    init(_ title: String) { self.title = title }

    var body: some View {
        let ink = StudioPalette(scheme: scheme).ink
        Text(title)
            .foregroundStyle(ink.opacity(0.72))
            .overlay {
                if !reduceMotion && scenePhase == .active {
                    GeometryReader { geo in
                        let width = geo.size.width
                        LinearGradient(colors: [.clear, ink, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: width * 0.55)
                            .keyframeAnimator(initialValue: -0.6, repeating: true) { content, phase in
                                content.offset(x: phase * width)
                            } keyframes: { _ in
                                LinearKeyframe(-0.6, duration: 0.6)
                                LinearKeyframe(1.05, duration: 2.1)
                                LinearKeyframe(1.05, duration: 0.3)
                                MoveKeyframe(-0.6)
                            }
                    }
                    .mask(Text(title))
                    .accessibilityHidden(true)
                }
            }
    }
}

/// Three film stills, drawn in points. No mock imagery or inferred progress.
private struct ExposureStack: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var scale
    @State private var lit = false

    var body: some View {
        let dark = scheme == .dark
        let white = Color.white
        let frame = RoundedRectangle(cornerRadius: 7, style: .continuous)
        ZStack {
            ForEach([-1.0, 1.0], id: \.self) { side in
                frame.fill(LinearGradient(colors: dark ? [Color(white: 0.24), Color(white: 0.14)]
                                                       : [Color(white: 0.94), Color(white: 0.84)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(frame.strokeBorder(Color.primary.opacity(0.17), lineWidth: 1 / scale))
                    .frame(width: 67, height: 43)
                    .rotationEffect(.degrees(10 * side)).offset(x: side * 32, y: 5)
            }
            frame.fill(LinearGradient(colors: [Color(white: 0.13), Color(white: 0.23), Color(white: 0.43)],
                                      startPoint: .bottomLeading, endPoint: .topTrailing))
                .overlay {
                    frame.fill(RadialGradient(
                        colors: [Color(red: 1, green: 0.94, blue: 0.86), Color(white: 0.87).opacity(0.47), .clear],
                        center: .topTrailing, startRadius: 0, endRadius: 70
                    )).opacity(lit ? 0.96 : 0.55)
                }
                .overlay(frame.strokeBorder(white.opacity(0.43), lineWidth: 1 / scale))
                .frame(width: 80, height: 50)
                .shadow(color: .black.opacity(dark ? 0.32 : 0.16), radius: 6, y: 3)
                .offset(y: -3)
        }
        .frame(width: 148, height: 72)
        .onChange(of: !reduceMotion && scenePhase == .active, initial: true) { _, animate in
            withAnimation(animate ? .easeInOut(duration: 2.1).repeatForever(autoreverses: true) : nil) {
                lit = animate
            }
        }
        .accessibilityHidden(true)
    }
}

struct ProductionWait: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    let film: Film?

    var phase: ProductionPhase {
        if let film {
            return studio.stoppingID == film.id ? .stopping : film.phase
        }
        return studio.startingRevision ? .revising(studio.target) : .starting
    }

    private var summary: String {
        let film = film ?? (studio.startingRevision ? studio.film : nil)
        let title = film?.title ?? Screenplay.title(from: film?.story ?? studio.story)
        let style = studio.configuration?.styles.first { $0.id == (film?.style ?? studio.style) }?.name
        let seconds = film.map { Int($0.seconds) } ?? studio.outputSeconds
        return [film == nil || film?.optimizedPrompt != nil ? style : title ?? style, film?.aspect ?? studio.aspect,
                film?.qualityLabel, seconds.map { "\($0) 秒" }]
            .compactMap { $0 }.joined(separator: "   ·   ")
    }

    var body: some View {
        VStack(spacing: 0) {
            ExposureStack()
            ThinkingText(phase.label)
                .font(.system(size: 19, weight: .medium))
                .padding(.top, 21)
                .id(phase.label).transition(.opacity)
            Text(summary)
                .lineLimit(1).truncationMode(.middle)
                .font(.system(size: 13)).foregroundStyle(StudioPalette(scheme: scheme).muted)
                .help(film?.productionSummary ?? "")
                .padding(.top, 9)
            Group {
                if let film {
                    ProductionFooter(film: film, showsDetail: false)
                } else {
                    Color.clear.frame(width: 1)
                }
            }.frame(height: 40).padding(.top, 20)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: phase)
        .frame(maxWidth: 530)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Elapsed: View {
    let start: TimeInterval
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { clock in
            let seconds = max(0, Int(clock.date.timeIntervalSince1970 - start))
            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .monospacedDigit().accessibilityLabel("已用时 \(seconds) 秒")
        }
    }
}

struct ProductionFooter: View {
    @EnvironmentObject private var studio: Studio
    let film: Film
    let showsDetail: Bool

    var body: some View {
        let stopping = studio.stoppingID == film.id
        HStack(spacing: 14) {
            if showsDetail {
                ThinkingText(stopping ? ProductionPhase.stopping.label : film.status)
                Divider().frame(height: 13)
            }
            if !stopping, let percent = film.renderPercent {
                Text(verbatim: "\(percent)%")
                    .monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
                    .accessibilityLabel("已渲染 \(percent)%")
            }
            if let created = film.created { Elapsed(start: created).foregroundStyle(.secondary) }
            Button { studio.stop() } label: {
                Glyph(.stop, size: 18)
            }
            .buttonStyle(ActionButton(size: 30, round: true))
            .disabled(stopping || studio.active != film.id)
            .accessibilityLabel("停止制作").help("停止制作")
        }
        .fixedSize()
        .font(.system(size: 12.5, weight: .regular))
        .frame(height: 42)
    }
}
