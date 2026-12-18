import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

/// Uygulamanın başlangıcı: pencere, Firebase ve telefon bildirimleri.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {

    let anaEkran = WebEkrani()

    /// Firebase dosyası (GoogleService-Info.plist) yoksa uygulama yine çalışır, yalnızca bildirimler kapalı olur.
    static var firebaseVar = false

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
            Messaging.messaging().delegate = self
            AppDelegate.firebaseVar = true
        }
        UNUserNotificationCenter.current().delegate = self

        // Bildirime dokunarak açıldıysa o sayfaya git
        if let bilgi = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
            anaEkran.baslangicAdresi = AppDelegate.adres(bilgi)
        }

        // Daha önce izin verildiyse cihaz kimliğini yenile
        UNUserNotificationCenter.current().getNotificationSettings { ayar in
            if ayar.authorizationStatus == .authorized || ayar.authorizationStatus == .provisional {
                DispatchQueue.main.async { application.registerForRemoteNotifications() }
            }
            DispatchQueue.main.async { self.anaEkran.izinDurumu(ayar.authorizationStatus) }
        }
        return true
    }

    // MARK: - Sahne (iOS 13+ zorunlu sahne yaşam döngüsü; pencere SceneDelegate'te kurulur)

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let ayar = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        ayar.delegateClass = SceneDelegate.self
        return ayar
    }

    // MARK: - Bildirim izni (site "requestPush" dediğinde)

    func bildirimIzniIste() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { izin, _ in
            DispatchQueue.main.async {
                if izin { UIApplication.shared.registerForRemoteNotifications() }
                UNUserNotificationCenter.current().getNotificationSettings { ayar in
                    DispatchQueue.main.async { self.anaEkran.izinDurumu(ayar.authorizationStatus) }
                }
            }
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        if AppDelegate.firebaseVar { Messaging.messaging().apnsToken = deviceToken }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NSLog("[bildirim] APNs kaydı başarısız: \(error.localizedDescription)")
    }

    // Firebase cihaz kimliği hazır olunca siteye iletilir (site /bildirim-cihaz adresine kaydeder)
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let t = fcmToken, !t.isEmpty else { return }
        DispatchQueue.main.async { self.anaEkran.cihazKimligi(t) }
    }

    // MARK: - Bildirim gösterimi ve dokunma

    // Uygulama açıkken de bildirim üstte görünsün
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    // Bildirime dokununca ilgili sayfa açılır
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let url = AppDelegate.adres(response.notification.request.content.userInfo) {
            anaEkran.ac(url)
        }
        completionHandler()
    }

    /// Bildirimdeki "url" alanı; yalnızca kendi sitemizin adresleri kabul edilir.
    static func adres(_ bilgi: [AnyHashable: Any]) -> URL? {
        guard let s = bilgi["url"] as? String, let u = URL(string: s), WebEkrani.bizim(u) else { return nil }
        return u
    }
}
