import AppIntents
import Flutter
import UIKit

/// Ce qu'on demande avant même de voir l'app : un appui long sur son icône,
/// une phrase à Siri, un bouton du centre de contrôle
/// (`lib/services/launch_requests.dart`).
///
/// Canal `parkradar/launch` :
///  - `take` → String?, la demande qui a ouvert l'app, une seule fois ;
///  - `offer` [{ id, title, icon }] → raccourcis de l'icône ;
///  - `ask` String, envoyé à Flutter : une demande reçue app ouverte.
@MainActor
enum LaunchRequests {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "parkradar/launch", binaryMessenger: messenger)
    LaunchInbox.shared.deliver = nil
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "take":
        LaunchInbox.shared.deliver = { channel.invokeMethod("ask", arguments: $0) }
        result(LaunchInbox.shared.take())
      case "offer":
        guard let items = call.arguments as? [[String: String]] else {
          result(
            FlutterError(code: "bad_arguments", message: "liste attendue", details: nil))
          return
        }
        UIApplication.shared.shortcutItems = items.compactMap { item in
          guard let id = item["id"], let title = item["title"] else { return nil }
          return UIApplicationShortcutItem(
            type: id,
            localizedTitle: title,
            localizedSubtitle: nil,
            icon: item["icon"].map { UIApplicationShortcutIcon(systemImageName: $0) })
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Siri, la recherche de l'iPhone et l'app Raccourcis : les phrases marchent
/// dès l'installation, sans rien régler.
@available(iOS 16.0, *)
struct ParkRadarShortcuts: AppShortcutsProvider {
  static let shortcutTileColor = ShortcutTileColor.blue

  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: FindMyCar(),
      phrases: [
        "Retrouve ma voiture avec \(.applicationName)",
        "Retrouver ma voiture avec \(.applicationName)",
        "Où est ma voiture avec \(.applicationName)",
        "Où est garée ma voiture avec \(.applicationName)",
      ],
      shortTitle: "Retrouver ma voiture",
      systemImageName: "figure.walk")
    AppShortcut(
      intent: NoteMyCar(),
      phrases: [
        "Je suis garé avec \(.applicationName)",
        "Je suis garée avec \(.applicationName)",
        "Je me suis garé avec \(.applicationName)",
        "Je me suis garée avec \(.applicationName)",
        "Note ma place avec \(.applicationName)",
      ],
      shortTitle: "Je suis garé ici",
      systemImageName: "parkingsign.circle")
    AppShortcut(
      intent: ParkAroundMe(),
      phrases: [
        "Trouve une place avec \(.applicationName)",
        "Où me garer avec \(.applicationName)",
        "Je cherche une place avec \(.applicationName)",
      ],
      shortTitle: "Me garer ici",
      systemImageName: "location.magnifyingglass")
    AppShortcut(
      intent: GoHome(),
      phrases: [
        "Rentrer à la maison avec \(.applicationName)",
        "Ramène-moi à la maison avec \(.applicationName)",
      ],
      shortTitle: "Maison",
      systemImageName: "house")
    AppShortcut(
      intent: GoToWork(),
      phrases: [
        "Aller au travail avec \(.applicationName)",
        "Emmène-moi au travail avec \(.applicationName)",
      ],
      shortTitle: "Travail",
      systemImageName: "briefcase")
  }
}
