import UIKit
import Flutter
import Firebase
import FirebaseMessaging
import UserNotifications
// import StoreKit  // ⬅️ AppDelegate에서 굳이 안 씀. 필요 없으면 지워도 됨.

@main
@objc class AppDelegate: FlutterAppDelegate, MessagingDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FirebaseApp.configure()

    UNUserNotificationCenter.current().delegate = self
    Messaging.messaging().delegate = self

    // 🔻 외부결제 모달/채널 완전 제거
    // if let controller = window?.rootViewController as? FlutterViewController { ... }

    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // 🔔 포그라운드 푸시 표시
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.alert, .badge, .sound])
  }

  // 🔔 출근 전날 알림 [갈게요](#576) — 앱을 열지 않고 답한다.
  // 카테고리 WORK_D1·버튼 work_go는 main.dart(flutter_local_notifications)가 등록하고, 서버 푸시가 aps.category로 단다.
  // 서버 푸시(userInfo에 confirmId)만 여기서 처리. 로컬 알림(앱이 켜져 있을 때)은 플러그인 → Dart가 처리한다.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    guard response.actionIdentifier == "work_go",
          let confirmId = Int(info["confirmId"] as? String ?? ""),
          let url = URL(string: "https://albailju.co.kr/api/work-confirmation/\(confirmId)/status") else {
      super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
      return
    }
    let defaults = UserDefaults.standard
    let token = defaults.string(forKey: "flutter.accessToken") ?? defaults.string(forKey: "flutter.authToken") ?? ""
    let status = (info["answerStatus"] as? String) == "day_of_confirmed" ? "day_of_confirmed" : "day_before_confirmed"
    var req = URLRequest(url: url, timeoutInterval: 20)
    req.httpMethod = "PATCH"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    req.setValue("ios", forHTTPHeaderField: "X-Platform")
    req.httpBody = try? JSONSerialization.data(withJSONObject: ["status": status, "actorType": "worker"])
    URLSession.shared.dataTask(with: req) { _, resp, _ in
      let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
      let ok = code == 200 || code == 409 // 409 = 이미 답했거나 지난 약속
      if ok {
        // Dart가 다음 실행 때 push_action_tap 이벤트로 올린다(main.dart _flushNativePushActionTaps)
        defaults.set(defaults.integer(forKey: "flutter.push_action_pending") + 1, forKey: "flutter.push_action_pending")
        completionHandler()
      } else {
        // 답한 줄 알고 있으면 안 된다 — 실패를 알린다
        let c = UNMutableNotificationContent()
        c.title = "출근 확인이 전해지지 않았어요"
        c.body = "알바일주 앱을 열어 근무 카드에서 [갈게요]를 다시 눌러 주세요."
        c.sound = .default
        center.add(UNNotificationRequest(identifier: "work_go_fail_\(confirmId)", content: c, trigger: nil)) { _ in
          completionHandler()
        }
      }
    }.resume()
  }

  // 🔔 FCM 토큰 등록
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // 🔔 FCM 토큰 수신 로그
  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    print("📲 iOS FCM 토큰 수신됨: \(String(describing: fcmToken))")
  }
}
