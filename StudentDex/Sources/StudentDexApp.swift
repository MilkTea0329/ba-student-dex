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

    // 原生筛选面板
    @Published var filterPresented: Bool = false
    @Published var filterFacets: [FilterFacet] = []
    @Published var filterSelected: [String: Set<String>] = [:]
    @Published var filterCount: Int = 0
    @Published var safeBottom: CGFloat = 0

    // 原生更新弹窗
    @Published var updatePresented: Bool = false
    @Published var updateLatest: String = ""
    @Published var updateCurrent: String = ""
    @Published var updateNotes: String = ""

    // 原生筛选/排序筛选条
    @Published var topBarHeight: CGFloat = 0
    @Published var chipsShow: Bool = false
    @Published var chipsItems: [NativeChipItem] = []
    @Published var chipsSafeTop: CGFloat = 0
    @Published var chipsBaseTop: CGFloat = 0
    @Published var chipsBottom: CGFloat = 0

    // 详情页分段标签（吸顶时显示为原生液态玻璃）
    @Published var detailTabsShow: Bool = false
    @Published var detailTabsActive: String = "overview"

    // 原生提示
    @Published var toastMessage: String? = nil
    private var toastToken: Int = 0
    private var transitionOverlay: UIView?

    weak var webView: WKWebView?

    /// 原生底栏点击 → 通知网页切换 tab
    func select(_ tab: String) {
        guard nativeEnabled, tab != self.tab else { return }
        guard let webView = webView else {
            self.tab = tab
            return
        }
        // 切换动画：先盖一层动态模糊，页面切换完成后淡出，避免生硬闪切
        transitionOverlay?.removeFromSuperview()
        transitionOverlay = nil
        let veil = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        veil.frame = webView.bounds
        veil.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        veil.isUserInteractionEnabled = false
        veil.alpha = 0
        webView.addSubview(veil)
        transitionOverlay = veil
        UIView.animate(
            withDuration: 0.12,
            delay: 0,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            veil.alpha = 1
        }
        self.tab = tab
        let js = "window.__baNativeTab && window.__baNativeTab('\(tab)');"
        webView.evaluateJavaScript(js) { [weak self] _, _ in
            guard let self = self else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                guard let veil = self.transitionOverlay else { return }
                UIView.animate(
                    withDuration: 0.28,
                    delay: 0,
                    options: [.curveEaseOut, .allowUserInteraction]
                ) {
                    veil.alpha = 0
                } completion: { _ in
                    veil.removeFromSuperview()
                    if self.transitionOverlay === veil {
                        self.transitionOverlay = nil
                    }
                }
            }
        }
    }

    /// 网页通知：当前 tab 与底栏可见性
    func handleUI(_ body: [String: Any]) {
        if let t = body["tab"] as? String { tab = t }
        if let v = body["visible"] as? Bool { tabBarVisible = v }

        let action = body["action"] as? String
        if action == "sheet" {
            if let open = body["open"] as? Bool { filterPresented = open }
            if let raw = body["facets"] as? [[String: Any]] {
                filterFacets = raw.compactMap { item -> FilterFacet? in
                    guard let key = item["key"] as? String else { return nil }
                    let label = item["label"] as? String ?? key
                    let rawOpts = item["options"] as? [[String: Any]] ?? []
                    let options = rawOpts.compactMap { o -> FilterOption? in
                        guard let value = o["value"] as? String else { return nil }
                        return FilterOption(id: value, label: o["label"] as? String ?? value)
                    }
                    return FilterFacet(id: key, label: label, options: options)
                }
            }
            if let raw = body["selected"] as? [String: Any] {
                var parsed: [String: Set<String>] = [:]
                for (key, value) in raw {
                    if let arr = value as? [String] {
                        parsed[key] = Set(arr)
                    } else if let arr = value as? [Any] {
                        parsed[key] = Set(arr.compactMap { $0 as? String })
                    }
                }
                filterSelected = parsed
            }
            if let n = body["count"] as? NSNumber { filterCount = n.intValue }
            if let n = body["safeBottom"] as? NSNumber { safeBottom = CGFloat(truncating: n) }
        } else if action == "sheetCount" {
            if let n = body["count"] as? NSNumber { filterCount = n.intValue }
        } else if action == "sheetClosed" {
            filterPresented = false
        } else if action == "update" {
            if let open = body["open"] as? Bool { updatePresented = open }
            if let v = body["latest"] as? String { updateLatest = v }
            if let v = body["current"] as? String { updateCurrent = v }
            if let v = body["notes"] as? String { updateNotes = v }
        } else if action == "toast" {
            if let msg = body["message"] as? String, !msg.isEmpty {
                showToast(msg)
            }
        } else if action == "chips" {
            if let v = body["show"] as? Bool { chipsShow = v }
            if let raw = body["items"] as? [[String: Any]] {
                chipsItems = raw.compactMap { item -> NativeChipItem? in
                    guard let action = item["action"] as? String,
                          let label = item["label"] as? String else { return nil }
                    let key = item["key"] as? String ?? ""
                    let id = item["id"] as? String ?? "\(action)-\(key)"
                    return NativeChipItem(
                        id: id,
                        label: label,
                        action: action,
                        key: key,
                        active: item["active"] as? Bool ?? false,
                        badge: (item["badge"] as? NSNumber)?.intValue ?? 0,
                        leadingIcon: item["leadingIcon"] as? String,
                        trailingIcon: item["trailingIcon"] as? String
                    )
                }
            }
            if let n = body["topbarHeight"] as? NSNumber { topBarHeight = CGFloat(truncating: n) }
            if let n = body["safeTop"] as? NSNumber { chipsSafeTop = CGFloat(truncating: n) }
            if let n = body["chipTop"] as? NSNumber { chipsBaseTop = CGFloat(truncating: n) }
            if let n = body["chipBottom"] as? NSNumber { chipsBottom = CGFloat(truncating: n) }
        } else if action == "detail" {
            if let v = body["show"] as? Bool { detailTabsShow = v }
            if let v = body["active"] as? String { detailTabsActive = v }
        }
    }

    private func filterPayloadJSON() -> String {
        var payload: [String: [String]] = [:]
        for facet in filterFacets {
            payload[facet.id] = Array(filterSelected[facet.id] ?? []).sorted()
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let json = String(data: data, encoding: .utf8) else { return "{}" }
        return json
    }

    func toggleFilter(_ facet: String, _ value: String) {
        var set = filterSelected[facet] ?? []
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
        filterSelected[facet] = set
        let json = filterPayloadJSON()
        webView?.evaluateJavaScript("window.__baNativeFilterDraft && window.__baNativeFilterDraft(\(json));", completionHandler: nil)
    }

    func resetFilter() {
        filterSelected = [:]
        let json = filterPayloadJSON()
        webView?.evaluateJavaScript("window.__baNativeFilterDraft && window.__baNativeFilterDraft(\(json));", completionHandler: nil)
    }

    func applyFilter() {
        let json = filterPayloadJSON()
        filterPresented = false
        webView?.evaluateJavaScript("window.__baNativeFilterApply && window.__baNativeFilterApply(\(json));", completionHandler: nil)
    }

    func closeUpdate() {
        updatePresented = false
    }

    func openUpdate() {
        updatePresented = false
        webView?.evaluateJavaScript("window.__baNativeUpdateOpen && window.__baNativeUpdateOpen();", completionHandler: nil)
    }

    func showToast(_ msg: String) {
        toastToken += 1
        let token = toastToken
        toastMessage = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            guard let self = self, self.toastToken == token else { return }
            self.toastMessage = nil
        }
    }

    func nativeChip(_ action: String, _ key: String = "") {
        let js: String
        switch action {
        case "quick", "filter", "sort", "act-kind", "pool-tag":
            js = "window.__baNativeChip && window.__baNativeChip('\(action)', '\(key)');"
        default:
            return
        }
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    func nativeDetailTab(_ tab: String) {
        let allowed = ["overview", "skills", "stats", "grow", "profile", "voice", "media"]
        guard allowed.contains(tab) else { return }
        webView?.evaluateJavaScript(
            "window.__baNativeDetailTab && window.__baNativeDetailTab('\(tab)');",
            completionHandler: nil
        )
    }
}

