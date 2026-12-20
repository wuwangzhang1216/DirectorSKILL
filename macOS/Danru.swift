import AVKit
import AppKit
import SwiftUI

@main
struct Danru: App {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Danru"

    @StateObject private var studio = Studio()
    @State private var launched = false

    var body: some Scene {
        Window(Danru.displayName, id: "director") {
            DanruWindow(launched: launched)
                .environmentObject(studio)
                .frame(minWidth: 780, minHeight: 540)
                .onAppear {
                    launched = true
                    studio.connect()
                }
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

struct DanruWindow: View {
    let launched: Bool
    @EnvironmentObject var studio: Studio
    @StateObject private var menus = SelectorState()
    @Environment(\.colorScheme) private var scheme
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Selector(kind: .library) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 15)).frame(width: 18)
                }.help("作品库").accessibilityLabel("作品库")
                ToolIcon(symbol: "square.and.pencil", title: "新作品") {
                    studio.create()
                    writing = true
                }
                Spacer()
                if studio.draft {
                    if let active = studio.active {
                        Button("查看制作进度") { studio.choose(active, fill: false) }.buttonStyle(QuietButton())
                    }
                } else {
                    if let parent = studio.film?.parent {
                        ToolIcon(symbol: "arrow.uturn.backward", title: "上一版") { studio.choose(parent) }
                    }
                    if let folder = studio.fileRoot {
                        ToolIcon(symbol: "folder", title: "打开工程") { NSWorkspace.shared.open(folder) }
                    }
                    if studio.film?.story != nil {
                        ToolIcon(symbol: "doc.badge.plus", title: "用这段剧情再创作") {
                            studio.revise()
                            writing = true
                        }
                    }
                    ToolIcon(symbol: "square.and.arrow.up", title: "导出视频") { studio.exportMovie() }
                        .disabled(studio.movie == nil)
                }
            }
            .padding(.leading, 88).padding(.trailing, 12)
            .frame(height: 46)
            .background(WindowButtonInsets().allowsHitTesting(false))
            .overlay {
                if !studio.draft {
                    Text(studio.film?.title ?? "创作中")
                        .font(.system(size: 13, weight: .medium)).lineLimit(1).frame(maxWidth: 320)
                }
            }
            if studio.draft {
                Composer(writing: $writing, launched: launched)
            } else if studio.isStarting {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let film = studio.film {
                Review(film: film)
            }
        }
        .background(StudioPalette(scheme: scheme).canvas)
        .selectors(menus)
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: menus.active) { _, new in
            if studio.draft && new == nil { writing = true }
        }
        .onChange(of: studio.draft) { menus.active = nil }
        .sheet(isPresented: $studio.talking) { Conversation().environmentObject(studio) }
        .alert(
            Danru.displayName,
            isPresented: Binding(get: { studio.message != nil }, set: { if !$0 { studio.message = nil } })
        ) {
            Button("好") { studio.message = nil }
        } message: {
            Text(studio.message ?? "")
        }
    }
}

struct Composer: View {
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var menus: SelectorState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var writing: FocusState<Bool>.Binding
    let launched: Bool

    var body: some View {
        let colors = StudioPalette(scheme: scheme)
        VStack(spacing: 24) {
            Text("想拍一个怎样的故事？")
                .font(.system(size: 25, weight: .medium)).foregroundStyle(colors.ink)
                .overlay(alignment: .top) {
                    // Only the first app launch changes the trigger. The title never moves.
                    if !reduceMotion, let screen = NSImage(named: "Opening") {
                        KeyframeAnimator(initialValue: 0.0, trigger: launched) { opacity in
                            if opacity > 0 {
                                Image(nsImage: screen).resizable().interpolation(.high)
                                    .frame(width: 64, height: 64).offset(y: -58)
                                    .opacity(opacity).allowsHitTesting(false).accessibilityHidden(true)
                            }
                        } keyframes: { _ in
                            CubicKeyframe(0.82, duration: 0.38)
                            CubicKeyframe(0.0, duration: 0.52)
                        }
                    }
                }
            VStack(spacing: 12) {
                ZStack(alignment: .topLeading) {
                    // Let pasted screenplays grow the writing area, then keep the editor scrollable.
                    Text(studio.story + " ")
                        .lineSpacing(5).padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden().accessibilityHidden(true)
                    if studio.story.isEmpty {
                        Text("写下剧情，或粘贴剧本…").foregroundStyle(colors.hint)
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 60, maxHeight: 166, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
                .overlay {
                    TextEditor(text: $studio.story)
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(colors.ink).lineSpacing(5).focused(writing)
                        .accessibilityLabel("剧情")
                }
                .font(.system(size: 15))
                .padding(.horizontal, 3)
                HStack(spacing: 1) {
                    Selector(kind: .lens) {
                        SelectorLabel(title: studio.lens?.name ?? "导演风格", icon: "camera.aperture")
                    }.help(studio.lens?.intro ?? "选择导演风格")
                    Selector(kind: .ratio) {
                        SelectorLabel(title: studio.aspect, ratio: studio.aspect)
                    }.help("画幅")
                    Selector(kind: .duration) {
                        SelectorLabel(title: "\(studio.seconds) 秒", icon: "clock")
                    }.help("时长")
                    Spacer(minLength: 5)
                    if studio.canProduce {
                        Button {
                            studio.talking = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "bubble.left").font(.system(size: 14))
                                Text("讨论")
                            }
                        }.buttonStyle(QuietButton()).help("和导演讨论剧本和分镜")
                            .padding(.trailing, 6)
                    }
                    SendAction(label: "开始制作", enabled: studio.canProduce, size: 33) {
                        if menus.active == nil { studio.produce() }
                    }
                    .keyboardShortcut(.return, modifiers: .command).help("开始制作  ⌘↩")
                }
            }
            .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 11)
            .modifier(ComposerSurface(radius: 23, focused: writing.wrappedValue || menus.active != nil))
            .overlay(alignment: .bottom) {
                Group {
                    if let missing = studio.configuration?.missing, !missing.isEmpty {
                        Text("缺少制作工具  " + missing.joined(separator: "、"))
                    } else if studio.story.unicodeScalars.count > 32000 {
                        Text("剧情请控制在 32000 字以内。")
                    } else if studio.active != nil {
                        Text("当前作品完成后可以开始下一部。")
                    }
                }.font(.system(size: 12)).foregroundStyle(colors.muted).offset(y: 32)
            }
        }
        .frame(maxWidth: 676)
        .padding(.horizontal, 48).padding(.bottom, 88)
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
            HStack(spacing: 2) {
                ForEach(Page.allCases, id: \.self) { page in
                    Button(page.rawValue) { studio.page = page }
                        .buttonStyle(QuietButton(selected: studio.page == page, inset: 14, height: 28))
                        .accessibilityAddTraits(studio.page == page ? .isSelected : [])
                }
            }.padding(.top, 5)
            if !film.status.isEmpty {
                HStack(spacing: 12) {
                    if film.state == "running" { ProgressView().controlSize(.small) }
                    Text(film.status).foregroundStyle(.secondary).textSelection(.enabled)
                    if film.state == "running" {
                        Button("停止制作") { studio.stop() }.buttonStyle(QuietButton(selected: true))
                    }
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
                                    }
                                    .buttonStyle(
                                        QuietButton(
                                            selected: shot.id == studio.target
                                                || (studio.target == nil && index == studio.selection),
                                            inset: 12, height: 30)
                                    )
                                    .help(shot.action)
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
