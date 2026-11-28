import UIKit
import WebKit
import AVFAudio

final class MirrorViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    var onExit: (() -> Void)?
    private var webView: WKWebView!
    private let menuButton = UIButton(type: .system)
    private let errorLabel = UILabel()
    private var serverURL: URL?
    private(set) var orientationMask: UIInterfaceOrientationMask = .allButUpsideDown
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { orientationMask }
    override var shouldAutorotate: Bool { true }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { [.bottom] }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.ignoresViewportScaleLimits = true
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // Keep fullscreen in this native view; the web client already fills its viewport.
        configuration.preferences.isElementFullscreenEnabled = false
        if let scriptURL = Bundle.main.url(forResource: "NativeBridge", withExtension: "js"),
           let script = try? String(contentsOf: scriptURL, encoding: .utf8) {
            configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        errorLabel.textColor = .white
        errorLabel.font = .systemFont(ofSize: 15)
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.backgroundColor = UIColor.black.withAlphaComponent(0.85)
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.isHidden = true
        view.addSubview(errorLabel)
        NSLayoutConstraint.activate([
            errorLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            errorLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24)
        ])
        configureMenuButton()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        if let saved = UserDefaults.standard.string(forKey: "serverURL"), let url = validatedURL(saved) {
            loadServer(url)
        } else {
            // Present after the controller is attached to the window.
        }
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        if serverURL == nil && presentedViewController == nil { showServerSettings() }
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if menuButton.frame == .zero {
            let safe = view.safeAreaInsets
            menuButton.frame = CGRect(x: view.bounds.width - safe.right - 44, y: view.bounds.height - safe.bottom - 48, width: 32, height: 32)
        }
        clampMenuButton()
    }
    private func configureMenuButton() {
        menuButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        menuButton.tintColor = .white
        menuButton.backgroundColor = UIColor(white: 0.12, alpha: 0.55)
        menuButton.layer.cornerRadius = 16
        menuButton.layer.borderWidth = 1
        menuButton.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        menuButton.accessibilityLabel = "投屏菜单，可拖动位置"
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragMenu(_:))))
        view.addSubview(menuButton)
        rebuildMenu()
    }
    private func rebuildMenu() {
        let portrait = UIAction(title: "竖屏", image: UIImage(systemName: "iphone"), state: orientationMask == .portrait ? .on : .off) { [weak self] _ in self?.setOrientation(.portrait) }
        let landscape = UIAction(title: "横屏", image: UIImage(systemName: "iphone.landscape"), state: orientationMask == .landscape ? .on : .off) { [weak self] _ in self?.setOrientation(.landscape) }
        let automatic = UIAction(title: "跟随系统", image: UIImage(systemName: "rotate.right"), state: orientationMask == .allButUpsideDown ? .on : .off) { [weak self] _ in self?.setOrientation(.allButUpsideDown) }
        let controls = UIAction(title: "显示 / 隐藏按键", image: UIImage(systemName: "keyboard")) { [weak self] _ in self?.runBridge("controls") }
        let fit = UIAction(title: "完整画面 / 铺满", image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { [weak self] _ in self?.runBridge("fit") }
        let devices = UIAction(title: "返回设备列表", image: UIImage(systemName: "list.bullet")) { [weak self] _ in self?.runBridge("devices") }
        let reload = UIAction(title: "重新连接", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in self?.webView.reload() }
        let settings = UIAction(title: "服务器地址", image: UIImage(systemName: "network")) { [weak self] _ in self?.showServerSettings() }
        let devicePortrait = UIAction(title: "真机竖屏", image: UIImage(systemName: "rectangle.portrait")) { [weak self] _ in self?.runBridge("device-portrait") }
        let deviceLandscape = UIAction(title: "真机横屏", image: UIImage(systemName: "rectangle")) { [weak self] _ in self?.runBridge("device-landscape") }
        let deviceAuto = UIAction(title: "恢复自动旋转", image: UIImage(systemName: "arrow.triangle.2.circlepath")) { [weak self] _ in self?.runBridge("device-auto") }
        let exit = UIAction(title: "返回 linCY", image: UIImage(systemName: "arrow.backward")) { [weak self] _ in self?.onExit?() }
        menuButton.menu = UIMenu(children: [UIMenu(title: "iPhone / iPad 显示方向", children: [portrait, landscape, automatic]), UIMenu(title: "安卓真机方向", children: [devicePortrait, deviceLandscape, deviceAuto]), UIMenu(options: .displayInline, children: [controls, fit, devices]), UIMenu(options: .displayInline, children: [reload, settings, exit])])
    }
    private func setOrientation(_ mask: UIInterfaceOrientationMask) {
        guard let scene = view.window?.windowScene else { return }
        let previous = orientationMask
        orientationMask = mask
        setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { [weak self] error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.orientationMask = previous
                self.setNeedsUpdateOfSupportedInterfaceOrientations()
                self.rebuildMenu()
                self.showMessage("无法切换方向", message: error.localizedDescription + "\n如正在 iPad 分屏，请先将应用切换到完整窗口。")
            }
        }
        rebuildMenu()
    }
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.clampMenuButton()
            self?.webView.evaluateJavaScript("window.dispatchEvent(new Event('resize'))", completionHandler: nil)
        }
    }
    @objc private func dragMenu(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: view)
        menuButton.center = CGPoint(x: menuButton.center.x + translation.x, y: menuButton.center.y + translation.y)
        gesture.setTranslation(.zero, in: view)
        clampMenuButton()
    }
    private func clampMenuButton() {
        let safe = view.safeAreaInsets
        let minX = safe.left + 24, minY = safe.top + 24
        let maxX = max(minX, view.bounds.width - safe.right - 24)
        let maxY = max(minY, view.bounds.height - safe.bottom - 24)
        menuButton.center = CGPoint(x: min(maxX, max(minX, menuButton.center.x)), y: min(maxY, max(minY, menuButton.center.y)))
    }
    private func runBridge(_ action: String) {
        webView.callAsyncJavaScript("if (!window.WSScrcpyNative) throw new Error('网页尚未就绪'); return await window.WSScrcpyNative.action(action);", arguments: ["action": action], in: nil, in: .page) { [weak self] result in
            if case .failure(let error) = result {
                self?.showMessage("操作失败", message: error.localizedDescription)
            }
        }
    }
    private func validatedURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
    private func loadServer(_ url: URL) {
        serverURL = url
        UserDefaults.standard.set(url.absoluteString, forKey: "serverURL")
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        var items = (parts.queryItems ?? []).filter { !["streamWindow", "nativeApp"].contains($0.name) }
        items.append(URLQueryItem(name: "streamWindow", value: "1"))
        items.append(URLQueryItem(name: "nativeApp", value: "ios"))
        parts.queryItems = items
        errorLabel.isHidden = true
        if let target = parts.url { webView.load(URLRequest(url: target)) }
    }
    private func showServerSettings() {
        let alert = UIAlertController(title: "WS-Scrcpy 服务器", message: "输入飞牛的投屏地址。IP 改变后可在这里修改。", preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            field.placeholder = "https://192.168.1.64:8444/"
            field.text = self?.serverURL?.absoluteString ?? "https://192.168.1.64:8444/"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "连接", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            guard let url = self.validatedURL(alert?.textFields?.first?.text ?? "") else {
                self.showMessage("地址无效", message: "请输入完整的 http:// 或 https:// 地址。")
                return
            }
            self.loadServer(url)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }
    private func showMessage(_ title: String, message: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }
    private func sameOrigin(_ url: URL) -> Bool {
        guard let server = serverURL else { return false }
        func port(_ u: URL) -> Int { u.port ?? (u.scheme?.lowercased() == "https" ? 443 : 80) }
        return url.scheme?.lowercased() == server.scheme?.lowercased() && url.host?.lowercased() == server.host?.lowercased() && port(url) == port(server)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        if sameOrigin(url) || (url.absoluteString == "about:blank") { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        if navigationAction.navigationType == .linkActivated && ["https", "http"].contains(url.scheme?.lowercased() ?? "") { UIApplication.shared.open(url) }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, sameOrigin(url) { webView.load(navigationAction.request) }
        return nil
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { errorLabel.isHidden = true }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { errorLabel.isHidden = true }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { showLoadError(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { showLoadError(error) }
    private func showLoadError(_ error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        errorLabel.text = "连接失败\n\n" + error.localizedDescription + "\n\n请用右下角菜单修改服务器或重新连接。\n自签 HTTPS：先在 iOS 安装并完全信任服务器 CA 证书。"
        errorLabel.isHidden = false
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        errorLabel.text = "投屏进程已结束，请用菜单重新连接。"
        errorLabel.isHidden = false
    }
}
