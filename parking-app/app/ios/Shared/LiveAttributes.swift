import ActivityKit
import Foundation

/// Trajet montré sur l'écran verrouillé et dans la Dynamic Island. Mêmes champs
/// que `TripStatus` (`lib/services/live_status.dart`).
@available(iOS 16.2, *)
struct TripAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var headline: String
    var maneuver: String?
    var exit: Int?
    var exitAngle: Double?
    var drivesOnLeft: Bool
    var distance: String?
    var detail: String?
    var eta: String?
    var remaining: String?
    var isDone: Bool
  }
}

/// Fin du ticket : le compte à rebours avance tout seul. Mêmes champs que
/// `TicketStatus`.
@available(iOS 16.2, *)
struct TicketAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var start: Date
    var end: Date
    var title: String
    var over: String
    var note: String?
  }
}
