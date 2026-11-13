import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Les rappels de stationnement doivent aussi s'afficher quand l'app est
    // au premier plan (voir userNotificationCenter(_:willPresent:…)).
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    ParkingReminders.register(with: engineBridge.applicationRegistrar.messenger())
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if ParkingReminders.identifiers.contains(notification.request.identifier) {
      completionHandler([.banner, .list, .sound])
      return
    }
    super.userNotificationCenter(
      center, willPresent: notification, withCompletionHandler: completionHandler)
  }
}

/// Rappels de stationnement : notifications LOCALES, programmées sur
/// l'appareil. Aucun serveur, aucun jeton de notification distante.
///
/// Deux familles indépendantes : la fin du ticket (bientôt, puis terminé) et
/// le rappel « marché » la veille d'un marché proche de la voiture.
///
/// Canal `parkradar/reminders` :
///  - `schedule` { items: [{ id, title, body, at (ms depuis 1970) }],
///    replace: [id] } → Bool (faux si l'utilisateur refuse les
///    notifications) ; `replace` liste les rappels en attente à retirer
///    avant de programmer (par défaut : ceux du ticket) ;
///  - `cancel` { ids: [id] } → retire ces rappels, en attente et déjà
///    affichés (par défaut : ceux du ticket).
enum ParkingReminders {
  static let ticketIdentifiers = ["parkradar.reminder.soon", "parkradar.reminder.end"]
  static let marketIdentifiers = ["parkradar.market.eve"]
  static let identifiers = ticketIdentifiers + marketIdentifiers

  /// Ne garde que des identifiants connus ; sans liste, ceux du ticket.
  private static func known(_ raw: Any?) -> [String] {
    guard let list = raw as? [String] else { return ticketIdentifiers }
    return list.filter { identifiers.contains($0) }
  }

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "parkradar/reminders", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let center = UNUserNotificationCenter.current()
      switch call.method {
      case "schedule":
        guard
          let arguments = call.arguments as? [String: Any],
          let items = arguments["items"] as? [[String: Any]]
        else {
          result(
            FlutterError(code: "bad_arguments", message: "items manquant", details: nil))
          return
        }
        let replaced = known(arguments["replace"])
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
          guard granted else {
            DispatchQueue.main.async { result(false) }
            return
          }
          center.removePendingNotificationRequests(withIdentifiers: replaced)
          let now = Date().timeIntervalSince1970
          for item in items {
            guard
              let identifier = item["id"] as? String,
              identifiers.contains(identifier),
              let title = item["title"] as? String,
              let body = item["body"] as? String,
              let at = (item["at"] as? NSNumber)?.doubleValue
            else { continue }
            let delay = at / 1000 - now
            // Un déclencheur à intervalle exige un délai strictement positif.
            guard delay >= 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if #available(iOS 15.0, *) {
              content.interruptionLevel = .timeSensitive
            }
            let trigger = UNTimeIntervalNotificationTrigger(
              timeInterval: delay, repeats: false)
            center.add(
              UNNotificationRequest(
                identifier: identifier, content: content, trigger: trigger))
          }
          DispatchQueue.main.async { result(true) }
        }
      case "cancel":
        let cancelled = known((call.arguments as? [String: Any])?["ids"])
        center.removePendingNotificationRequests(withIdentifiers: cancelled)
        center.removeDeliveredNotifications(withIdentifiers: cancelled)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
