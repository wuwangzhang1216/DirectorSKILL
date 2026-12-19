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
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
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
                    Button(action: ask) { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .buttonStyle(.plain).disabled(
                            question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                        .accessibilityLabel("发送")
                }
            }.padding(13).background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button("清空讨论") { studio.lines = [] }.disabled(busy || studio.lines.isEmpty)
                Spacer()
                Button(studio.draft ? "按方案制作" : "按方案修改") {
                    dismiss()
                    if studio.draft {
                        studio.produce(withDiscussion: true)
                    } else {
                        studio.modify("按照刚才讨论中最后确定的方案修改。", withDiscussion: true)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    changedShot || busy || studio.lines.last?.role != "导演" || studio.active != nil
                        || !question.isEmpty)
            }
        }
        .padding(22).frame(width: 540, height: 470)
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
        Menu {
            Button("全片 · 可重新拆镜") { studio.scope(nil) }
            Divider()
            ForEach(studio.film?.shots ?? []) { shot in
                Button(shot.id + "  " + shot.beat) { studio.jump(shot) }
            }
        } label: {
            Text(studio.target.map { "镜头 " + $0 } ?? "全片")
        }.menuStyle(.borderlessButton).fixedSize()
    }
}

struct ChangeBar: View {
    @EnvironmentObject var studio: Studio
    @State private var instruction = ""
    var body: some View {
        HStack(spacing: 14) {
            ScopeMenu()
            TextField(studio.target == nil ? "调整剧本、拆镜或节奏…" : "只改选中镜头，其他镜头保持不变…", text: $instruction)
                .textFieldStyle(.plain).onSubmit(submit)
            Button("讨论") {
                studio.player.pause()
                studio.pendingQuestion = instruction
                instruction = ""
                studio.talking = true
            }.buttonStyle(.plain).foregroundStyle(.secondary)
            Button(action: submit) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 24))
            }.buttonStyle(.plain).disabled(clean.isEmpty).accessibilityLabel("应用修改").help("修改并保存新版")
        }.padding(.horizontal, 16).padding(.vertical, 10)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: 720)
    }
    private var clean: String { instruction.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func submit() {
        guard !clean.isEmpty else { return }
        studio.modify(clean)
        instruction = ""
    }
}
