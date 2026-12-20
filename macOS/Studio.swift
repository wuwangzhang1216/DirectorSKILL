import AVKit
import AppKit
import Darwin
import SwiftUI
import UniformTypeIdentifiers

struct Lens: Decodable, Identifiable {
    let id: String
    let name: String
    let intro: String
}

struct Configuration: Decodable {
    let styles: [Lens]
    let aspects: [String]
    let lengths: [Int]
    let missing: [String]
}

struct Shot: Decodable, Identifiable {
    let id: String
    let beat: String
    let action: String
    let camera: String
    let entry: String?
    let exit: String?
    let start: Double
    let end: Double
}

struct Film: Decodable, Identifiable {
    let id: String
    let state: String
    let parent: String?
    let change: String?
    let target: String?
    let discussion: String?
    let seconds: Double
    let title: String?
    let style: String?
    let aspect: String?
    let story: String?
    let script: String?
    let shots: [Shot]?
    let media: [String]?
    let size: [Int]?
    let fps: Int?
    let error: String?
    let created: TimeInterval?
    let optimizedPrompt: String?
    let durationMode: String?
    let durationReason: String?
    let quality: String?
    let optimizationElapsed: TimeInterval?
    let optimizationUsage: [String: Int]?
    let productionElapsed: TimeInterval?
    let productionUsage: [String: Int]?
    let productionStage: String?
    let renderedFrames: Int?
    let totalFrames: Int?

    var displayName: String {
        if let title, !title.isEmpty { return title }
        if let name = Screenplay.title(from: story ?? "") { return name }
        return String((story ?? "新作品").prefix(24)).replacingOccurrences(of: "\n", with: " ")
    }
    var status: String {
        switch state {
        case "running": return phase.label
        case "cancelled": return "已停止制作"
        case "failed": return error ?? "未完成导出"
        case "interrupted": return "上次制作已中断"
        default: return ""
        }
    }
}

struct Response: Decodable {
    let config: Configuration?
    let films: [Film]?
    let film: Film?
    let active: String?
    let error: String?
}

enum Page: String, CaseIterable {
    case preview = "预览"
    case script = "剧本"
    case board = "分镜"
}

@MainActor
final class Studio: ObservableObject {
    @Published var configuration: Configuration?
    @Published var library: [Film] = []
    @Published var film: Film?
    @Published var active: String?
    @Published var story = ""
    @Published var composing = false {
        didSet { if composing && isOptimizing { cancelOptimization() } }
    }
    @Published private var polished: (source: PromptSource, result: PromptDraft)?
    @Published private var viewingStory = false
    @Published private var optimization: Process?
    var isOptimizing: Bool { optimization != nil }
    var hasPrompt: Bool { polished?.source == promptSource }
    var editingPrompt: Bool { hasPrompt && !viewingStory }
    var editorText: String {
        get { editingPrompt ? (polished?.result.prompt ?? "") : story }
        set {
            if isOptimizing { cancelOptimization() }
            if editingPrompt { polished?.result.prompt = newValue } else { story = newValue }
        }
    }
    private var promptSource: PromptSource { PromptSource(story: story, style: style, aspect: aspect, seconds: seconds) }
    func switchText() { if !composing { viewingStory.toggle() } }

    @Published var style = "wong_kar_wai"
    @Published var aspect = "16:9"
    @Published var seconds = PromptSource.automatic
    var automaticDuration: Bool { seconds == PromptSource.automatic }
    var outputSeconds: Int? { automaticDuration ? (hasPrompt ? polished?.result.seconds : nil) : seconds }
    var durationLabel: String {
        guard let outputSeconds else { return "自动" }
        return (automaticDuration ? "自动 · " : "") + "\(outputSeconds) 秒"
    }
    var durationHelp: String {
        let hint = automaticDuration ? "根据剧情、动作和对白自动选择时长" : "手动指定视频时长"
        guard hasPrompt, let result = polished?.result else { return hint }
        return [automaticDuration && !result.reason.isEmpty ? result.reason : hint,
                stageSummary("优化提示词", elapsed: result.elapsed, usage: result.usage)]
            .compactMap { $0 }.joined(separator: "\n")
    }
    @Published var page: Page = .preview { didSet { if page != .preview { player.pause() } } }
    @Published var message: String?
    @Published var movie: URL?
    @Published var isStarting = false
    @Published private(set) var stoppingID: String?
    @Published var durationChoice: DurationChoice?
    private(set) var startingRevision = false
    @Published var selection = 0
    @Published var online = false
    @Published var draft = true

