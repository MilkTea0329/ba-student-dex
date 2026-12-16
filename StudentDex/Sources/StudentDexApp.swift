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

/// 原生导航的状态：由网页通过桥接同步当前 tab / 可见性 / 顶栏内容
final class NativeNavModel: ObservableObject {
    @Published var tab: String = "students"
    @Published var tabBarVisible: Bool = true
    @Published var nativeEnabled: Bool = false

    // 顶栏
    @Published var headerSubtitle: String = ""
    @Published var headerTitle: String = ""
    @Published var headerCount: String = ""
    @Published var showSearch: Bool = false
    @Published var query: String = ""
    @Published var topBarHeight: CGFloat = 0

    weak var webView: WKWebView?

    /// 原生顶栏点击 → 通知网页切换 tab
    func select(_ tab: String) {
        guard nativeEnabled, tab != self.tab else { return }
        self.tab = tab
        let js = "window.__baNativeTab && window.__baNativeTab('\(tab)');"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// 原生搜索框输入 → 通知网页更新筛选
    func updateQuery(_ value: String) {
        if query != value { query = value }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let jsStr = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__baNativeSearch && window.__baNativeSearch(\(jsStr));", completionHandler: nil)
    }

    /// 网页通知：导航状态 + 顶栏内容
    func handleUI(_ body: [String: Any]) {
        if let t = body["tab"] as? String { tab = t }
        if let v = body["visible"] as? Bool { tabBarVisible = v }
        if (body["action"] as? String) == "chrome" {
            if let s = body["subtitle"] as? String { headerSubtitle = s }
            if let t = body["title"] as? String { headerTitle = t }
            if let c = body["count"] as? String { headerCount = c }
            if let s = body["search"] as? Bool { showSearch = s }
            if let q = body["query"] as? String, q != query { query = q }
            if let n = body["topbarHeight"] as? NSNumber { topBarHeight = CGFloat(truncating: n) }
        }
    }
}

struct RootView: View {
    @StateObject private var nav = NativeNavModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            WebShell(model: nav)
                .ignoresSafeArea()
            if nav.nativeEnabled && nav.tabBarVisible {
                NativeTabBarHost(model: nav)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: nav.tabBarVisible)
    }
}

/// iOS 26 的官方液态玻璃材质：UIGlassEffect + UIVisualEffectView。
/// 旧系统 / 旧编译器退回系统材质，不会影响构建。
struct GlassBackground: UIViewRepresentable {
    var interactive: Bool = false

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
            effect.isInteractive = interactive
            view.effect = effect
            return view
        }
#endif
        view.effect = UIBlurEffect(style: .systemChromeMaterial)
        return view
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {}
}

struct NavItemDef {
    let id: String
    let title: String
    let symbol: String
}

/// 透明穿透 View：原生控件以外的区域不拦截触摸，让事件落到网页上
final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }
}

/// 底部圆角的形状（顶栏玻璃用）
struct BottomRoundedShape: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: [.bottomLeft, .bottomRight],
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

/// 原生顶栏 + 搜索框（官方 UIGlassEffect 背景）
struct NativeTopBarView: View {
    @ObservedObject var model: NativeNavModel
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
        colorScheme == .dark ? Color(red: 0.63, green: 0.77, blue: 1.0) : Color(red: 0.23, green: 0.48, blue: 0.98)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.headerSubtitle.uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .kerning(1.2)
                        .foregroundStyle(accent)
                        .lineLimit(1)
                    Text(model.headerTitle)
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Text(model.headerCount)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.bottom, 4)
            }
            .frame(height: 46, alignment: .bottom)

            if model.showSearch {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("搜索学生 / 别名 / 学院", text: Binding(
                        get: { model.query },
                        set: { model.updateQuery($0) }
                    ))
                    .font(.system(size: 15))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .submitLabel(.search)
                    if !model.query.isEmpty {
                        Button {
                            model.updateQuery("")
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemBackground).opacity(colorScheme == .dark ? 0.35 : 0.62))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.55), lineWidth: 0.8)
                )
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GlassBackground(interactive: false)
                .clipShape(BottomRoundedShape(radius: 26))
                .ignoresSafeArea(edges: .top)
        )
    }
}

final class TabBarHostController: UIViewController, UITabBarDelegate {
    let tabBar = UITabBar()
    var model: NativeNavModel?
    private var headerHost: UIHostingController<NativeTopBarView>?

    static let tabs: [NavItemDef] = [
        NavItemDef(id: "overview", title: "总览", symbol: "calendar"),
        NavItemDef(id: "rank", title: "档线", symbol: "chart.bar"),
        NavItemDef(id: "notice", title: "公告", symbol: "doc.text"),
        NavItemDef(id: "students", title: "学生", symbol: "square.grid.2x2"),
        NavItemDef(id: "schools", title: "学院", symbol: "house"),
        NavItemDef(id: "favorites", title: "收藏", symbol: "heart"),
        NavItemDef(id: "more", title: "更多", symbol: "ellipsis")
    ]

    override func loadView() {
        view = PassThroughView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        setupTabBar()
        setupHeader()
    }

    private func setupTabBar() {
        tabBar.delegate = self
        tabBar.isTranslucent = true
        tabBar.itemPositioning = .fill
        tabBar.tintColor = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.42, green: 0.62, blue: 1.0, alpha: 1.0)
                : UIColor(red: 0.23, green: 0.48, blue: 0.98, alpha: 1.0)
        }
        tabBar.unselectedItemTintColor = UIColor.secondaryLabel
        tabBar.items = TabBarHostController.tabs.enumerated().map { (idx, item) in
            let it = UITabBarItem(title: item.title, image: UIImage(systemName: item.symbol), tag: idx)
            it.accessibilityIdentifier = item.id
            return it
        }
        tabBar.selectedItem = tabBar.items?[3]
        view.addSubview(tabBar)
    }

    private func setupHeader() {
        guard let model = model else { return }
        let host = UIHostingController(rootView: NativeTopBarView(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        headerHost = host
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let natural = tabBar.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
        let h = max(natural, 49)
        let bottom = view.safeAreaInsets.bottom
        tabBar.frame = CGRect(x: 0, y: view.bounds.height - h - bottom, width: width, height: h + bottom)
        layoutHeader()
    }

    private func layoutHeader() {
        guard let host = headerHost, let model = model else { return }
        let height = max(0, model.topBarHeight)
        host.view.isHidden = height < 1
        host.view.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: height)
    }

    func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
        guard item.tag >= 0 && item.tag < TabBarHostController.tabs.count else { return }
        let id = TabBarHostController.tabs[item.tag].id
        model?.select(id)
    }

    func syncSelection() {
        guard let idx = TabBarHostController.tabs.firstIndex(where: { $0.id == model?.tab }),
              let item = tabBar.items?[idx] else { return }
        if tabBar.selectedItem !== item {
            tabBar.selectedItem = item
        }
    }

    func refreshFromModel() {
        syncSelection()
        layoutHeader()
    }
}

struct NativeTabBarHost: UIViewControllerRepresentable {
    @ObservedObject var model: NativeNavModel

    func makeUIViewController(context: Context) -> TabBarHostController {
        let vc = TabBarHostController()
        vc.model = model
        return vc
    }

    func updateUIViewController(_ vc: TabBarHostController, context: Context) {
        vc.model = model
        vc.refreshFromModel()
    }
}
