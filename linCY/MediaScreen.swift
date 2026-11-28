import SwiftUI
import WebKit
import UIKit

struct MediaScreen: UIViewControllerRepresentable {
    let url: URL
    let onDisconnect: () -> Void
    func makeUIViewController(context: Context) -> MediaController {
        MediaController(url: url, onDisconnect: onDisconnect)
    }
    func updateUIViewController(_ controller: MediaController, context: Context) {}
}

// Weak proxy avoids WKUserContentController -> handler -> WKWebView retain cycles.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var owner: MediaController?
    init(_ owner: MediaController) { self.owner = owner }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        owner?.receive(message)
    }
}

final class MediaController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private let server: URL
    private let onDisconnect: () -> Void
    private var web: WKWebView!
    private let floatingMenu = MovableMenuButton(type: .system)
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    private var normalConstraints: [NSLayoutConstraint] = []
    private var fullscreenConstraints: [NSLayoutConstraint] = []
    private var fullscreen: PlaybackFullscreenController?
    private var downloads: [ObjectIdentifier: URL] = [:]

    init(url: URL, onDisconnect: @escaping () -> Void) {
        server = url; self.onDisconnect = onDisconnect
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        config.websiteDataStore = .default()
        config.userContentController.add(WeakHandler(self), name: "mediaHost")
        if let scriptURL = Bundle.main.url(forResource: "MediaBridge", withExtension: "js"),
           let script = try? String(contentsOf: scriptURL, encoding: .utf8) {
            config.userContentController.addUserScript(WKUserScript(source: script,
                injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self; web.uiDelegate = self
        web.isOpaque = false; web.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = true
        attachNormal()
        floatingMenu.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        floatingMenu.tintColor = .white
        floatingMenu.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        floatingMenu.layer.cornerRadius = 20
        floatingMenu.layer.borderWidth = 1
        floatingMenu.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        floatingMenu.accessibilityLabel = "连接设置和刷新"
        floatingMenu.showsMenuAsPrimaryAction = true
        updateFloatingMenu(playback: false)
        floatingMenu.install(in: view)
        // Remove non-media executable resources before they are requested.
        // WebKit content filters accept a restricted regex dialect: no alternation
        // (stats|admin). Separate literal rules work on the minimum supported iOS.
        let rules = #"[{"trigger":{"url-filter":"/assets/stats[.]js","resource-type":["script"]},"action":{"type":"block"}},{"trigger":{"url-filter":"/assets/admin[.]js","resource-type":["script"]},"action":{"type":"block"}},{"trigger":{"url-filter":"/assets/stats[.]css","resource-type":["style-sheet"]},"action":{"type":"block"}},{"trigger":{"url-filter":"/assets/admin[.]css","resource-type":["style-sheet"]},"action":{"type":"block"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "linCY-media-only-v2",
            encodedContentRuleList: rules) { [weak self] rule, error in
                guard let self = self else { return }
                if let rule { self.web.configuration.userContentController.add(rule) }
                // The DOM filter and native navigation restrictions remain active
                // if WebKit's rule store is temporarily unavailable. Still load media.
                if let error { print("linCY optional content filter unavailable: \(error)") }
                self.web.load(URLRequest(url: self.server))
            }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if fullscreen == nil { floatingMenu.clampToSafeArea() }
    }
    private func updateFloatingMenu(playback: Bool) {
        if playback {
            floatingMenu.accessibilityLabel = "播放全屏菜单"
            floatingMenu.menu = UIMenu(children: [
                UIAction(title: "退出全屏", image: UIImage(systemName: "arrow.down.right.and.arrow.up.left")) { [weak self] _ in self?.exitFullscreen() }
            ])
        } else {
            floatingMenu.accessibilityLabel = "连接设置和刷新"
            floatingMenu.menu = UIMenu(children: [
                UIAction(title: "连接设置", image: UIImage(systemName: "gearshape")) { [weak self] _ in self?.disconnect() },
                UIAction(title: "刷新", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in self?.reload() }
            ])
        }
    }
    private func button(_ title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal); button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }
    private func attachNormal() {
        view.insertSubview(web, at: 0); web.translatesAutoresizingMaskIntoConstraints = false
        normalConstraints = [web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)]
        NSLayoutConstraint.activate(normalConstraints)
    }
    @objc private func disconnect() {
        web.loadHTMLString("", baseURL: nil); onDisconnect()
    }
    @objc private func reload() { web.reload() }
    @objc private func enterFullscreen() {
        if fullscreen != nil {
            web.evaluateJavaScript("window.linCYNativeDidEnter?.()", completionHandler: nil); return
        }
        guard presentedViewController == nil else {
            web.evaluateJavaScript("window.linCYNativeDenied?.()", completionHandler: nil); return
        }
        let controller = PlaybackFullscreenController()
        controller.onLayout = { [weak self] in self?.floatingMenu.clampToSafeArea() }
        controller.modalPresentationStyle = .fullScreen
        fullscreen = controller
        web.evaluateJavaScript("window.linCYNativeWillEnter?.()", completionHandler: nil)
        // Reparent the existing WKWebView. Never recreate players or lose cookies/time/tiles.
        NSLayoutConstraint.deactivate(normalConstraints)
        web.removeFromSuperview(); controller.loadViewIfNeeded()
        controller.view.insertSubview(web, at: 0)
        fullscreenConstraints = [web.topAnchor.constraint(equalTo: controller.view.topAnchor),
            web.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor)]
        NSLayoutConstraint.activate(fullscreenConstraints)
        updateFloatingMenu(playback: true)
        floatingMenu.install(in: controller.view)
        present(controller, animated: true) { [weak self] in
            self?.web.evaluateJavaScript("window.linCYNativeDidEnter?.()", completionHandler: nil)
        }
    }
    private func exitFullscreen() {
        guard let controller = fullscreen else { return }
        // Restore once after native dismissal; JS exits its fullscreen state too.
        controller.dismiss(animated: true) { [weak self] in
            guard let self = self else { return }
            NSLayoutConstraint.deactivate(self.fullscreenConstraints)
            self.web.removeFromSuperview(); self.attachNormal(); self.fullscreen = nil
            self.updateFloatingMenu(playback: false)
            self.floatingMenu.install(in: self.view)
            self.web.evaluateJavaScript("window.linCYNativeDidExit?.()", completionHandler: nil)
        }
    }
    func receive(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let origin = message.frameInfo.request.url, sameOrigin(origin),
              let value = message.body as? [String: Any], let action = value["action"] as? String else { return }
        switch action {
        case "enter": enterFullscreen()
        case "exit": exitFullscreen()
        case "copy": if let text = value["text"] as? String { UIPasteboard.general.string = text }
        case "share":
            guard let encoded = value["data"] as? String, encoded.count <= 180_000_000,
                  let data = Data(base64Encoded: encoded) else { showError("无法读取分享文件"); return }
            let name = ((value["name"] as? String ?? "media") as NSString).lastPathComponent
            do {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appendingPathComponent(name.isEmpty ? "media" : name)
                try data.write(to: file); share(file)
            } catch { showError(error.localizedDescription) }
        default: break
        }
    }
    private func sameOrigin(_ url: URL) -> Bool {
        func port(_ u: URL) -> Int { u.port ?? (u.scheme?.lowercased() == "https" ? 443 : 80) }
        return url.scheme?.lowercased() == server.scheme?.lowercased()
            && url.host?.lowercased() == server.host?.lowercased() && port(url) == port(server)
    }
    private var presenter: UIViewController { fullscreen ?? self }
    private func showError(_ text: String) {
        guard presenter.presentedViewController == nil else { return }
        let alert = UIAlertController(title: "linCY 媒体播放", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default)); presenter.present(alert, animated: true)
    }
    private func share(_ url: URL) {
        guard presenter.presentedViewController == nil else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = presenter.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX,
            y: presenter.view.bounds.midY, width: 1, height: 1)
        sheet.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        presenter.present(sheet, animated: true)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if ["vlc", "vlc-x-callback", "nplayer-http", "nplayer-https", "infuse"].contains(url.scheme?.lowercased() ?? "") {
            UIApplication.shared.open(url, options: [:]) { [weak self] opened in
                if !opened { self?.showError("无法打开外部播放器，请安装对应 App，或复制播放链接。") }
            }
            decisionHandler(.cancel); return
        }
        if action.targetFrame?.isMainFrame != false, url.scheme != "blob" {
            let path = url.path.lowercased()
            let nonMediaView = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .contains { $0.name == "view" && ["admin", "stats"].contains($0.value ?? "") } ?? false
            if !sameOrigin(url) || nonMediaView || ["/album", "/camera", "/upload"].contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                decisionHandler(.cancel); return
            }
        }
        decisionHandler(action.shouldPerformDownload ? .download : .allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent((suggestedFilename as NSString).lastPathComponent)
            downloads[ObjectIdentifier(download)] = file; completionHandler(file)
        } catch { showError(error.localizedDescription); completionHandler(nil) }
    }
    func downloadDidFinish(_ download: WKDownload) {
        if let file = downloads.removeValue(forKey: ObjectIdentifier(download)) { share(file) }
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let file = downloads.removeValue(forKey: ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
        showError(error.localizedDescription)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { showError("加载失败：\(error.localizedDescription)\n请确认填写的是媒体端口，通常为 8080。") }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { showError(error.localizedDescription) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Reload/private-library navigation creates a new document in the same
        // native fullscreen container. Restore page-level fullscreen styling.
        if fullscreen != nil {
            webView.evaluateJavaScript("window.linCYNativeDidEnter?.()", completionHandler: nil)
        }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showError("播放进程已被系统回收，请刷新。多画面实际可播放数量受设备内存和解码能力限制。")
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(action.request); return nil
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard presenter.presentedViewController == nil else { completionHandler(); return }
        let alert = UIAlertController(title: "linCY", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        presenter.present(alert, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard presenter.presentedViewController == nil else { completionHandler(false); return }
        let alert = UIAlertController(title: "linCY", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        presenter.present(alert, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        guard presenter.presentedViewController == nil else { completionHandler(nil); return }
        let alert = UIAlertController(title: "linCY", message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(alert.textFields?.first?.text) })
        presenter.present(alert, animated: true)
    }
}

private final class PlaybackFullscreenController: UIViewController {
    var onLayout: (() -> Void)?
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
    override func viewDidLoad() { super.viewDidLoad(); view.backgroundColor = .black }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); onLayout?() }
}

// Normalized position survives rotation and moving between the two controllers.
private final class MovableMenuButton: UIButton, UIGestureRecognizerDelegate {
    private var fraction = CGPoint(x: 1, y: 1)
    private var installed = false
    func install(in host: UIView) {
        removeFromSuperview(); translatesAutoresizingMaskIntoConstraints = true
        bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
        host.addSubview(self)
        if !installed {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
            pan.delegate = self; pan.cancelsTouchesInView = true; addGestureRecognizer(pan)
            installed = true
        }
        host.layoutIfNeeded(); clampToSafeArea()
    }
    private var region: CGRect {
        guard let host = superview else { return .zero }
        let safe = host.bounds.inset(by: host.safeAreaInsets)
        return safe.insetBy(dx: 28, dy: 28)
    }
    func clampToSafeArea() {
        let r = region
        guard r.width >= 0, r.height >= 0 else { return }
        center = CGPoint(x: r.minX + fraction.x * r.width, y: r.minY + fraction.y * r.height)
    }
    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        guard let host = superview else { return }
        let movement = pan.translation(in: host); pan.setTranslation(.zero, in: host)
        let r = region
        center = CGPoint(x: min(r.maxX, max(r.minX, center.x + movement.x)),
                         y: min(r.maxY, max(r.minY, center.y + movement.y)))
        fraction = CGPoint(x: r.width > 0 ? (center.x-r.minX)/r.width : 1,
                           y: r.height > 0 ? (center.y-r.minY)/r.height : 1)
        if pan.state == .ended || pan.state == .cancelled { isHighlighted = false }
    }
}
