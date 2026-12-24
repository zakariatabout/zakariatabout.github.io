import Flutter
import MapKit
import UIKit

/// La rue photographiée par Apple (`lib/services/street_photos.dart`), là où
/// ses voitures sont passées.
///
/// Canal `parkradar/street` :
///  - `sees` { at: [latitude, longitude] } → Bool : vrai s'il y a une photo ici ;
///  - `photo` { at, size: [largeur, hauteur], scale } → octets d'une image, ou
///    nil s'il n'y a pas de photo ici ;
///  - `open` { at } → Bool : la montre en plein écran, où l'on regarde autour
///    de soi ; faux si elle n'a pas pu s'ouvrir.
@MainActor
enum StreetPhotos {
  /// Dernier endroit regardé : l'ouvrir en grand ne redemande rien.
  private static var last: (at: [Double], scene: Any)?

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "parkradar/street", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard
        let arguments = call.arguments as? [String: Any],
        let at = arguments["at"] as? [Double], at.count == 2
      else {
        result(FlutterError(code: "bad_arguments", message: "at attendu", details: nil))
        return
      }
      guard #available(iOS 16.0, *) else {
        result(nil)
        return
      }
      switch call.method {
      case "sees":
        Task { result(await scene(at: at) != nil) }
      case "photo":
        guard
          let size = arguments["size"] as? [Double], size.count == 2,
          let scale = arguments["scale"] as? Double
        else {
          result(
            FlutterError(code: "bad_arguments", message: "size et scale attendus", details: nil))
          return
        }
        Task {
          let photo = await photo(
            at: at, size: CGSize(width: size[0], height: size[1]), scale: scale)
          result(photo.map(FlutterStandardTypedData.init(bytes:)))
        }
      case "open":
        Task { result(await open(at)) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  @available(iOS 16.0, *)
  private static func scene(at: [Double]) async -> MKLookAroundScene? {
    if let last, last.at == at { return last.scene as? MKLookAroundScene }
    let request = MKLookAroundSceneRequest(
      coordinate: CLLocationCoordinate2D(latitude: at[0], longitude: at[1]))
    guard let scene = try? await request.scene else { return nil }
    last = (at, scene)
    return scene
  }

  @available(iOS 16.0, *)
  private static func photo(at: [Double], size: CGSize, scale: Double) async -> Data? {
    guard let scene = await scene(at: at) else { return nil }
    let options = MKLookAroundSnapshotter.Options()
    options.size = size
    options.traitCollection = UITraitCollection(displayScale: scale)
    let snapshot = try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot
    return snapshot?.image.jpegData(compressionQuality: 0.85)
  }

  @available(iOS 16.0, *)
  private static func open(_ at: [Double]) async -> Bool {
    guard
      let scene = await scene(at: at),
      let screen = UIApplication.shared.screenInFront
    else { return false }
    let street = MKLookAroundViewController(scene: scene)
    street.modalPresentationStyle = .fullScreen
    screen.present(street, animated: true)
    return true
  }
}
