import UIKit
import UserNotifications

/// Uygulama penceresi. iOS 27 ile birlikte sahne (UIScene) yaşam döngüsü zorunlu olduğu için
/// pencere burada kurulur; içerik AppDelegate'teki tek WebEkrani örneğidir.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene,
              let app = UIApplication.shared.delegate as? AppDelegate else { return }

        // Bildirime dokunarak açıldıysa o sayfaya git
        if let yanit = connectionOptions.notificationResponse,
           let url = AppDelegate.adres(yanit.notification.request.content.userInfo) {
            app.anaEkran.baslangicAdresi = url
        }
        // Bağlantıyla (ambarkargo.org) açıldıysa o sayfaya git
        if let url = connectionOptions.userActivities.first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb })?.webpageURL,
           WebEkrani.bizim(url) {
            app.anaEkran.baslangicAdresi = url
        }

        let w = UIWindow(windowScene: windowScene)
        w.rootViewController = app.anaEkran
        w.makeKeyAndVisible()
        window = w
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb, let url = userActivity.webpageURL,
              WebEkrani.bizim(url), let app = UIApplication.shared.delegate as? AppDelegate else { return }
        app.anaEkran.ac(url)
    }
}
