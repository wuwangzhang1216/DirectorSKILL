import AVKit
import AppKit
import SwiftUI

@main
struct Director: App {
    @StateObject private var studio = Studio()
    var body: some Scene {
        Window("Director", id: "director") {
            DirectorWindow()
                .environmentObject(studio)
                .frame(minWidth: 780, minHeight: 540)
                .onAppear { studio.connect() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
                    _ in
                    studio.shutdown()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1060, height: 710)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新作品") { studio.create() }.keyboardShortcut("n")
                Button("导出视频…") { studio.exportMovie() }
                    .keyboardShortcut("s").disabled(studio.draft || studio.movie == nil)
            }
        }
    }
}

struct DirectorWindow: View {
    @EnvironmentObject var studio: Studio
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 17) {
                Menu {
                    ForEach(studio.library) { film in
                        Button {
                            studio.choose(film.id)
                        } label: {
                            let name = film.displayName
                            let state = film.state == "ready" ? "" : " · " + film.status
                            let change = film.change.map { " · " + String($0.prefix(20)) } ?? ""
                            Text(name + change + state)
                        }
                    }
                    Divider()
                    Button("示例 · 锦鲤夜曲") { studio.choose("demo", fill: false) }
                    Button("在访达中打开作品库") { NSWorkspace.shared.open(studio.root) }
                } label: {
                    Label("作品库", systemImage: "clock.arrow.circlepath")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("作品库")
                Button {
                    studio.create()
                    writing = true
                } label: {
                    Image(systemName: "square.and.pencil")
                }.help("新作品  ⌘N").accessibilityLabel("新作品")
                Spacer()
                if studio.draft {
                    if let active = studio.active {
                        Button("查看制作进度") { studio.choose(active, fill: false) }
                    }
                } else {
                    if let parent = studio.film?.parent {
                        Button {
                            studio.choose(parent)
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .help("查看上一版").accessibilityLabel("上一版")
                    }
                    if let folder = studio.fileRoot {
                        Button {
                            NSWorkspace.shared.open(folder)
                        } label: {
                            Image(systemName: "folder")
                        }.help("打开工程").accessibilityLabel("打开工程")
                    }
                    if studio.film?.story != nil {
                        Button {
                            studio.revise()
                            writing = true
                        } label: {
                            Image(systemName: "text.cursor")
                        }.help("用这段剧情再创作").accessibilityLabel("用这段剧情再创作")
                    }
                    Button {
                        studio.exportMovie()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }.disabled(studio.movie == nil).help("导出 MP4  ⌘S").accessibilityLabel("导出视频")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .font(.system(size: 14, weight: .medium))
            .padding(.leading, 24).padding(.trailing, 23)
            .frame(height: 50)
            .overlay {
                if !studio.draft {
                    Text(studio.film?.title ?? "创作中").font(.headline).lineLimit(1).frame(maxWidth: 320)
                }
            }
            if studio.draft {
                Composer(writing: $writing)
            } else if studio.isStarting {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let film = studio.film {
                Review(film: film)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .sheet(isPresented: $studio.talking) { Conversation().environmentObject(studio) }
        .alert(
            "Director",
            isPresented: Binding(
                get: { studio.message != nil },
                set: { if !$0 { studio.message = nil } })
        ) {
            Button("好") { studio.message = nil }
        } message: {
            Text(studio.message ?? "")
        }
    }
}

struct Composer: View {
    @EnvironmentObject var studio: Studio
    var writing: FocusState<Bool>.Binding
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 25) {
            Text("想拍一个怎样的故事？").font(.system(size: 27, weight: .medium))
            VStack(spacing: 12) {
                ZStack(alignment: .topLeading) {
                    if studio.story.isEmpty {
                        Text("写下剧情…").foregroundStyle(.tertiary).padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $studio.story)
                        .scrollContentBackground(.hidden)
                        .font(.system(size: 16)).lineSpacing(5).focused(writing)
                        .accessibilityLabel("剧情")
                }
                .font(.system(size: 16))
                .frame(height: 96)
                HStack(spacing: 18) {
                    Menu {
                        Picker("导演风格", selection: $studio.style) {
                            ForEach(studio.configuration?.styles ?? []) { lens in
                                Text(lens.name).tag(lens.id)
                            }
                        }.pickerStyle(.inline).labelsHidden()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "camera.aperture").font(.system(size: 15))
                            Text(studio.lens?.name ?? "导演风格")
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                    }
                    .help(studio.lens?.intro ?? "选择导演风格").fixedSize()
                    Menu {
                        Picker("画幅", selection: $studio.aspect) {
                            ForEach(studio.configuration?.aspects ?? [], id: \.self) { Text($0).tag($0) }
                        }
                        Picker("时长", selection: $studio.seconds) {
                            ForEach(studio.configuration?.lengths ?? [], id: \.self) { Text("\($0) 秒").tag($0) }
                        }
                    } label: {
                        Text("\(studio.aspect)  ·  \(studio.seconds) 秒")
                    }.help("画幅与时长").fixedSize()
                    Spacer()
                    if studio.canProduce {
                        Button("讨论") { studio.talking = true }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("先跟导演聊聊剧本和分镜")
                    }
                    Button {
                        studio.produce()
                    } label: {
                        Text("开始制作").font(.system(size: 13, weight: .medium))
                            .foregroundStyle(scheme == .dark ? .black : .white)
                            .padding(.horizontal, 18).frame(height: 34)
                            .background(Capsule().fill(Color.primary.opacity(studio.canProduce ? 1 : 0.68)))
                    }
                    .buttonStyle(.plain).disabled(!studio.canProduce).keyboardShortcut(
                        .return, modifiers: .command
                    )
                    .help("开始制作  ⌘↩")
                }
                .font(.system(size: 13))
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
            }
            .padding(16).padding(.top, 4)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .shadow(color: .black.opacity(0.055), radius: 12, y: 4)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.13), lineWidth: 1))
            Group {
                if let missing = studio.configuration?.missing, !missing.isEmpty {
                    Text("缺少制作工具  " + missing.joined(separator: "、"))
                } else if studio.story.unicodeScalars.count > 32000 {
                    Text("剧情请控制在 32000 字以内。")
                } else if studio.active != nil {
                    Text("当前作品完成后可以开始下一部。")
                } else {
                    Text(" ").accessibilityHidden(true)
                }
            }.font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 56).padding(.bottom, 72)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { writing.wrappedValue = true }
    }
}

