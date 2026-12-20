import AppKit
import SwiftUI

struct Line: Identifiable {
    let id = UUID()
    let role: String
    let text: String
    var target: String? = nil
}

struct Conversation: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @StateObject private var menus = SelectorState()
    @State private var question = ""
    @State private var busy = false
    @State private var problem = ""
    @FocusState private var focused: Bool

    private var changedShot: Bool {
        guard let shot = studio.target, let last = studio.lines.last else { return false }
        return shot != last.target
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                if studio.draft { Text("讨论剧本").font(.headline) } else { ScopeMenu().disabled(busy) }
                Spacer()
                ToolIcon(symbol: "xmark", title: "关闭") { dismiss() }.disabled(busy)
            }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(studio.draft ? studio.story : studio.film?.script ?? "")
                            .foregroundStyle(.secondary).textSelection(.enabled)
                        ForEach(studio.lines) { line in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(line.role).foregroundStyle(.secondary).font(.caption)
                                Text(line.text).textSelection(.enabled)
                            }.id(line.id)
                        }
                    }.lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: studio.lines.count) {
                    if let id = studio.lines.last?.id { reader.scrollTo(id, anchor: .bottom) }
                }
            }
            if !problem.isEmpty {
                Text(problem).foregroundStyle(.secondary)
            } else if changedShot {
                Text("已切换镜头，先聊聊这一镜的调整。").foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                TextField("想怎么调整剧情或拆镜？", text: $question, axis: .vertical)
                    .lineLimit(1...5).textFieldStyle(.plain).focused($focused)
                    .onSubmit(ask)
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    SendAction(
                        label: "发送", enabled: !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        size: 28, action: ask)
                }
            }.padding(10).padding(.leading, 4).modifier(ComposerSurface(radius: 18, focused: focused))
            HStack {
                Button("清空讨论") { studio.lines = [] }.buttonStyle(QuietButton()).disabled(
                    busy || studio.lines.isEmpty)
                Spacer()
                Button(studio.draft ? "按方案制作" : "按方案修改") {
                    dismiss()
                    if studio.draft {
                        studio.produce(withDiscussion: true)
                    } else {
                        studio.modify("按照刚才讨论中最后确定的方案修改。", withDiscussion: true)
                    }
                }
                .buttonStyle(ActionButton())
                .disabled(
                    changedShot || busy || studio.lines.last?.role != "导演" || studio.active != nil
                        || !question.isEmpty)
            }
        }
        .padding(22).frame(width: 540, height: 470)
        .selectors(menus)
        .onExitCommand {
            if menus.active != nil { menus.active = nil } else if !busy { dismiss() }
        }
        .interactiveDismissDisabled(busy)
        .onAppear {
            focused = true
            question = studio.pendingQuestion
            studio.pendingQuestion = ""
        }
    }

    private func ask() {
        guard !busy, !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let role = studio.draft ? "你" : "你 · " + (studio.target.map { "镜头 " + $0 } ?? "全片")
        studio.lines.append(Line(role: role, text: question))
        question = ""
        problem = ""
        busy = true
        Task {
            do {
                let answer = try await studio.discuss()
                studio.lines.append(Line(role: "导演", text: answer, target: studio.target))
            } catch {
                problem = "讨论未完成，请检查 Codex 登录后重试。"
                question = studio.lines.popLast()?.text ?? ""
            }
            busy = false
            focused = true
        }
    }
}

struct ScopeMenu: View {
    @EnvironmentObject var studio: Studio
    var body: some View {
        Selector(kind: .scope) {
            SelectorLabel(title: studio.target.map { "镜头 " + $0 } ?? "全片", icon: "film")
        }.help("切换镜头或选择全片重新拆镜")
    }
}

struct ChangeBar: View {
    @EnvironmentObject var studio: Studio
    @FocusState private var focused: Bool
    @State private var instruction = ""
    var body: some View {
        HStack(spacing: 7) {
            ScopeMenu()
            TextField(studio.target == nil ? "调整剧本、拆镜或节奏…" : "只改选中镜头，其他镜头保持不变…", text: $instruction)
                .textFieldStyle(.plain).focused($focused).onSubmit(submit)
            Button("讨论") {
                studio.player.pause()
                studio.pendingQuestion = instruction
                instruction = ""
                studio.talking = true
            }.buttonStyle(QuietButton())
            SendAction(label: "应用修改", enabled: !clean.isEmpty, size: 30, action: submit).help("修改并保存新版")
        }.padding(.horizontal, 10).padding(.vertical, 9)
            .modifier(ComposerSurface(radius: 20, focused: focused))
            .frame(maxWidth: 720)
    }
    private var clean: String { instruction.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func submit() {
        guard !clean.isEmpty else { return }
        studio.modify(clean)
        instruction = ""
    }
}
