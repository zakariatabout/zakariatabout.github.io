import ActivityKit
import Flutter
import UIKit

/// Activités en direct : la prochaine manœuvre et la fin du ticket, visibles
/// téléphone verrouillé (`lib/services/live_status.dart`).
///
/// Canal `parkradar/live` :
///  - `trip` { … } ou null → montre, met à jour ou retire le trajet ;
///  - `ticket` { … } ou null → de même pour la fin du ticket.
@MainActor
enum LiveStatus {
  static func register(with messenger: FlutterBinaryMessenger) {
    guard #available(iOS 16.2, *) else { return }
    let screen = LiveScreen()
    screen.clearTrips()
    NotificationCenter.default.addObserver(
      forName: UIApplication.willTerminateNotification, object: nil, queue: nil
    ) { _ in LiveScreen.leave() }
    FlutterMethodChannel(name: "parkradar/live", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        let values = call.arguments as? [String: Any]
        switch call.method {
        case "trip": screen.showTrip(values)
        case "ticket": screen.showTicket(values)
        default:
          result(FlutterMethodNotImplemented)
          return
        }
        result(nil)
      }
  }
}

@available(iOS 16.2, *)
@MainActor
private final class LiveScreen {
  /// Sans nouvelles pendant ce temps, l'app ne tourne plus : l'écran verrouillé
  /// cesse de montrer une flèche qui ne vaut plus rien.
  private static let tripLife: TimeInterval = 150

  /// Au-delà, iOS retire l'activité de lui-même.
  private static let longestActivity: TimeInterval = 8 * 3600

  /// Ce que reste affiché le dernier mot d'une app qui s'endort.
  private static let farewell: TimeInterval = 30 * 60

  private var trip: Activity<TripAttributes>?
  private var lastTrip: TripAttributes.ContentState?
  private var heartbeat: Timer?

  /// Ce qu'un trajet interrompu a laissé à l'écran.
  func clearTrips() {
    for left in Activity<TripAttributes>.activities {
      Task { await left.end(nil, dismissalPolicy: .immediate) }
    }
  }

  /// L'app qu'on ferme d'un geste ne laisse pas de flèche derrière elle. iOS ne
  /// lui donne que quelques instants : on attend qu'il ait bien reçu l'ordre.
  nonisolated static func leave() {
    let isDone = DispatchSemaphore(value: 0)
    Task.detached(priority: .userInitiated) {
      for trip in Activity<TripAttributes>.activities {
        await trip.end(nil, dismissalPolicy: .immediate)
      }
      isDone.signal()
    }
    _ = isDone.wait(timeout: .now() + 2)
  }

  func showTrip(_ values: [String: Any]?) {
    guard let values, let state = TripAttributes.ContentState(values: values) else {
      forgetTrip()
      clearTrips()
      return
    }
    if values["isLast"] as? Bool == true {
      let content = ActivityContent(state: state, staleDate: nil)
      let end = Date().addingTimeInterval(Self.farewell)
      let trip = trip
      Task { await trip?.end(content, dismissalPolicy: .after(end)) }
      forgetTrip()
      return
    }
    lastTrip = state
    send(state)
    guard heartbeat == nil else { return }
    // À l'arrêt, rien ne change : on dit seulement que l'app est toujours là.
    heartbeat = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self, let state = self.lastTrip else { return }
        self.send(state)
      }
    }
  }

  private func forgetTrip() {
    heartbeat?.invalidate()
    heartbeat = nil
    lastTrip = nil
    trip = nil
  }

  private func send(_ state: TripAttributes.ContentState) {
    let content = ActivityContent(
      state: state,
      staleDate: state.isDone ? nil : Date().addingTimeInterval(Self.tripLife),
      relevanceScore: 100)
    if let trip {
      // Retirée d'un geste, elle ne revient pas avant le prochain trajet.
      Task { await trip.update(content) }
    } else {
      // Le dernier mot du trajet d'avant y est peut-être encore.
      clearTrips()
      trip = request(TripAttributes(), content)
    }
  }

  func showTicket(_ values: [String: Any]?) {
    let shown = Activity<TicketAttributes>.activities
    guard let values, var state = TicketAttributes.ContentState(values: values),
      state.end.timeIntervalSinceNow < Self.longestActivity
    else {
      for ticket in shown {
        Task { await ticket.end(nil, dismissalPolicy: .immediate) }
      }
      ticketEnd = nil
      return
    }
    let isSame = ticketEnd.map { abs($0.timeIntervalSince(state.end)) < 1 } ?? false
    if let current = shown.first(where: { [.active, .stale].contains($0.activityState) }) {
      if isSame { state.start = current.content.state.start }
      let content = Self.content(state)
      Task { await current.update(content) }
    } else {
      // Retirée d'un geste, elle ne revient qu'avec un autre ticket.
      guard !isSame, state.end > Date(),
        request(TicketAttributes(), Self.content(state)) != nil
      else { return }
    }
    ticketEnd = state.end
  }

  /// Fin du dernier ticket montré, gardée d'une ouverture de l'app à l'autre.
  private var ticketEnd: Date? {
    get { UserDefaults.standard.object(forKey: "liveTicketEnd") as? Date }
    set { UserDefaults.standard.set(newValue, forKey: "liveTicketEnd") }
  }

  private static func content(
    _ state: TicketAttributes.ContentState
  ) -> ActivityContent<TicketAttributes.ContentState> {
    ActivityContent(state: state, staleDate: state.end, relevanceScore: 50)
  }

  /// L'utilisateur peut les refuser, et iOS n'en crée que pour une app à
  /// l'écran.
  private func request<Attributes: ActivityAttributes>(
    _ attributes: Attributes, _ content: ActivityContent<Attributes.ContentState>
  ) -> Activity<Attributes>? {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
    return try? Activity.request(attributes: attributes, content: content)
  }
}

@available(iOS 16.2, *)
extension TripAttributes.ContentState {
  fileprivate init?(values: [String: Any]) {
    guard let headline = values["headline"] as? String else { return nil }
    self.init(
      headline: headline,
      maneuver: values["maneuver"] as? String,
      exit: values["exit"] as? Int,
      exitAngle: values["exitAngle"] as? Double,
      drivesOnLeft: values["drivesOnLeft"] as? Bool ?? false,
      distance: values["distance"] as? String,
      detail: values["detail"] as? String,
      eta: values["eta"] as? String,
      remaining: values["remaining"] as? String,
      isDone: values["isDone"] as? Bool ?? false)
  }
}

@available(iOS 16.2, *)
extension TicketAttributes.ContentState {
  fileprivate init?(values: [String: Any]) {
    guard let end = values["endsAt"] as? NSNumber,
      let title = values["title"] as? String,
      let over = values["over"] as? String
    else { return nil }
    self.init(
      start: Date(),
      end: Date(timeIntervalSince1970: end.doubleValue / 1000),
      title: title,
      over: over,
      note: values["note"] as? String)
  }
}
