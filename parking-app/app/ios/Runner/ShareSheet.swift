import Flutter
import LinkPresentation
import UIKit

/// Feuille de partage du système (`lib/services/share_sheet.dart`).
///
/// Canal `parkradar/share` :
///  - `share` { text, title, from: [x, y, largeur, hauteur]? } → Bool, faux si
///    elle n'a pas pu s'ouvrir.
@MainActor
enum ShareSheet {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "parkradar/share", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "share" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let arguments = call.arguments as? [String: Any],
        let text = arguments["text"] as? String,
        let title = arguments["title"] as? String
      else {
        result(
          FlutterError(code: "bad_arguments", message: "text et title attendus", details: nil))
        return
      }
      let from = (arguments["from"] as? [Double]).flatMap {
        $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil
      }
      result(show(SharedMessage(text: text, title: title), from: from))
    }
  }

  private static func show(_ message: SharedMessage, from: CGRect?) -> Bool {
    guard let screen = UIApplication.shared.screenInFront else { return false }
    let sheet = UIActivityViewController(
      activityItems: [message], applicationActivities: nil)
    // Sur un iPad, elle sort de ce qu'on a touché.
    sheet.popoverPresentationController?.sourceView = screen.view
    sheet.popoverPresentationController?.sourceRect =
      from ?? CGRect(x: screen.view.bounds.midX, y: screen.view.bounds.midY, width: 1, height: 1)
    screen.present(sheet, animated: true)
    return true
  }
}

extension UIApplication {
  /// L'écran devant tous les autres.
  @MainActor
  var screenInFront: UIViewController? {
    let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    var screen = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let above = screen?.presentedViewController { screen = above }
    return screen
  }
}

/// Un texte, et le titre que lui donnent la feuille et l'objet d'un e-mail.
private final class SharedMessage: NSObject, UIActivityItemSource {
  let text: String
  let title: String

  init(text: String, title: String) {
    self.text = text
    self.title = title
  }

  func activityViewControllerPlaceholderItem(_: UIActivityViewController) -> Any { text }

  func activityViewController(
    _: UIActivityViewController, itemForActivityType _: UIActivity.ActivityType?
  ) -> Any? { text }

  func activityViewController(
    _: UIActivityViewController, subjectForActivityType _: UIActivity.ActivityType?
  ) -> String { title }

  func activityViewControllerLinkMetadata(
    _: UIActivityViewController
  ) -> LPLinkMetadata? {
    let card = LPLinkMetadata()
    card.title = title
    card.iconProvider = UIImage(named: "AppIcon60x60").map(NSItemProvider.init(object:))
    return card
  }
}
