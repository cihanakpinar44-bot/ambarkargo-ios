import UIKit
import WebKit
import UserNotifications

/// ambarkargo.org'u uygulama içinde açan ana ekran.
/// Site, uygulama içinde olduğunu "AmbarIOS" köprüsünden anlar; bildirim izni ve cihaz kimliği bu köprüyle iletilir.
final class WebEkrani: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {

    static let site = URL(string: "https://ambarkargo.org/")!
    static let yesil = UIColor(red: 0x16 / 255, green: 0xA3 / 255, blue: 0x4A / 255, alpha: 1)

    var baslangicAdresi: URL?
    private var web: WKWebView!
    private let yenile = UIRefreshControl()
    private let ilerleme = UIProgressView(progressViewStyle: .bar)
    private var hataKutusu: UIView?
    private var gozlemci: NSKeyValueObservation?
    private var token = ""
    private var izin = "default"

    static func bizim(_ u: URL) -> Bool {
        guard let h = u.host?.lowercased() else { return false }
        return h == "ambarkargo.org" || h == "www.ambarkargo.org"
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        let ayar = WKWebViewConfiguration()
        ayar.allowsInlineMediaPlayback = true
        ayar.mediaTypesRequiringUserActionForPlayback = []
        ayar.websiteDataStore = .default()          // oturum (giriş) kalıcı olsun
        ayar.applicationNameForUserAgent = "AmbarKargoIOS/1.0 Mobile"

        // Köprü: site bu nesneyi görünce uygulama içinde olduğunu anlar (public/app.js)
        let kopru = """
        (function () {
          if (window.AmbarIOS) return;
          window.__ambarIOSToken = window.__ambarIOSToken || '';
          window.__ambarIOSPerm = window.__ambarIOSPerm || 'default';
          window.AmbarIOS = {
            pushToken: function () { return window.__ambarIOSToken || ''; },
            pushPermission: function () { return window.__ambarIOSPerm || 'default'; },
            requestPush: function () { try { window.webkit.messageHandlers.ambar.postMessage({ t: 'requestPush' }); } catch (e) {} },
            platform: 'ios'
          };
        })();
        """
        ayar.userContentController.addUserScript(WKUserScript(source: kopru, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ayar.userContentController.add(ZayifKopru(self), name: "ambar")

        web = WKWebView(frame: .zero, configuration: ayar)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true      // kenardan kaydırınca geri
        web.scrollView.contentInsetAdjustmentBehavior = .always
        web.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 16.4, *) { web.isInspectable = false }
        view.addSubview(web)

        ilerleme.progressTintColor = WebEkrani.yesil
        ilerleme.trackTintColor = .clear
        ilerleme.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(ilerleme)

        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ilerleme.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            ilerleme.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            ilerleme.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ilerleme.heightAnchor.constraint(equalToConstant: 2),
        ])

        // Aşağı çekince sayfayı yenile
        yenile.tintColor = WebEkrani.yesil
        yenile.addTarget(self, action: #selector(sayfayiYenile), for: .valueChanged)
        web.scrollView.refreshControl = yenile

        gozlemci = web.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
            guard let self = self else { return }
            self.ilerleme.isHidden = w.estimatedProgress >= 1
            self.ilerleme.setProgress(Float(w.estimatedProgress), animated: true)
        }

