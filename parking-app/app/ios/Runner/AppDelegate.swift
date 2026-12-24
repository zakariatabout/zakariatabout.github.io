import AVFoundation
import CoreLocation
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
    RecordedVoice.register(with: engineBridge.applicationRegistrar.messenger())
    Compass.register(with: engineBridge.applicationRegistrar.messenger())
    LaunchRequests.register(with: engineBridge.applicationRegistrar.messenger())
    LiveStatus.register(with: engineBridge.applicationRegistrar.messenger())
    ShareSheet.register(with: engineBridge.applicationRegistrar.messenger())
    StreetPhotos.register(with: engineBridge.applicationRegistrar.messenger())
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

/// Joue les phrases enregistrées du guidage (`lib/services/voice_player.dart`).
///
/// Canal `parkradar/voice` :
///  - `play` { wav: octets, rate: vitesse } → Bool, quand le son se tait ; faux
///    s'il n'a pas pu être joué ;
///  - `stop` → coupe le son en cours.
///
/// Même comportement que la voix du téléphone : elle passe en mode silencieux,
/// baisse la musique le temps de la phrase, et la rend ensuite.
final class RecordedVoice: NSObject, AVAudioPlayerDelegate {
  private static var shared: RecordedVoice?

  private var player: AVAudioPlayer?
  private var onSilence: FlutterResult?

  static func register(with messenger: FlutterBinaryMessenger) {
    let voice = RecordedVoice()
    shared = voice
    // Un appel coupe la phrase sans prévenir le lecteur.
    NotificationCenter.default.addObserver(
      voice, selector: #selector(sessionWasInterrupted),
      name: AVAudioSession.interruptionNotification, object: nil)
    FlutterMethodChannel(name: "parkradar/voice", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "play":
          guard
            let arguments = call.arguments as? [String: Any],
            let wav = arguments["wav"] as? FlutterStandardTypedData
          else {
            result(FlutterError(code: "bad_arguments", message: "wav manquant", details: nil))
            return
          }
          voice.play(
            wav.data, rate: (arguments["rate"] as? NSNumber)?.floatValue ?? 1, result: result)
        case "stop":
          voice.finish(played: true)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private func play(_ wav: Data, rate: Float, result: @escaping FlutterResult) {
    // La phrase précédente s'arrête sans rendre la musique : elle remonterait
    // le temps d'un souffle.
    silence(played: true)
    onSilence = result
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(
        .playback, mode: .voicePrompt,
        options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
      try session.setActive(true)
      let player = try AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue)
      player.delegate = self
      player.enableRate = true
      player.rate = rate
      self.player = player
      if !player.play() { finish(played: false) }
    } catch {
      finish(played: false)
    }
  }

  private func silence(played: Bool) {
    player?.delegate = nil
    player?.stop()
    player = nil
    onSilence?(played)
    onSilence = nil
  }

  private func finish(played: Bool) {
    guard player != nil || onSilence != nil else { return }
    silence(played: played)
    giveSoundBack()
  }

  /// Rend la musique à son volume. iOS refuse tant qu'il croit encore le son
  /// en cours : un second essai suit, sauf si une autre phrase a commencé.
  private func giveSoundBack(isRetry: Bool = false) {
    do {
      try AVAudioSession.sharedInstance().setActive(
        false, options: .notifyOthersOnDeactivation)
    } catch {
      guard !isRetry else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
        guard let self, self.player == nil else { return }
        self.giveSoundBack(isRetry: true)
      }
    }
  }

  @objc private func sessionWasInterrupted(_ notification: Notification) {
    let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
    guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
    DispatchQueue.main.async { self.finish(played: true) }
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    finish(played: true)
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    finish(played: false)
  }
}

/// Boussole de la marche à pied (`lib/services/compass_native.dart`).
///
/// Canal d'événements `parkradar/compass` : direction du haut de l'écran, en
/// degrés depuis le nord. Il se tait sans boussole, ou quand elle doute d'elle.
/// Rien n'est gardé ni envoyé.
final class Compass: NSObject, FlutterStreamHandler, CLLocationManagerDelegate {
  private static var shared: Compass?

  private lazy var manager = CLLocationManager()
  private var events: FlutterEventSink?

  /// Au-delà, en degrés, la flèche pourrait envoyer du mauvais côté.
  private static let worstError = 60.0

  static func register(with messenger: FlutterBinaryMessenger) {
    let compass = Compass()
    shared = compass
    FlutterEventChannel(name: "parkradar/compass", binaryMessenger: messenger)
      .setStreamHandler(compass)
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    guard CLLocationManager.headingAvailable() else { return nil }
    self.events = events
    manager.delegate = self
    // Le vrai nord dépend de l'endroit : iOS ne le donne qu'à qui suit aussi
    // la position. Celle-ci est lue au plus vague, et n'est pas utilisée.
    manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    manager.distanceFilter = 3000
    manager.startUpdatingLocation()
    manager.startUpdatingHeading()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    guard events != nil else { return nil }
    events = nil
    manager.stopUpdatingHeading()
    manager.stopUpdatingLocation()
    return nil
  }

  func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
    // Le téléphone a tourné avec son écran : la prochaine mesure en tient compte.
    let held = Self.orientation
    if manager.headingOrientation != held {
      manager.headingOrientation = held
      return
    }
    guard heading.headingAccuracy >= 0, heading.headingAccuracy <= Self.worstError else { return }
    events?(heading.trueHeading >= 0 ? heading.trueHeading : heading.magneticHeading)
  }

  /// Sans autorisation, la position ne vient pas : le nord des aimants suffit.
  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

  /// Un écran tourné vers la gauche l'est parce que le téléphone l'est vers la
  /// droite.
  private static var orientation: CLDeviceOrientation {
    let scene = UIApplication.shared.connectedScenes.lazy
      .compactMap { $0 as? UIWindowScene }.first
    switch scene?.interfaceOrientation {
    case .landscapeLeft: return .landscapeRight
    case .landscapeRight: return .landscapeLeft
    case .portraitUpsideDown: return .portraitUpsideDown
    default: return .portrait
    }
  }
}
