import Foundation

struct PromptSource: Codable, Equatable {
    // Zero exists only in the optimization request. Production always receives the resolved length.
    static let automatic = 0
    let story: String
    let style: String
    let aspect: String
    let seconds: Int
}

struct PromptDraft: Decodable {
    var prompt: String
    let seconds: Int
    let reason: String
    let usage: [String: Int]?
    let elapsed: TimeInterval?
}

func stageSummary(_ label: String, elapsed: TimeInterval?, usage: [String: Int]?) -> String? {
    var values: [String] = []
    if let elapsed {
        values.append(String(format: "%.1f 秒", elapsed))
    }
    // Match Codex CLI's usage display. Cached input is included in the input count.
    if let input = usage?["input_tokens"], let cached = usage?["cached_input_tokens"],
       let output = usage?["output_tokens"], cached >= 0, input >= cached, output >= 0,
       output <= Int.max - (input - cached) {
        values.append("\((input - cached + output).formatted()) tokens（不含缓存）")
    }
    return values.isEmpty ? nil : label + "  " + values.joined(separator: " · ")
}

struct DurationChoice {
    let suggested: Int

    // Restrict detection to a heading or explicit duration field, never a shot timing in the body.
    static func detect(in story: String) -> Int? {
        let header = String(story.prefix(500).split(whereSeparator: \.isNewline).prefix(6).joined(separator: "\n"))
        let pattern = #"(?m)^[ \t#*《【]*(?:(?:总时长|片长|成片时长|时长|全片)[ \t：:约为*]*)?([1-9][0-9]{0,2})[ \t]*(秒|分钟)(?=[ \t，,。·*】》]|$|超|电影|短片|动画|视频|广告|剧本)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
              let digits = Range(match.range(at: 1), in: header),
              let unit = Range(match.range(at: 2), in: header),
              let value = Int(header[digits]) else { return nil }
        return value * (header[unit] == "分钟" ? 60 : 1)
    }
}

enum ProductionPhase: Equatable {
    case starting, writing, generating, reviewing, repairing, rendering
    case revising(String?), drawing, preview, final, checking, stopping
    var label: String {
        switch self {
        case .starting: return "正在生成视频"
        case .writing: return "正在拆解剧本"
        case .generating: return "正在生成视频"
        case .reviewing: return "正在精修画面"
        case .repairing: return "正在校正镜头"
        case .rendering: return "正在渲染画面"
        case .revising(let shot): return shot.map { "正在修改镜头 " + $0 } ?? "正在调整分镜"
        case .drawing: return "正在绘制分镜画面"
        case .preview: return "正在渲染小样"
        case .final: return "正在合成影片"
        case .checking: return "正在检查成片"
        case .stopping: return "正在停止制作"
        }
    }

}

extension Film {
    var qualityLabel: String? {
        guard quality == "cinema4k" else { return nil }
        if aspect == "1:1" {
            guard let size, size.count == 2 else { return nil }
            return "\(size[0]) × \(size[1])"
        }
        return "4K"
    }

    var productionSummary: String {
        let mode = durationMode == "auto" ? "自动 · " : ""
        let format = [qualityLabel, aspect, mode + "\(Int(seconds)) 秒"]
            .compactMap { $0 }.joined(separator: " · ")
        return [format, durationMode == "auto" ? durationReason : nil,
                stageSummary(parent == nil ? "优化提示词" : "原提示词优化", elapsed: optimizationElapsed, usage: optimizationUsage),
                stageSummary(parent == nil ? "生成视频" : "本次修改", elapsed: productionElapsed, usage: productionUsage)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var renderPercent: Int? {
        guard state == "running", productionStage == "rendering",
              let renderedFrames, let totalFrames, totalFrames > 0,
              (0...totalFrames).contains(renderedFrames), renderedFrames <= Int.max / 100 else { return nil }
        return renderedFrames * 100 / totalFrames
    }

    /// Prefer the worker's live stage. Older projects report only published artifacts.
    var phase: ProductionPhase {
        switch productionStage {
        case "reviewing": return .reviewing
        case "repairing": return .repairing
        case "rendering": return .rendering
        case "checking": return .checking
        default: break
        }
        if media?.contains("final.mp4") == true { return .checking }
        if optimizedPrompt != nil {
            if media?.contains("director.md") == true { return .rendering }
            return parent != nil ? .revising(target) : .generating
        }
        if media?.contains("preview.mp4") == true { return .final }
        if media?.contains("board.jpg") == true { return .preview }
        if parent != nil { return .revising(target) }
        if shots?.isEmpty == false { return .drawing }
        return .writing
    }
}