struct RootView: View {
    @StateObject private var nav = NativeNavModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            WebShell(model: nav)
                .ignoresSafeArea()
            if nav.nativeEnabled && nav.tabBarVisible && !nav.filterPresented && !nav.updatePresented {
                NativeTabBarHost(model: nav)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
            if nav.nativeEnabled && nav.detailTabsShow && !nav.filterPresented && !nav.updatePresented {
                NativeDetailTabsHost(model: nav)
                    .ignoresSafeArea()
                    .zIndex(5)
            }
            if let msg = nav.toastMessage {
                if #available(iOS 26.0, *) {
                    NativeToast(message: msg)
                        .padding(.bottom, 96)
                        .zIndex(30)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            if nav.filterPresented {
                if #available(iOS 26.0, *) {
                    NativeFilterSheet(model: nav)
                        .ignoresSafeArea()
                        .zIndex(10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            if nav.updatePresented {
                if #available(iOS 26.0, *) {
                    NativeUpdateDialog(model: nav)
                        .ignoresSafeArea()
                        .zIndex(20)
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: nav.tabBarVisible)
        .animation(.easeOut(duration: 0.22), value: nav.filterPresented)
        .animation(.easeOut(duration: 0.2), value: nav.updatePresented)
        .animation(.easeOut(duration: 0.2), value: nav.toastMessage)
    }
}

/// iOS 26 的官方液态玻璃材质（用于判断是否启用原生控件）。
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

struct NativeChipItem: Identifiable, Hashable {
    let id: String
    let label: String
    let action: String
    let key: String
    let active: Bool
    let badge: Int
    let leadingIcon: String?
    let trailingIcon: String?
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
    private var chipsHost: UIHostingController<NativeChipsBar>?
    private var scrollObservation: NSKeyValueObservation?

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
        setupChips()
    }

    private func setupChips() {
        guard let model = model else { return }
        let host = UIHostingController(rootView: NativeChipsBar(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        chipsHost = host
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let natural = tabBar.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
        let h = max(natural, 49)
        let bottom = view.safeAreaInsets.bottom
        tabBar.frame = CGRect(x: 0, y: view.bounds.height - h - bottom, width: width, height: h + bottom)
        ensureScrollObserver()
        layoutChips()
    }

    private func ensureScrollObserver() {
        guard scrollObservation == nil, let scrollView = model?.webView?.scrollView else { return }
        scrollObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
            self?.layoutChips()
        }
    }

    private func layoutChips() {
        guard let host = chipsHost, let model = model else { return }
        let show = model.chipsShow && model.chipsBaseTop > 0 && model.chipsBottom > model.chipsBaseTop
        host.view.isHidden = !show
        let safeTop = model.chipsSafeTop > 0 ? model.chipsSafeTop : view.safeAreaInsets.top
        let scrollY = model.webView?.scrollView.contentOffset.y ?? 0
        let barHeight: CGFloat = 44
        let baseY = (model.chipsBaseTop + model.chipsBottom - barHeight) / 2
        let minY = safeTop + 6
        let y = max(minY, baseY - scrollY)
        host.view.frame = CGRect(x: 0, y: y, width: view.bounds.width, height: barHeight)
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
        ensureScrollObserver()
        layoutChips()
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
        vc.refreshFromModel()
    }
}

struct FilterOption: Identifiable, Hashable {
    let id: String
    let label: String
}

struct FilterFacet: Identifiable, Hashable {
    let id: String
    let label: String
    let options: [FilterOption]
}

/// 顶部圆角的形状（筛选面板用）
struct TopRoundedShape: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

/// 流式换行布局（筛选选项胶囊）
@available(iOS 16.0, *)
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

@available(iOS 26.0, *)
struct FilterChip: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(height: 36)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(
                    Capsule().fill(
                        selected
                            ? Color.accentColor
                            : Color.white.opacity(colorScheme == .dark ? 0.10 : 0.55)
                    )
                )
                .overlay(
                    Capsule().strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.12 : 0.65),
                        lineWidth: 0.8
                    )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// 原生筛选面板：官方 UIGlassEffect 材质 + SwiftUI 原生控件
@available(iOS 26.0, *)
struct NativeFilterSheet: View {
    @ObservedObject var model: NativeNavModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black
                    .opacity(colorScheme == .dark ? 0.48 : 0.30)
                    .ignoresSafeArea()
                    .onTapGesture { model.applyFilter() }

                VStack(spacing: 0) {
                    HStack(alignment: .center) {
                        Text("筛选")
                            .font(.system(size: 26, weight: .heavy))
                        Spacer()
                        Button("完成") { model.applyFilter() }
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 12)

                    Divider().opacity(0.25)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(model.filterFacets) { facet in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(facet.label)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.secondary)
                                    FlowLayout(spacing: 8) {
                                        ForEach(facet.options) { option in
                                            FilterChip(
                                                label: option.label,
                                                selected: model.filterSelected[facet.id]?.contains(option.id) ?? false
                                            ) {
                                                model.toggleFilter(facet.id, option.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 18)
                    }
                    .scrollIndicators(.hidden)

                    Divider().opacity(0.25)

                    HStack(spacing: 10) {
                        Button {
                            model.resetFilter()
                        } label: {
                            Text("重置")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(
                                    Capsule().fill(
                                        Color(uiColor: .secondarySystemBackground)
                                            .opacity(colorScheme == .dark ? 0.28 : 0.62)
                                    )
                                )
                        }
                        .buttonStyle(.plain)

                        Button {
                            model.applyFilter()
                        } label: {
                            Text("查看 \(model.filterCount) 名学生")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Capsule().fill(Color.accentColor))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, model.safeBottom + 12)
                }
                .frame(width: geo.size.width, height: geo.size.height * 0.86, alignment: .top)
                .background(GlassBackground(interactive: false))
                .clipShape(TopRoundedShape(radius: 30))
                .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
            }
        }
        .ignoresSafeArea()
    }
}

/// 原生更新弹窗：官方 UIGlassEffect 卡片 + 原生滚动与按钮
@available(iOS 26.0, *)
struct NativeUpdateDialog: View {
    @ObservedObject var model: NativeNavModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                    .opacity(colorScheme == .dark ? 0.50 : 0.32)
                    .ignoresSafeArea()
                    .onTapGesture { model.closeUpdate() }

                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("发现新版本 \(model.updateLatest)")
                            .font(.system(size: 20, weight: .heavy))
                        Text("当前 \(model.updateCurrent) → 最新 \(model.updateLatest)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 14)

                    Divider().opacity(0.25)

                    ScrollView {
                        Text(model.updateNotes.isEmpty ? "（该版本没有填写更新说明）" : model.updateNotes)
                            .font(.system(size: 14))
                            .lineSpacing(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                    }
                    .frame(maxHeight: min(geo.size.height * 0.42, 340))
                    .scrollIndicators(.hidden)

                    Divider().opacity(0.25)

                    HStack(spacing: 10) {
                        Button {
                            model.closeUpdate()
                        } label: {
                            Text("暂不更新")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(
                                    Capsule().fill(
                                        Color(uiColor: .secondarySystemBackground)
                                            .opacity(colorScheme == .dark ? 0.28 : 0.62)
                                    )
                                )
                        }
                        .buttonStyle(.plain)

                        Button {
                            model.openUpdate()
                        } label: {
                            Text("立即更新")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Capsule().fill(Color.accentColor))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                }
                .frame(width: max(0, min(geo.size.width - 48, 360)))
                .background(GlassBackground(interactive: false))
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            Color.white.opacity(colorScheme == .dark ? 0.16 : 0.65),
                            lineWidth: 0.8
                        )
                )
                .shadow(color: .black.opacity(0.35), radius: 28, y: 12)
            }
        }
        .ignoresSafeArea()
    }
}