    @Published var target: String?
    @Published var talking = false
    @Published var pendingQuestion = ""
    @Published var lines: [Line] = []
    private var conversationID: String?
    private var threads: [String: [Line]] = [:]

    func loadConversation(_ id: String?) {
        if let previous = conversationID { threads[previous] = lines }
        conversationID = id
        lines = id.flatMap { threads[$0] } ?? []
        pendingQuestion = ""
    }

    var discussion: String { lines.map { $0.role + "：" + $0.text }.joined(separator: "\n") }
    let player = AVPlayer()
    let resources = Bundle.main.resourceURL!.appendingPathComponent("DirectorSKILL")
    let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/DirectorSKILL")
    private let worker = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private var timer: Timer?
    private var timeObserver: Any?
    private var expecting = 0
    private var fillOnSelect = false

    var lens: Lens? { configuration?.styles.first { $0.id == style } }
    var fileRoot: URL? {
        guard let id = film?.id, id != "demo" else { return nil }
        return root.appendingPathComponent(id)
    }
    var canExport: Bool {
        !draft && !isStarting && film?.state == "ready" && movie != nil
    }
    var missingTools: [String] {
        let missing = configuration?.missing ?? []
        return editingPrompt ? missing : missing.filter { $0 == "codex" }
    }
    var canSubmit: Bool {
        online && configuration != nil && missingTools.isEmpty && (!editingPrompt || active == nil)
            && !composing && !isStarting && !isOptimizing
            && !editorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && editorText.unicodeScalars.count <= 32000 && story.unicodeScalars.count <= 32000
    }

