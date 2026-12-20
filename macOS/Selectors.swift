import AppKit
import SwiftUI

enum SelectorKind: String {
    case lens = "导演风格"
    case ratio = "画幅"
    case duration = "时长"
    case library = "作品库"
    case scope = "修改范围"

    var width: CGFloat {
        switch self {
        case .lens: return 242
        case .duration: return 136
        case .ratio: return 152
        case .library: return 286
        case .scope: return 218
        }
    }
}

private struct Option: Identifiable {
    let id: String
    let title: String
    var detail = ""
    var icon: String?
    var selected = false
}

final class SelectorState: ObservableObject {
    @Published var active: SelectorKind?
}

private struct SelectorAnchors: PreferenceKey {
    static var defaultValue: [SelectorKind: Anchor<CGRect>] { [:] }
    static func reduce(
        value: inout [SelectorKind: Anchor<CGRect>], nextValue: () -> [SelectorKind: Anchor<CGRect>]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct Selector<Label: View>: View {
    let kind: SelectorKind
    @ViewBuilder let label: () -> Label
    @EnvironmentObject private var menus: SelectorState

    var body: some View {
        Button {
            menus.active = kind
        } label: {
            label()
        }
        .buttonStyle(
            kind == .library
                ? QuietButton.tool(selected: menus.active == kind)
                : QuietButton(selected: menus.active == kind, height: 30)
        )
        .accessibilityHint("展开" + kind.rawValue)
        .anchorPreference(key: SelectorAnchors.self, value: .bounds) { [kind: $0] }
    }
}

extension View {
    /// Keep the panel inside its own window, including when invoked from the discussion sheet.
    func selectors(_ menus: SelectorState) -> some View {
        let active = menus.active
        return self.overlayPreferenceValue(SelectorAnchors.self) { anchors in
            GeometryReader { geo in
                if let kind = active, let anchor = anchors[kind] {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { location in
                            menus.active =
                                anchors.first { key, target in
                                    key != kind && geo[target].contains(location)
                                }?.key
                        }
                        .accessibilityHidden(true)
                    ChoicePanel(kind: kind, source: geo[anchor], bounds: geo.size)
                        .id(kind)
                }
            }
        }
        .environmentObject(menus)
    }
}

private struct ChoicePanel: View {
    let kind: SelectorKind
    let source: CGRect
    let bounds: CGSize

    @EnvironmentObject private var studio: Studio
    @EnvironmentObject private var menus: SelectorState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var highlight: String?
    @State private var visible = false
    private enum Focus { case search, menu }
    @FocusState private var focus: Focus?
    @State private var keySelection: String?

    private var options: [Option] {
        switch kind {
        case .lens:
            return (studio.configuration?.styles ?? []).map {
                Option(id: $0.id, title: $0.name, selected: studio.style == $0.id)
            }
        case .ratio:
            return (studio.configuration?.aspects ?? []).map {
                Option(id: $0, title: $0, selected: studio.aspect == $0)
            }
        case .duration:
            return (studio.configuration?.lengths ?? []).map {
                Option(id: String($0), title: "\($0) 秒", selected: studio.seconds == $0)
            }
        case .scope:
            var items = [Option(id: "", title: "全片", icon: "film", selected: studio.target == nil)]
            for shot in studio.film?.shots ?? [] {
                let title = "\(shot.id)   \(shot.beat)"
                items.append(Option(id: shot.id, title: title, selected: studio.target == shot.id))
            }
            return items
        case .library:
            var items = studio.library.map { film in
                let detail = film.state == "ready" ? (film.change ?? "") : film.status
                return Option(
                    id: film.id, title: film.displayName, detail: detail,
                    icon: film.parent == nil ? "film" : "arrow.turn.down.right",
                    selected: !studio.draft && film.id == studio.film?.id)
            }
            items.append(
                Option(
                    id: "demo", title: "示例 · 锦鲤夜曲", icon: "play.rectangle",
                    selected: !studio.draft && studio.film?.id == "demo"))
            items.append(Option(id: "folder", title: "在访达中打开", icon: "folder"))
            return items
        }
    }

    private func select(_ id: String) {
        menus.active = nil
        switch kind {
        case .lens: studio.style = id
        case .ratio: studio.aspect = id
        case .duration: if let value = Int(id) { studio.seconds = value }
        case .scope:
            if id.isEmpty {
                studio.scope(nil)
            } else if let shot = studio.film?.shots?.first(where: { $0.id == id }) {
                studio.jump(shot)
            }
        case .library:
            if id == "folder" {
                NSWorkspace.shared.open(studio.root)
            } else {
                studio.choose(id, fill: id != "demo")
            }
        }
    }

    private func move(_ distance: Int, in rows: [Option]) {
        guard !rows.isEmpty else { return }
        let index = rows.firstIndex { $0.id == highlight } ?? (distance > 0 ? -1 : rows.count)
        highlight = rows[(index + distance + rows.count) % rows.count].id
        keySelection = highlight
    }

    var body: some View {
        let colors = StudioPalette(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let all = options
        let rows = all.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                || $0.id.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(query)
        }
        let below = bounds.height - source.maxY - 20
        let above = source.minY - 20
        let rowHeight: CGFloat = kind == .duration ? 28 : 31
        let full = 43 + max(34, rows.reduce(CGFloat.zero) { $0 + ($1.detail.isEmpty ? rowHeight : 45) })
        let opensDown = below >= (kind == .lens ? 208 : min(full, 320)) || below >= above
        let height = min(full, kind == .library ? 430 : 320, max(90, opensDown ? below : above))
        let x = min(max(12, source.minX), bounds.width - kind.width - 12)
        let y = opensDown ? source.maxY + 7 : source.minY - 7 - height

        VStack(alignment: .leading, spacing: 0) {
            if kind == .lens {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium))
                    TextField("搜索导演", text: $query).textFieldStyle(.plain)
                        .focused($focus, equals: .search)
                        .onSubmit { if let choice = highlight ?? rows.first?.id { select(choice) } }
                }.foregroundStyle(colors.muted).padding(.horizontal, 10).frame(height: 31)
            } else {
                Text(kind.rawValue).font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(colors.hint).padding(.horizontal, 10).frame(height: 31)
            }
            ScrollViewReader { scroll in
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        if rows.isEmpty {
                            Text("没有匹配的导演").foregroundStyle(colors.muted).padding(.vertical, 22)
                        }
                        ForEach(rows) { row in
                            Button {
                                select(row.id)
                            } label: {
                                HStack(spacing: 9) {
                                    if kind == .ratio { FrameSymbol(ratio: row.id) }
                                    if let icon = row.icon {
                                        Image(systemName: icon).font(.system(size: 13)).foregroundStyle(
                                            colors.muted
                                        )
                                        .frame(width: 17)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.title).lineLimit(1)
                                        if !row.detail.isEmpty {
                                            Text(row.detail).font(.system(size: 11)).foregroundStyle(
                                                colors.hint
                                            )
                                            .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 3)
                                    if row.selected {
                                        Image(systemName: "checkmark").font(.system(size: 12, weight: .medium))
                                    }
                                }
                                .padding(.horizontal, 10).frame(height: row.detail.isEmpty ? rowHeight : 45)
                                .background(
                                    colors.ink.opacity(row.id == highlight ? 0.095 : 0),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .id(row.id).buttonStyle(.plain)
                            .accessibilityAddTraits(row.selected ? .isSelected : [])
                            .onHover { over in
                                if over { highlight = row.id } else if highlight == row.id { highlight = nil }
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
                .onAppear {
                    if let selected = rows.first(where: { $0.selected }) {
                        scroll.scrollTo(selected.id, anchor: .center)
                    }
                }
                .onChange(of: query) {
                    highlight = rows.first?.id
                    if let highlight { scroll.scrollTo(highlight, anchor: .top) }
                }
                .onChange(of: keySelection) {
                    if let keySelection { scroll.scrollTo(keySelection) }
                }
            }
        }
        .padding(6).font(.system(size: 13)).foregroundStyle(colors.ink)
        .frame(width: kind.width, height: height, alignment: .top)
        .background(
            shape.fill(colors.menu)
                .shadow(color: .black.opacity(colors.dark ? 0.34 : 0.12), radius: 16, y: 6)
                .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
        )
        .overlay(shape.strokeBorder(colors.ink.opacity(0.15), lineWidth: 1 / scale).allowsHitTesting(false))
        .focusable(kind != .lens).focusEffectDisabled().focused($focus, equals: .menu)
        .onKeyPress(.downArrow) {
            move(1, in: rows)
            return .handled
        }
        .onKeyPress(.upArrow) {
            move(-1, in: rows)
            return .handled
        }
        .onKeyPress(.escape) {
            menus.active = nil
            return .handled
        }
        .onKeyPress(.return) {
            if let id = highlight ?? rows.first(where: { $0.selected })?.id ?? rows.first?.id { select(id) }
            return .handled
        }
        .onExitCommand { menus.active = nil }
        .scaleEffect(visible || reduceMotion ? 1 : 0.98, anchor: opensDown ? .topLeading : .bottomLeading)
        .opacity(visible ? 1 : 0)
        .position(x: x + kind.width / 2, y: y + height / 2)
        .onAppear {
            highlight = rows.first(where: { $0.selected })?.id
            DispatchQueue.main.async { focus = kind == .lens ? .search : .menu }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { visible = true }
        }
    }
}