/// 原生提示气泡：官方 UIGlassEffect + 深色半透明底
@available(iOS 26.0, *)
struct NativeToast: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                ZStack {
                    GlassBackground(interactive: false)
                    Color.black.opacity(0.38)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            )
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
    }
}

/// 原生筛选/排序筛选条：官方 UIGlassEffect 胶囊背景 + 原生横向滚动
struct NativeChipsBar: View {
    @ObservedObject var model: NativeNavModel
    @Environment(\.colorScheme) private var colorScheme

    private var chipFill: Color {
        Color.white.opacity(colorScheme == .dark ? 0.10 : 0.55)
    }

    private var chipStroke: Color {
        Color.white.opacity(colorScheme == .dark ? 0.14 : 0.70)
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.chipsItems) { item in
                    Button {
                        model.nativeChip(item.action, item.key)
                    } label: {
                        HStack(spacing: 4) {
                            if let icon = item.leadingIcon, !icon.isEmpty {
                                Image(systemName: icon)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(item.label)
                                .font(.system(size: 13, weight: .semibold))
                            if item.badge > 0 {
                                Text("\(item.badge)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .frame(height: 16)
                                    .background(Capsule().fill(Color.red.opacity(0.85)))
                            }
                            if let icon = item.trailingIcon, !icon.isEmpty {
                                Image(systemName: icon)
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .foregroundStyle(item.active ? Color.white : Color.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(
                            Capsule().fill(item.active ? Color.accentColor : chipFill)
                        )
                        .overlay(
                            Capsule().strokeBorder(chipStroke, lineWidth: 0.8)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(
            GlassBackground(interactive: false)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(chipStroke, lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 14, y: 5)
        .padding(.horizontal, 12)
    }
}

private struct DetailTabItem: Identifiable {
    let id: String
    let title: String
}

/// 详情页吸顶分段标签：官方 UIGlassEffect 背景 + 原生横向滚动
struct NativeDetailTabsView: View {
    @ObservedObject var model: NativeNavModel
    @Environment(\.colorScheme) private var colorScheme

    private let tabs: [DetailTabItem] = [
        DetailTabItem(id: "overview", title: "概览"),
        DetailTabItem(id: "skills", title: "技能"),
        DetailTabItem(id: "stats", title: "属性"),
        DetailTabItem(id: "grow", title: "养成"),
        DetailTabItem(id: "profile", title: "资料"),
        DetailTabItem(id: "voice", title: "语音"),
        DetailTabItem(id: "media", title: "影画")
    ]

    private var accent: Color {
        colorScheme == .dark ? Color(red: 0.63, green: 0.77, blue: 1.0) : Color(red: 0.23, green: 0.48, blue: 0.98)
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(tabs) { tab in
                    let active = model.detailTabsActive == tab.id
                    Button {
                        model.nativeDetailTab(tab.id)
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .foregroundStyle(active ? accent : Color.secondary)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(
                                        active
                                            ? Color.white.opacity(colorScheme == .dark ? 0.12 : 0.72)
                                            : Color.clear
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(
                                        active
                                            ? Color.white.opacity(colorScheme == .dark ? 0.16 : 0.80)
                                            : Color.clear,
                                        lineWidth: 0.6
                                    )
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
        }
        .background(
            GlassBackground(interactive: false)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(colorScheme == .dark ? 0.16 : 0.70),
                    lineWidth: 0.8
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 14, y: 5)
        .padding(.horizontal, 16)
    }
}

final class DetailTabsHostController: UIViewController {
    var model: NativeNavModel?
    private var tabsHost: UIHostingController<NativeDetailTabsView>?

    override func loadView() {
        view = PassThroughView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let model = model else { return }
        let host = UIHostingController(rootView: NativeDetailTabsView(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        tabsHost = host
        layoutTabs()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutTabs()
    }

    private func layoutTabs() {
        guard let host = tabsHost else { return }
        let webSafeTop = model?.chipsSafeTop ?? 0
        let safeTop = webSafeTop > 0 ? webSafeTop : view.safeAreaInsets.top
        host.view.frame = CGRect(x: 0, y: safeTop + 16, width: view.bounds.width, height: 38)
    }

    func refresh() {
        layoutTabs()
    }
}

struct NativeDetailTabsHost: UIViewControllerRepresentable {
    @ObservedObject var model: NativeNavModel

    func makeUIViewController(context: Context) -> DetailTabsHostController {
        let vc = DetailTabsHostController()
        vc.model = model
        return vc
    }

    func updateUIViewController(_ vc: DetailTabsHostController, context: Context) {
        vc.model = model
        vc.refresh()
    }
}