        web.load(URLRequest(url: baslangicAdresi ?? WebEkrani.site))
    }

    // MARK: - Dışarıdan çağrılanlar (AppDelegate)

    func ac(_ url: URL) {
        if isViewLoaded, web != nil { web.load(URLRequest(url: url)) } else { baslangicAdresi = url }
    }

    func cihazKimligi(_ t: String) {
        token = t
        jsCalistir("window.__ambarIOSToken = \(jsMetin(t)); if (window.__ambarPushToken) window.__ambarPushToken(\(jsMetin(t)));")
    }

    func izinDurumu(_ d: UNAuthorizationStatus) {
        switch d {
        case .authorized, .provisional, .ephemeral: izin = "granted"
        case .denied: izin = "denied"
        default: izin = "default"
        }
        jsCalistir("window.__ambarIOSPerm = \(jsMetin(izin)); if (window.__ambarPushPerm) window.__ambarPushPerm();")
    }

    private func jsCalistir(_ s: String) {
        guard isViewLoaded, web != nil else { return }
        web.evaluateJavaScript(s, completionHandler: nil)
    }

    private func jsMetin(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let a = String(data: d, encoding: .utf8) ?? "[\"\"]"
        return String(a.dropFirst().dropLast())
    }

    // MARK: - Köprü mesajları

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let b = message.body as? [String: Any], let t = b["t"] as? String else { return }
        if t == "requestPush", let app = UIApplication.shared.delegate as? AppDelegate {
            app.bildirimIzniIste()
        }
    }

    // MARK: - Gezinme

    @objc private func sayfayiYenile() {
        if web.url == nil { web.load(URLRequest(url: WebEkrani.site)) } else { web.reload() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let sema = url.scheme?.lowercased() ?? ""
        if sema == "http" || sema == "https" {
            // Kendi sitemiz uygulamada, diğer siteler (WhatsApp, harita, ödeme sayfası dışı bağlantılar) Safari'de
            if WebEkrani.bizim(url) || action.targetFrame?.isMainFrame == false || sema == "about" {
                return decisionHandler(.allow)
            }
            if action.navigationType == .linkActivated || action.targetFrame == nil {
                UIApplication.shared.open(url)
                return decisionHandler(.cancel)
            }
            return decisionHandler(.allow)   // ödeme gibi yönlendirmeler uygulamada kalır
        }
        if sema == "about" || sema == "blob" || sema == "data" { return decisionHandler(.allow) }
        // tel:, mailto:, whatsapp:, sms: … telefonun kendi uygulamasıyla açılır
        UIApplication.shared.open(url)
        decisionHandler(.cancel)
    }

    // target="_blank" bağlantılar
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if WebEkrani.bizim(url) { webView.load(URLRequest(url: url)) } else { UIApplication.shared.open(url) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        hataKutusu?.removeFromSuperview(); hataKutusu = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        yenile.endRefreshing()
        // Sayfa her yüklendiğinde izin ve kimlik bilgisini yeniden ver (site gerektiğinde kaydeder)
        izinDurumuGuncelle()
        if !token.isEmpty { cihazKimligi(token) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { hata(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { hata(error) }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    private func izinDurumuGuncelle() {
        UNUserNotificationCenter.current().getNotificationSettings { a in
            DispatchQueue.main.async { self.izinDurumu(a.authorizationStatus) }
        }
    }

    // İnternet yoksa sade bir uyarı ve "Tekrar dene"
    private func hata(_ e: Error) {
        yenile.endRefreshing()
        let k = (e as NSError).code
        if k == NSURLErrorCancelled { return }
        hataKutusu?.removeFromSuperview()
        let kutu = UIView(); kutu.backgroundColor = .white; kutu.translatesAutoresizingMaskIntoConstraints = false
        let logo = UIImageView(image: UIImage(named: "Logo")); logo.contentMode = .scaleAspectFit
        let yazi = UILabel(); yazi.text = "İnternet bağlantısı yok.\nBağlantını kontrol edip tekrar dene."
        yazi.numberOfLines = 0; yazi.textAlignment = .center; yazi.textColor = .darkGray; yazi.font = .systemFont(ofSize: 16)
        let dugme = UIButton(type: .system); dugme.setTitle("Tekrar dene", for: .normal)
        dugme.setTitleColor(.white, for: .normal); dugme.backgroundColor = WebEkrani.yesil
        dugme.titleLabel?.font = .boldSystemFont(ofSize: 17); dugme.layer.cornerRadius = 12
        dugme.contentEdgeInsets = UIEdgeInsets(top: 12, left: 28, bottom: 12, right: 28)
        dugme.addTarget(self, action: #selector(sayfayiYenile), for: .touchUpInside)
        let yigin = UIStackView(arrangedSubviews: [logo, yazi, dugme]); yigin.axis = .vertical; yigin.spacing = 20
        yigin.alignment = .center; yigin.translatesAutoresizingMaskIntoConstraints = false
        kutu.addSubview(yigin); view.addSubview(kutu)
        NSLayoutConstraint.activate([
            kutu.topAnchor.constraint(equalTo: view.topAnchor), kutu.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            kutu.leadingAnchor.constraint(equalTo: view.leadingAnchor), kutu.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            yigin.centerXAnchor.constraint(equalTo: kutu.centerXAnchor), yigin.centerYAnchor.constraint(equalTo: kutu.centerYAnchor),
            yigin.leadingAnchor.constraint(greaterThanOrEqualTo: kutu.leadingAnchor, constant: 32),
            logo.widthAnchor.constraint(equalToConstant: 96), logo.heightAnchor.constraint(equalToConstant: 96),
        ])
        hataKutusu = kutu
    }

    // MARK: - Site pencereleri (alert / confirm / prompt) ve mikrofon izni

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Tamam", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Vazgeç", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "Tamam", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Vazgeç", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "Tamam", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        present(a, animated: true)
    }

    // Sesli asistan: yalnızca kendi sitemiz mikrofonu isteyebilir (telefon ayrıca kendi iznini sorar)
    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let h = origin.host.lowercased()
        decisionHandler((h == "ambarkargo.org" || h == "www.ambarkargo.org") && type == .microphone ? .grant : .prompt)
    }
}

/// WKUserContentController ekranı güçlü tutmasın diye ara nesne
private final class ZayifKopru: NSObject, WKScriptMessageHandler {
    weak var hedef: WKScriptMessageHandler?
    init(_ h: WKScriptMessageHandler) { hedef = h }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        hedef?.userContentController(c, didReceive: m)
    }
}
