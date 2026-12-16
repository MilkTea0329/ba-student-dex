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
                NativeTabBarHost(model: nav)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: nav.tabBarVisible)
    }
}

/// iOS 26 的官方液态玻璃材质（用于判断是否启用原生控件）。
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

struct NavItemDef {
    let id: String
    let title: String
    let symbol: String
}

/// 透明穿透 View：底栏以外的区域不拦截触摸，让事件落到网页上
final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }
}

final class TabBarHostController: UIViewController, UITabBarDelegate {
    let tabBar = UITabBar()
    var model: NativeNavModel?
    private var lastModel: NativeNavModel?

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

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let natural = tabBar.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
        let h = max(natural, 49)
        let bottom = view.safeAreaInsets.bottom
        tabBar.frame = CGRect(x: 0, y: view.bounds.height - h - bottom, width: width, height: h + bottom)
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
        vc.syncSelection()
    }
}
