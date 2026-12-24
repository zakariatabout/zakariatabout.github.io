import AppIntents
import Flutter
import UIKit

/// Ce qu'on demande avant même de voir l'app : un appui long sur son icône, ou
/// une phrase à Siri (`lib/services/launch_requests.dart`).
///
/// Canal `parkradar/launch` :
///  - `take` → String?, la demande qui a ouvert l'app, une seule fois ;
///  - `offer` [{ id, title, icon }] → raccourcis de l'icône ;
///  - `ask` String, envoyé à Flutter : une demande reçue app ouverte.
@MainActor
final class LaunchRequests {
  static let shared = LaunchRequests()

  private var channel: FlutterMethodChannel?
  private var pending: String?

  /// Vrai une fois que Flutter a pris la première demande : il écoute.
  private var isHeard = false

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "parkradar/launch", binaryMessenger: messenger)
    self.channel = channel
    isHeard = false
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "take":
        self?.isHeard = true
        result(self?.pending)
        self?.pending = nil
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

  func ask(_ request: String) {
    guard isHeard, let channel else {
      pending = request
      return
    }
    channel.invokeMethod("ask", arguments: request)
  }
}

// MARK: - Siri, Spotlight et l'app Raccourcis

@available(iOS 16.0, *)
struct FindMyCar: AppIntent {
  static let title: LocalizedStringResource = "Retrouver ma voiture"
  static let description = IntentDescription("Vous ramène à pied à votre voiture garée.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchRequests.shared.ask("car")
    return .result()
  }
}

@available(iOS 16.0, *)
struct NoteMyCar: AppIntent {
  static let title: LocalizedStringResource = "Je suis garé ici"
  static let description = IntentDescription("Note où est votre voiture, pour la retrouver.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchRequests.shared.ask("park")
    return .result()
  }
}

@available(iOS 16.0, *)
struct GoHome: AppIntent {
  static let title: LocalizedStringResource = "Rentrer à la maison"
  static let description = IntentDescription("Lance le trajet vers votre domicile.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchRequests.shared.ask("home")
    return .result()
  }
}

@available(iOS 16.0, *)
struct GoToWork: AppIntent {
  static let title: LocalizedStringResource = "Aller au travail"
  static let description = IntentDescription("Lance le trajet vers votre travail.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchRequests.shared.ask("work")
    return .result()
  }
}

@available(iOS 16.0, *)
struct ParkAroundMe: AppIntent {
  static let title: LocalizedStringResource = "Me garer autour de moi"
  static let description = IntentDescription("Montre où se garer autour de vous.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchRequests.shared.ask("around")
    return .result()
  }
}

/// Les phrases marchent dès l'installation, sans rien régler.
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
