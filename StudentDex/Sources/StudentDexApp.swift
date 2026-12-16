import SwiftUI
import UIKit
import WebKit
import Combine

@main
struct StudentDexApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .background(Color(red: 0.933, green: 0.953, blue: 0.980).ignoresSafeArea())
        }
    }
}

/// 原生导航底栏的状态：由网页通过桥接同步当前 tab / 是否显示
final class NativeNavModel: ObservableObject {
    @Published var tab: String = "students"
    @Published var tabBarVisible: Bool = true
    @Published var nativeEnabled: Bool = false
    weak var webView: WKWebView?

    /// 原生底栏点击 → 通知网页切换 tab
    func select(_ tab: String) {
        guard nativeEnabled, tab != self.tab else { return }
        self.tab = tab
        let js = "window.__baNativeTab && window.__baNativeTab('\(tab)');"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// 网页通知：当前 tab 与底栏可见性
    func handleUI(_ body: [String: Any]) {
        if let t = body["tab"] as? String { tab = t }
        if let v = body["visible"] as? Bool { tabBarVisible = v }
    }
}

struct RootView: View {
    @StateObject private var nav = NativeNavModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            WebShell(model: nav)
                .ignoresSafeArea()
            if nav.nativeEnabled && nav.tabBarVisible {
                NativeTabBar(model: nav)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: nav.tabBarVisible)
    }
}

/// iOS 26 的官方液态玻璃材质：UIGlassEffect + UIVisualEffectView。
/// 旧系统 / 旧编译器退回系统材质，不会影响构建。
struct GlassBackground: UIViewRepresentable {
    static var supportsNativeGlass: Bool {
#if compiler(>=6.2)
        if #available(iOS 26.0, *) { return true }
#endif
        return false
    }

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: nil)
        view.isUserInteractionEnabled = false
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect()
            effect.isInteractive = true
            view.effect = effect
            return view
        }
#endif
        view.effect = UIBlurEffect(style: .systemChromeMaterial)
        return view
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {}
}

private struct NavItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
}

/// 选中项的官方 SwiftUI 液态玻璃胶囊（可随拖动移动）
struct SelectionGlass: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(Color.clear)
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            fallback
        }
#else
        fallback
#endif
    }

    private var fallback: some View {
        Capsule()
            .fill(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.55))
            .overlay(
                Capsule().strokeBorder(
                    Color.white.opacity(colorScheme == .dark ? 0.14 : 0.7),
                    lineWidth: 0.5
                )
            )
    }
}

struct NativeTabBar: View {
    @ObservedObject var model: NativeNavModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var dragIndex: Int? = nil

    private let items: [NavItem] = [
        NavItem(id: "overview", title: "总览", symbol: "calendar"),
        NavItem(id: "rank", title: "档线", symbol: "chart.bar"),
        NavItem(id: "notice", title: "公告", symbol: "doc.text"),
        NavItem(id: "students", title: "学生", symbol: "square.grid.2x2"),
        NavItem(id: "schools", title: "学院", symbol: "house"),
        NavItem(id: "favorites", title: "收藏", symbol: "heart"),
        NavItem(id: "more", title: "更多", symbol: "ellipsis")
    ]

    private var accent: Color {
        colorScheme == .dark ? Color(red: 0.42, green: 0.62, blue: 1.0) : Color(red: 0.23, green: 0.48, blue: 0.98)
    }

    private var selectedIndex: Int {
        if let d = dragIndex { return d }
        return items.firstIndex(where: { $0.id == model.tab }) ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            let itemW = max(1, (geo.size.width - 12) / CGFloat(items.count))
            ZStack(alignment: .leading) {
                GlassBackground()
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

                SelectionGlass()
                    .frame(width: max(1, itemW - 4), height: 56)
                    .offset(x: 6 + CGFloat(selectedIndex) * itemW + 2, y: 6)
                    .animation(
                        dragIndex == nil ? .spring(response: 0.34, dampingFraction: 0.78) : .easeOut(duration: 0.05),
                        value: selectedIndex
                    )
                    .allowsHitTesting(false)

                HStack(spacing: 0) {
                    ForEach(items) { item in
                        Button {
                            if items[selectedIndex].id != item.id {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                                model.select(item.id)
                            }
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 19, weight: .semibold))
                                    .frame(width: 26, height: 22)
                                Text(item.title)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .frame(height: 13)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .foregroundStyle(model.tab == item.id ? accent : Color.secondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(width: itemW)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
            .frame(width: geo.size.width, height: 68)
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture(itemWidth: itemW))
        }
        .frame(height: 68)
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(colorScheme == .dark ? 0.16 : 0.7),
                    lineWidth: 0.8
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.5 : 0.16), radius: 18, y: 8)
    }

    private func dragGesture(itemWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                let x = value.location.x - 6
                let idx = Int(floor(x / itemWidth))
                let clamped = min(max(idx, 0), items.count - 1)
                if clamped != dragIndex {
                    dragIndex = clamped
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
            .onEnded { _ in
                if let idx = dragIndex {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        model.select(items[idx].id)
                    }
                }
                dragIndex = nil
            }
    }
}
