import AppIntents

/// Ce qu'on demande sans passer par l'écran de l'app : à Siri, dans la
/// recherche de l'iPhone, d'un bouton du centre de contrôle.
///
/// Ce fichier appartient à l'app et à son extension : le bouton vit dans
/// l'extension, mais le système ouvre l'app et c'est elle qui répond.
@MainActor
final class LaunchInbox {
  static let shared = LaunchInbox()

  private var pending: String?

  /// À qui remettre les demandes, une fois que l'app écoute.
  var deliver: ((String) -> Void)?

  func ask(_ request: String) {
    if let deliver { deliver(request) } else { pending = request }
  }

  /// La demande qui a ouvert l'app, une seule fois.
  func take() -> String? {
    defer { pending = nil }
    return pending
  }
}

@available(iOS 16.0, *)
struct FindMyCar: AppIntent {
  static let title: LocalizedStringResource = "Retrouver ma voiture"
  static let description = IntentDescription("Vous ramène à pied à votre voiture garée.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchInbox.shared.ask("car")
    return .result()
  }
}

@available(iOS 16.0, *)
struct NoteMyCar: AppIntent {
  static let title: LocalizedStringResource = "Je suis garé ici"
  static let description = IntentDescription("Note où est votre voiture, pour la retrouver.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchInbox.shared.ask("park")
    return .result()
  }
}

@available(iOS 16.0, *)
struct GoHome: AppIntent {
  static let title: LocalizedStringResource = "Rentrer à la maison"
  static let description = IntentDescription("Lance le trajet vers votre domicile.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchInbox.shared.ask("home")
    return .result()
  }
}

@available(iOS 16.0, *)
struct GoToWork: AppIntent {
  static let title: LocalizedStringResource = "Aller au travail"
  static let description = IntentDescription("Lance le trajet vers votre travail.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchInbox.shared.ask("work")
    return .result()
  }
}

@available(iOS 16.0, *)
struct ParkAroundMe: AppIntent {
  static let title: LocalizedStringResource = "Me garer autour de moi"
  static let description = IntentDescription("Montre où se garer autour de vous.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    LaunchInbox.shared.ask("around")
    return .result()
  }
}
