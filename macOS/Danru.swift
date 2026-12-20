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
                Button("新作品") { studio.create() }.keyboardShortcut("n").disabled(studio.isStarting)
                Button("导出视频…") { studio.exportMovie() }
                    .keyboardShortcut("s").disabled(!studio.canExport)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Selector(kind: .library) {
                    Glyph(.history, size: 20)
                }.help("作品库").accessibilityLabel("作品库")
                ToolIcon(symbol: .compose, title: "新作品") {
                    studio.create()
                    writing = true
                }
                Spacer()
                if studio.draft {
                    if let active = studio.active {
                        Button("查看制作进度") { studio.choose(active, fill: false) }.buttonStyle(QuietButton())
                    }
                } else if !studio.isStarting {
                    if let parent = studio.film?.parent {
                        ToolIcon(symbol: .version, title: "上一版") { studio.choose(parent) }
                    }
                    if studio.film?.optimizedPrompt != nil {
                        ToolIcon(symbol: studio.page == .script ? .play : .script,
                                 title: studio.page == .script ? "返回视频" : (studio.film?.parent == nil ? "查看提示词" : "查看原提示词")) {
                            studio.page = studio.page == .script ? .preview : .script
                        }
                    }
                    if let folder = studio.fileRoot {
                        ToolIcon(symbol: .folder, title: "打开工程") { NSWorkspace.shared.open(folder) }
                    }
                    if studio.film?.story != nil {
                        ToolIcon(symbol: .copy, title: "用这段剧情再创作") {
                            studio.revise()
                            writing = true
                        }
                    }
                    if studio.canExport {
                        ToolIcon(symbol: .export, title: "导出视频") { studio.exportMovie() }
                    }
                }
            }
            .disabled(studio.isStarting)
            .padding(.leading, 90).padding(.trailing, 12)
            .frame(height: 48)
            .background(WindowButtonInsets().allowsHitTesting(false))
            .overlay {
                if !studio.draft {
                    if studio.isStarting || studio.film?.optimizedPrompt != nil {
                        Text(studio.isStarting ? "" : studio.film?.title ?? Screenplay.title(from: studio.film?.story ?? studio.story) ?? "")
                            .font(.system(size: 13, weight: .medium)).lineLimit(1).frame(maxWidth: 318)
                            .help(studio.isStarting ? "" : studio.film?.productionSummary ?? "")
                    } else {
                        ReviewTabs()
                    }
                }
            }
            ZStack {
                if studio.draft {
                    Composer(writing: $writing, launched: launched)
                } else if studio.isStarting {
                    ProductionWait(film: nil).padding(.bottom, 56)
                } else if let film = studio.film {
                    Review(film: film)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: studio.draft)
        }
        .background(StudioPalette(scheme: scheme).canvas)
        .selectors(menus)
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: menus.active) { _, new in
            if studio.draft && new == nil { writing = true }
        }
        .onChange(of: studio.draft) { menus.active = nil }
        .sheet(isPresented: $studio.talking) { Conversation().environmentObject(studio) }
        .alert("选择成片时长", isPresented: Binding(
            get: { studio.durationChoice != nil },
            set: { if !$0 { studio.durationChoice = nil } }
        ), presenting: studio.durationChoice) { choice in
            Button("按剧本制作 \(choice.suggested) 秒") {
                studio.seconds = choice.suggested
                studio.submit(confirmed: true)
            }
            Button("保留 \(studio.seconds) 秒") {
                studio.submit(confirmed: true)
            }
            Button("取消", role: .cancel) {}
        } message: { choice in
            Text("剧本中写的是 \(choice.suggested) 秒，当前选择了 \(studio.seconds) 秒。镜头会按所选时长重新安排。")
        }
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
            Text(studio.editingPrompt ? "视频提示词" : "想拍一个怎样的故事？")
                .font(.system(size: 25, weight: .medium)).foregroundStyle(colors.ink)
                .contentTransition(.opacity)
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
                StoryEditor(text: $studio.editorText, writing: writing,
                            composing: $studio.composing, isPrompt: studio.editingPrompt)
                    .id(studio.editingPrompt)
                    .padding(.horizontal, 3)
                HStack(spacing: 1) {
                    Group {
                        Selector(kind: .lens) {
                            SelectorLabel(title: studio.lens?.name ?? "导演风格", icon: .director)
                        }.help(studio.lens?.intro ?? "选择导演风格")
                        Selector(kind: .ratio) {
                            SelectorLabel(title: studio.aspect, ratio: studio.aspect)
                        }.help("画幅")
                        Selector(kind: .duration) {
                            SelectorLabel(title: studio.durationLabel, icon: .clock)
                        }.help(studio.durationHelp)
                    }.disabled(studio.isOptimizing || studio.composing)
                    Spacer(minLength: 5)
                    submitControls
                }
            }
            .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 11)
            .modifier(ComposerSurface(radius: 23, focused: writing.wrappedValue || menus.active != nil))
            .overlay(alignment: .bottom) {
                Group {
                    if !studio.missingTools.isEmpty {
                        Text("缺少制作工具  " + studio.missingTools.joined(separator: "、"))
                    } else if studio.editorText.unicodeScalars.count > 32000 {
                        Text("请将内容控制在 32000 字以内。")
                    } else if studio.editingPrompt && studio.active != nil {
                        Text("当前作品完成后可以开始下一部。")
                    }
                }.font(.system(size: 12)).foregroundStyle(colors.muted).offset(y: 32)
            }
        }
        .frame(maxWidth: 676)
        .padding(.horizontal, 48).padding(.bottom, 88)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { writing.wrappedValue = true }
        .onChange(of: studio.editingPrompt) { writing.wrappedValue = true }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: studio.editingPrompt)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: studio.isOptimizing)
    }

    @ViewBuilder private var submitControls: some View {
        if studio.isOptimizing {
            ThinkingText("正在优化提示词").font(.system(size: 13)).padding(.trailing, 11)
            Button { studio.cancelOptimization() } label: { Glyph(.stop, size: 19) }
                .buttonStyle(ActionButton(size: 33, round: true))
                .help("停止优化").accessibilityLabel("停止优化")
        } else {
            if studio.hasPrompt {
                Button(studio.editingPrompt ? "原文" : "提示词") { studio.switchText() }
                    .buttonStyle(QuietButton(round: true))
                    .padding(.trailing, 6)
            }
            Button {
                if menus.active == nil { studio.submit() }
            } label: {
                HStack(spacing: 5) {
                    Text(studio.editingPrompt ? "生成视频" : "优化提示词")
                    Glyph(studio.editingPrompt ? .playTriangle : .send, size: 16)
                }
            }
            .buttonStyle(ActionButton(size: 33)).disabled(!studio.canSubmit)
            .keyboardShortcut(.return, modifiers: .command)
            .help(studio.editingPrompt ? "用当前提示词生成视频  ⌘↩" : "按所选导演风格优化提示词  ⌘↩")
        }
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