struct MoviePlayer: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

struct Review: View {
    @EnvironmentObject var studio: Studio
    let film: Film

    var body: some View {
        VStack(spacing: 16) {
            Picker("视图", selection: $studio.page) {
                ForEach(Page.allCases, id: \.self) { page in Text(page.rawValue).tag(page) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 210)
            if !film.status.isEmpty {
                HStack(spacing: 12) {
                    if film.state == "running" { ProgressView().controlSize(.small) }
                    Text(film.status).foregroundStyle(.secondary).textSelection(.enabled)
                    if film.state == "running" { Button("停止制作") { studio.stop() } }
                }
            }
            switch studio.page {
            case .preview:
                if studio.movie != nil {
                    MoviePlayer(player: studio.player)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let shots = film.shots, shots.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                                    Button {
                                        studio.jump(shot)
                                    } label: {
                                        HStack(spacing: 9) {
                                            Text(shot.id).monospacedDigit().foregroundStyle(.secondary)
                                            Text(shot.beat).lineLimit(1).frame(maxWidth: 180)
                                        }
                                        .padding(.horizontal, 13).frame(height: 34)
                                        .background(
                                            Capsule().fill(
                                                Color.primary.opacity(
                                                    shot.id == studio.target
                                                        ? 0.16 : (index == studio.selection ? 0.09 : 0.03))))
                                    }.buttonStyle(.plain).help(shot.action)
                                }
                            }
                        }
                    }
                } else if let board = boardImage {
                    Image(nsImage: board).resizable().scaledToFit().frame(maxHeight: .infinity)
                } else {
                    Text(film.script ?? film.story ?? "").font(.body).lineSpacing(7)
                        .frame(maxWidth: 570, maxHeight: .infinity).textSelection(.enabled)
                }
            case .script:
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(film.title ?? "剧情").font(.title2.weight(.medium))
                        Text(film.script ?? film.story ?? "").font(.system(size: 16)).lineSpacing(10)
                    }.textSelection(.enabled).frame(maxWidth: 600, alignment: .leading).padding(.vertical, 32)
                }.frame(maxWidth: .infinity)
            case .board:
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let board = boardImage {
                            Image(nsImage: board).resizable().scaledToFit().clipShape(
                                RoundedRectangle(cornerRadius: 10))
                        }
                        ForEach(film.shots ?? []) { shot in
                            Button {
                                if studio.movie != nil { studio.jump(shot) }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("\(shot.id)   \(shot.beat)").font(.headline)
                                    Text(shot.action).lineSpacing(5)
                                    if let exit = shot.exit { Text("落幅  " + exit).foregroundStyle(.secondary) }
                                    Text(
                                        String(format: "%.2f – %.2f s     ", shot.start, shot.end) + shot.camera
                                    )
                                    .font(.callout).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Divider()
                        }
                        if film.shots == nil { Text("分镜尚未生成").foregroundStyle(.secondary) }
                    }.frame(maxWidth: 820).padding(.vertical)
                }.frame(maxWidth: .infinity)
            }
            if film.state == "ready", film.id != "demo", studio.active == nil {
                ChangeBar().id(film.id)
            }
        }
        .padding(.horizontal, 32).padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var boardImage: NSImage? {
        guard film.media?.contains("board.jpg") == true, let folder = studio.fileRoot else { return nil }
        return NSImage(contentsOf: folder.appendingPathComponent("out/board.jpg"))
    }
}
