import Foundation

struct PromptSource: Codable, Equatable {
    let story: String
    let style: String
    let aspect: String
    let seconds: Int
}

struct PromptDraft {
    let source: PromptSource
    var text: String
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
    case starting, writing, generating, rendering, revising(String?), drawing, preview, final, checking, stopping
    var label: String {
        switch self {
        case .starting: return "正在生成视频"
        case .writing: return "正在拆解剧本"
        case .generating: return "正在生成视频"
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
    /// Ordered by published artifacts. A revision starts with a copy of its parent's plan.
    var phase: ProductionPhase {
        if media?.contains("final.mp4") == true { return .checking }
        if optimizedPrompt != nil {
            if parent != nil { return .revising(target) }
            return media?.contains("director.md") == true ? .rendering : .generating
        }
        if media?.contains("preview.mp4") == true { return .final }
        if media?.contains("board.jpg") == true { return .preview }
        if parent != nil { return .revising(target) }
        if shots?.isEmpty == false { return .drawing }
        return .writing
    }
}
