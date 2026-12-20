import AVKit
import AppKit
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
    var displayName: String {
        if let title, !title.isEmpty { return title }
        return String((story ?? "新作品").prefix(24))
    }
    var status: String {
        switch state {
        case "running":
            if media?.contains("preview.mp4") == true { return "正在导出成片" }
            if media?.contains("board.jpg") == true { return "正在渲染小样" }
            if let target { return "正在修改镜头 " + target }
            if parent != nil { return "正在调整分镜" }
            return shots == nil ? "正在编写剧本与分镜" : "正在制作镜头"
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
    @Published var style = "wong_kar_wai"
    @Published var aspect = "16:9"
    @Published var seconds = 10
    @Published var page: Page = .preview { didSet { if page != .preview { player.pause() } } }
    @Published var message: String?
    @Published var movie: URL?
    @Published var isStarting = false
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
    var canProduce: Bool {
        online && configuration?.missing.isEmpty == true && active == nil && !isStarting
            && !story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && story.unicodeScalars.count <= 32000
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
                    if isStarting && conversationID == nil { draft = true }
                    message = error
                    isStarting = false
                    continue
                }
                if let config = reply.config { configuration = config }
                guard let current = reply.film else { continue }
                library = reply.films ?? []
                active = reply.active
                if fillOnSelect, let text = current.story {
                    story = text
                    style = current.style ?? style
                    aspect = current.aspect ?? aspect
                    seconds = Int(current.seconds)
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
        draft = false
        page = .preview
        fillOnSelect = fill
        send(["action": "select", "id": id])
    }

    func create() {
        draft = true
        story = ""
        loadConversation(nil)
        target = nil
        message = nil
        player.pause()
    }

    func revise() {
        target = nil
        loadConversation(nil)
        if let film, let text = film.story {
            story = text
            style = film.style ?? style
            aspect = film.aspect ?? aspect
            seconds = Int(film.seconds)
        }
        draft = true
        player.pause()
    }

    func produce(withDiscussion: Bool = false) {
        guard canProduce else { return }
        isStarting = true
        draft = false
        page = .preview
        fillOnSelect = false
        player.pause()
        let brief: [String: Any] = ["story": story, "style": style, "aspect": aspect, "seconds": seconds]
        send(["action": "produce", "brief": brief, "discussion": withDiscussion ? discussion : ""])
    }

    func scope(_ id: String?) {
        target = id
    }

    func modify(_ change: String, withDiscussion: Bool = false) {
        guard let film, film.state == "ready", active == nil, online, !isStarting else { return }
        player.pause()
        isStarting = true
        page = .preview
        var edit: [String: Any] = [
            "action": "modify", "id": film.id, "change": change, "discussion": withDiscussion ? discussion : "",
        ]
        if let target { edit["target"] = target }
        send(edit)
    }

    func discuss() async throws -> String {
        let script = draft ? story : (film?.script ?? "")
        let scenes: [[String: Any]] =
            draft
            ? []
            : (film?.shots ?? []).map { shot in
                [
                    "id": shot.id, "beat": shot.beat, "action": shot.action, "camera": shot.camera,
                    "start": shot.start, "end": shot.end, "entry": shot.entry ?? "", "exit": shot.exit ?? "",
                ]
            }
        let request: [String: Any] = [
            "story": script, "shots": scenes, "target": target ?? "全片", "dialogue": discussion,
            "previousChange": draft ? "" : (film?.change ?? ""),
            "previousDiscussion": draft ? "" : (film?.discussion ?? ""),
            "style": draft ? style : (film?.style ?? style),
            "seconds": draft ? seconds : Int(film?.seconds ?? Double(seconds)),
            "aspect": draft ? aspect : (film?.aspect ?? aspect),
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
        if let active { send(["action": "stop", "id": active]) }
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
        guard let movie else { return }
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
