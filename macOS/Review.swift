import AppKit
import SwiftUI

struct ReviewTabs: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabs
    @State private var hovered: Page?

    var body: some View {
        let colors = StudioPalette(scheme: scheme)
        HStack(spacing: 0) {
            ForEach(Page.allCases, id: \.self) { page in
                let active = studio.page == page
                Button {
                    studio.page = page
                } label: {
                    Text(page.rawValue).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(active || hovered == page ? colors.ink : colors.muted)
                        .frame(width: 61, height: 28)
                        .background {
                            if active {
                                Capsule().fill(colors.dark ? Color(white: 0.235) : Color.white)
                                    .shadow(color: .black.opacity(colors.dark ? 0.16 : 0.08), radius: 1.6, y: 0.7)
                                    .matchedGeometryEffect(id: "selection", in: tabs)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { over in
                    if over { hovered = page } else if hovered == page { hovered = nil }
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(colors.ink.opacity(0.048), in: Capsule())
        .animation(reduceMotion ? nil : .smooth(duration: 0.21), value: studio.page)
    }
}

struct Review: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let film: Film
    private var running: Bool { film.state == "running" && studio.online }
    private var hasBoard: Bool { film.media?.contains("board.jpg") == true }
    private var failed: Bool { !running && film.state != "ready" }
    private var text: String {
        if let prompt = film.optimizedPrompt { return prompt }
        if let script = film.script, !script.isEmpty { return script }
        return film.story ?? ""
    }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                switch studio.page {
                case .preview: preview
                case .script:
                    Screenplay(text: text).id(film.id)
                case .board:
                    if film.shots?.isEmpty == false || hasBoard {
                        ShotList(film: film, hasBoard: hasBoard).id(film.id)
                    } else if running {
                        ProductionWait(film: film)
                    } else {
                        Text("尚无分镜").foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: studio.page)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: hasBoard)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: studio.movie)
            if running {
                if studio.page != .preview || hasBoard || studio.movie != nil {
                    ProductionFooter(film: film, showsDetail: true)
                }
            } else if failed {
                recovery
            } else if film.id != "demo", studio.active == nil {
                ChangeBar().id(film.id)
            }
        }
        .padding(.horizontal, 32).padding(.top, 11).padding(.bottom, 24)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: running)
    }

    @ViewBuilder private var preview: some View {
        if studio.movie != nil {
            VStack(spacing: 12) {
                MoviePlayer(player: studio.player)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let shots = film.shots, shots.count > 1 { ShotStrip(shots: shots) }
            }
        } else if hasBoard {
            BoardStill()
        } else if running {
            ProductionWait(film: film)
        } else {
            VStack(spacing: 12) {
                Glyph(.video, size: 32).foregroundStyle(.secondary)
                Text(film.displayName).font(.title3).lineLimit(2)
                Button(film.optimizedPrompt == nil ? "查看剧本" : "查看提示词") { studio.page = .script }.buttonStyle(QuietButton(selected: true, round: true))
            }
        }
    }

    private var recovery: some View {
        HStack(spacing: 14) {
            Text(!studio.online && film.state == "running" ? "制作进程已中断" : film.status)
                .foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
            if !studio.online {
                Text("请重新打开应用").foregroundStyle(.secondary)
            } else if let parent = film.parent {
                Button("返回上一版") { studio.choose(parent) }.buttonStyle(QuietButton(selected: true))
            } else if film.story != nil {
                Button("返回编辑") { studio.revise() }.buttonStyle(QuietButton(selected: true))
            }
        }.frame(maxWidth: 640)
    }
}

private struct BoardStill: View {
    @EnvironmentObject private var studio: Studio
    @State private var image: NSImage?

    var body: some View {
        let url = studio.fileRoot?.appendingPathComponent("out/board.jpg")
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityLabel("分镜图")
            } else {
                Text("分镜图暂不可用").foregroundStyle(.secondary)
            }
        }
        .onChange(of: url, initial: true) { _, file in
            image = file.flatMap { NSImage(contentsOf: $0) }
        }
    }
}

private struct ShotStrip: View {
    @EnvironmentObject private var studio: Studio
    let shots: [Shot]
    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                        Button { studio.jump(shot) } label: {
                            HStack(spacing: 8) {
                                Text(shot.id).monospacedDigit().foregroundStyle(.secondary)
                                Text(shot.beat).lineLimit(1).frame(maxWidth: 180)
                            }
                        }
                        .buttonStyle(QuietButton(selected: shot.id == studio.target ||
                            (studio.target == nil && index == studio.selection), round: true, inset: 12, height: 31))
                        .help(shot.action).id(shot.id)
                    }
                }
            }
            .defaultScrollAnchor(.center)
            .onChange(of: studio.selection) { _, index in
                if shots.indices.contains(index) && studio.target == nil {
                    scroll.scrollTo(shots[index].id, anchor: .center)
                }
            }
        }
    }
}

private struct ShotList: View {
    @EnvironmentObject private var studio: Studio
    let film: Film
    let hasBoard: Bool

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(film.displayName).font(.system(size: 21, weight: .semibold))
                HStack(spacing: 6) {
                    Text("\(film.shots?.count ?? 0) 个镜头  ·  \(Int(film.seconds)) 秒")
                }.font(.callout).foregroundStyle(.secondary).padding(.top, 6)
                if hasBoard { BoardStill().padding(.top, 22) }
                ForEach(film.shots ?? []) { shot in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text(shot.id).monospacedDigit().foregroundStyle(.secondary)
                            Text(shot.beat).font(.system(size: 15, weight: .medium))
                            Spacer()
                            Text(String(format: "%.1f – %.1f 秒", shot.start, shot.end))
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            if studio.movie != nil {
                                Button { studio.jump(shot) } label: { Glyph(.play, size: 19) }
                                    .buttonStyle(QuietButton.tool())
                                    .help("跳到此镜头").accessibilityLabel("跳到镜头 " + shot.id)
                            }
                        }
                        Text(shot.action).font(.system(size: 14)).lineSpacing(5)
                        Text(shot.camera).foregroundStyle(.secondary).lineSpacing(4)
                        if let exit = shot.exit {
                            Text("落幅   " + exit).foregroundStyle(.secondary).lineSpacing(4)
                        }
                    }
                    .textSelection(.enabled).padding(.vertical, 20)
                    if shot.id != film.shots?.last?.id { Divider().opacity(0.6) }
                }
            }
            .frame(maxWidth: 650, alignment: .leading).padding(.vertical, 26)
            .frame(maxWidth: .infinity)
        }
    }
}