    func connect() {
        guard !worker.isRunning else { return }
        let fm = FileManager.default
        let configured =
            (try? String(
                contentsOf: resources.appendingPathComponent("interpreter"),
                encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let search = [configured, "/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        guard let python = search.compactMap({ $0 }).first(where: fm.isExecutableFile) else {
            message = "找不到 Python 3，请安装渲染环境后重新打开。"
            return
        }
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [
            URL(fileURLWithPath: python).deletingLastPathComponent().path,
            "/opt/homebrew/bin", "/usr/local/bin", fm.homeDirectoryForCurrentUser.path + "/.local/bin",
            env["PATH"] ?? "/usr/bin:/bin",
        ].joined(separator: ":")
        worker.environment = env
        worker.executableURL = URL(fileURLWithPath: python)
        worker.currentDirectoryURL = resources
        worker.arguments = ["-B", "-u", resources.appendingPathComponent("scripts/desktop.py").path, root.path]
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        worker.standardInput = input
        worker.standardOutput = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let bytes = handle.availableData
            if bytes.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async { self?.receive(bytes) }
        }
        worker.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.online = false
                self?.active = nil
                self?.stoppingID = nil
                self?.isStarting = false
                self?.message = "制作进程已退出。请检查 Python 3.10+ 环境并重新启动 \(Danru.displayName)。"
            }
        }
        do {
            try worker.run()
            online = true
            send(["action": "load"])
        } catch { message = error.localizedDescription }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.active != nil, self.expecting == 0, let id = self.film?.id else { return }
                self.send(["action": "select", "id": id])
            }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 20),
            queue: .main
        ) { [weak self] t in
            Task { @MainActor in
                guard let self, let cuts = self.film?.shots else { return }
                let index = cuts.lastIndex { $0.start <= t.seconds + 0.0001 } ?? 0
                if self.selection != index { self.selection = index }
            }
        }
    }

    func shutdown() {
        cancelOptimization()
        timer?.invalidate()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        try? input.fileHandleForWriting.close()
        player.pause()
    }

    private func send(_ request: [String: Any]) {
        guard worker.isRunning else { return }
        do {
            var data = try JSONSerialization.data(withJSONObject: request)
            data.append(10)
            try input.fileHandleForWriting.write(contentsOf: data)
            expecting += 1
        } catch {
            message = error.localizedDescription
            stoppingID = nil
            isStarting = false
        }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[..<end]
            buffer.removeSubrange(...end)
            expecting = max(0, expecting - 1)
            do {
                let reply = try JSONDecoder().decode(Response.self, from: line)
                if let error = reply.error {
                    stoppingID = nil
                    if isStarting && !startingRevision { draft = true }
                    message = error
                    isStarting = false
                    continue
                }
                if let config = reply.config { configuration = config }
                guard let current = reply.film else { continue }
                library = reply.films ?? []
                active = reply.active
                if stoppingID != active { stoppingID = nil }
                if fillOnSelect, let text = current.story {
                    story = text
                    style = current.style ?? style
                    aspect = current.aspect ?? aspect
                    seconds = current.durationMode == "auto" ? PromptSource.automatic : Int(current.seconds)
                }
                fillOnSelect = false
                isStarting = false
                if !draft && conversationID != current.id {
                    target = nil
                    loadConversation(current.id)
                }
                film = current
                updateMovie(current)
            } catch {
                message = error.localizedDescription
                stoppingID = nil
                isStarting = false
            }
        }
    }

    private func updateMovie(_ film: Film) {
        var url: URL?
        if film.id == "demo" {
            url = resources.appendingPathComponent("assets/pond.mp4")
        } else if film.state == "ready", film.media?.contains("final.mp4") == true {
            url = fileRoot?.appendingPathComponent("out/final.mp4")
        } else if film.media?.contains("preview.mp4") == true {
            url = fileRoot?.appendingPathComponent("out/preview.mp4")
        }
        guard movie != url else { return }
        player.pause()
        selection = 0
        movie = url
        player.replaceCurrentItem(with: url.map(AVPlayerItem.init(url:)))
    }

    func choose(_ id: String, fill: Bool = true) {
        cancelOptimization()
        draft = false
        page = .preview
        fillOnSelect = fill
        send(["action": "select", "id": id])
    }

    func create() {
        cancelOptimization()
        fillOnSelect = false
        durationChoice = nil
        seconds = PromptSource.automatic
        composing = false
        polished = nil
        viewingStory = false
        draft = true
        story = ""
        loadConversation(nil)
        target = nil
        message = nil
        player.pause()
    }

    func revise() {
        composing = false
        target = nil
        loadConversation(nil)
        if let film, let text = film.story {
            story = text
            style = film.style ?? style
            aspect = film.aspect ?? aspect
            seconds = film.durationMode == "auto" ? PromptSource.automatic : Int(film.seconds)
            polished = film.optimizedPrompt.map {
                (promptSource, PromptDraft(prompt: $0, seconds: Int(film.seconds), reason: film.durationReason ?? "",
                                           usage: film.optimizationUsage, elapsed: film.optimizationElapsed))
            }
            viewingStory = false
        }
        draft = true
        player.pause()
    }

    func submit(confirmed: Bool = false) {
        guard draft, canSubmit else { return }
        if editingPrompt, let result = polished?.result {
            generate(result)
            return
        }
        if !automaticDuration, !confirmed, let suggested = DurationChoice.detect(in: story),
           suggested != seconds, configuration?.lengths.contains(suggested) == true {
            durationChoice = DurationChoice(suggested: suggested)
            return
        }
        let source = promptSource
        do {
            let process = Process()
            let input = Pipe()
            let output = Pipe()
            let bytes = try JSONEncoder().encode(source)
            process.executableURL = worker.executableURL
            process.arguments = ["-B", resources.appendingPathComponent("scripts/desktop.py").path, "--polish"]
            process.environment = worker.environment
            _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            optimization = process
            Task {
                let response = await Task.detached { () -> PromptDraft? in
                    do {
                        try input.fileHandleForWriting.write(contentsOf: bytes)
                        try input.fileHandleForWriting.close()
                        let data = output.fileHandleForReading.readDataToEndOfFile()
                        process.waitUntilExit()
                        guard process.terminationStatus == 0 else { return nil }
                        return try JSONDecoder().decode(PromptDraft.self, from: data)
                    } catch {
                        try? input.fileHandleForWriting.close()
                        if process.isRunning { process.terminate() }
                        return nil
                    }
                }.value
                guard optimization === process else { return }
                optimization = nil
                guard draft, source == promptSource else { return }
                guard let response, configuration?.lengths.contains(response.seconds) == true,
                      response.seconds > 0, automaticDuration || response.seconds == seconds,
                      !response.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      response.prompt.unicodeScalars.count <= 32000 else {
                    message = "提示词优化未完成，原文已保留。请检查 Codex 登录后重试。"
                    return
                }
                polished = (source, response)
                viewingStory = false
            }
        } catch {
            message = "无法启动提示词优化，原文已保留。"
        }
    }

    func cancelOptimization() {
        if let optimization, optimization.isRunning { optimization.terminate() }
        optimization = nil
    }

    private func generate(_ result: PromptDraft) {
        startingRevision = false
        isStarting = true
        draft = false
        page = .preview
        fillOnSelect = false
        player.pause()
        var brief: [String: Any] = [
            "story": story, "style": style, "aspect": aspect,
            "seconds": result.seconds, "optimizedPrompt": result.prompt,
            "durationMode": automaticDuration ? "auto" : "manual", "durationReason": result.reason,
        ]
        brief["optimizationElapsed"] = result.elapsed
        brief["optimizationUsage"] = result.usage
        send(["action": "produce", "brief": brief])
    }

    func scope(_ id: String?) {
        target = (film?.shots?.count ?? 0) > 1 ? id : nil
    }

    func modify(_ change: String, withDiscussion: Bool = false) {
        guard let film, film.state == "ready", active == nil, online, !isStarting else { return }
        player.pause()
        startingRevision = true
        isStarting = true
        page = .preview
        var edit: [String: Any] = [
            "action": "modify", "id": film.id, "change": change, "discussion": withDiscussion ? discussion : "",
        ]
        if let target { edit["target"] = target }
        send(edit)
    }

    func discuss() async throws -> String {
        guard !draft, let film else { throw CocoaError(.fileReadUnknown) }
        let scenes: [[String: Any]] = (film.shots ?? []).map { shot in
            [
                "id": shot.id, "beat": shot.beat, "action": shot.action, "camera": shot.camera,
                "start": shot.start, "end": shot.end, "entry": shot.entry ?? "", "exit": shot.exit ?? "",
            ]
        }
        let request: [String: Any] = [
            "story": film.optimizedPrompt ?? film.script ?? "", "shots": scenes,
            "target": target ?? "全片", "dialogue": discussion,
            "previousChange": film.change ?? "", "previousDiscussion": film.discussion ?? "",
            "style": film.style ?? style, "seconds": Int(film.seconds), "aspect": film.aspect ?? aspect,
        ]
        let bytes = try JSONSerialization.data(withJSONObject: request)
        let interpreter = worker.executableURL
        let env = worker.environment
        let path = resources.appendingPathComponent("scripts/desktop.py").path
        return try await Task.detached {
            let child = Process()
            child.executableURL = interpreter
            child.arguments = ["-B", path, "--discuss"]
            child.environment = env
            let stdin = Pipe()
            let stdout = Pipe()
            _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            child.standardInput = stdin
            child.standardOutput = stdout
            try child.run()
            try stdin.fileHandleForWriting.write(contentsOf: bytes)
            try stdin.fileHandleForWriting.close()
            let response = stdout.fileHandleForReading.readDataToEndOfFile()
            child.waitUntilExit()
            guard child.terminationStatus == 0, let answer = String(data: response, encoding: .utf8),
                !answer.isEmpty
            else { throw CocoaError(.fileReadUnknown) }
            return answer.trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }

    func stop() {
        guard let active, active == film?.id, stoppingID == nil, online else { return }
        stoppingID = active
        send(["action": "stop", "id": active])
    }

    func jump(_ shot: Shot) {
        scope(shot.id)
        player.pause()
        page = .preview
        player.seek(
            to: CMTime(seconds: shot.start, preferredTimescale: 120000),
            toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func exportMovie() {
        guard canExport, let movie else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = (film?.displayName ?? Danru.displayName) + ".mp4"
        guard panel.runModal() == .OK, let destination = panel.url, destination != movie else { return }
        do {
            let data = try Data(contentsOf: movie, options: .mappedIfSafe)
            try data.write(to: destination, options: .atomic)
        } catch { message = error.localizedDescription }
    }
}
