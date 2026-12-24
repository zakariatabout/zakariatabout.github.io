import SwiftUI
import WidgetKit

@main
struct ParkRadarLive: WidgetBundle {
  var body: some Widget {
    TripActivity()
    TicketActivity()
    if #available(iOS 18.0, *) {
      NoteCarControl()
      FindCarControl()
    }
  }
}

/// « Je suis garé », dans le centre de contrôle, sur l'écran verrouillé ou sur
/// le bouton Action.
@available(iOS 18.0, *)
struct NoteCarControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "fr.zakariatabout.parkingApp.park") {
      ControlWidgetButton(action: NoteMyCar()) {
        Label("Je suis garé", systemImage: "parkingsign.circle.fill")
      }
    }
    .displayName("Je suis garé")
    .description("Note où est votre voiture, pour la retrouver.")
  }
}

@available(iOS 18.0, *)
struct FindCarControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "fr.zakariatabout.parkingApp.car") {
      ControlWidgetButton(action: FindMyCar()) {
        Label("Ma voiture", systemImage: "figure.walk")
      }
    }
    .displayName("Retrouver ma voiture")
    .description("Vous ramène à pied à votre voiture garée.")
  }
}

/// Couleurs du guidage (`ParkRadarNav`, `park_radar_tokens.dart`).
enum Palette {
  static let trip = Color(red: 0x1D / 255, green: 0x63 / 255, blue: 0xED / 255)
  static let tripTop = Color(red: 0x3B / 255, green: 0x8B / 255, blue: 0xFF / 255)
  static let done = Color(red: 0x16 / 255, green: 0x65 / 255, blue: 0x34 / 255)
  static let doneTop = Color(red: 0x15 / 255, green: 0x80 / 255, blue: 0x3D / 255)
  static let night = Color(red: 0x10 / 255, green: 0x1A / 255, blue: 0x30 / 255)
  static let sky = Color(red: 0x60 / 255, green: 0xA5 / 255, blue: 0xFA / 255)
  static let mint = Color(red: 0x86 / 255, green: 0xEF / 255, blue: 0xAC / 255)
  static let alert = Color(red: 0xF9 / 255, green: 0x70 / 255, blue: 0x66 / 255)
}

/// Le « P » des panneaux.
struct ParkSign: View {
  var body: some View {
    GeometryReader { box in
      let side = min(box.size.width, box.size.height)
      Text("P")
        .font(.system(size: side * 0.68, weight: .heavy))
        .foregroundStyle(.white)
        .frame(width: side, height: side)
        .background(Palette.trip, in: RoundedRectangle(cornerRadius: side * 0.26))
        .overlay(
          RoundedRectangle(cornerRadius: side * 0.26)
            .strokeBorder(.white.opacity(0.35), lineWidth: side * 0.03))
    }
    .accessibilityHidden(true)
  }
}

extension View {
  /// iOS coupe une bannière de plus de 160 points : ses textes, déjà grands,
  /// ne grandissent que jusque-là.
  func bannerText() -> some View {
    dynamicTypeSize(...DynamicTypeSize.xxLarge)
  }
}

extension WidgetConfiguration {
  /// Apple Watch et CarPlay reçoivent leur propre mise en page.
  func withSmallScreens() -> some WidgetConfiguration {
    if #available(iOS 18.0, *) {
      return supplementalActivityFamilies([.small])
    }
    return self
  }
}

/// [small] sur Apple Watch et CarPlay, [large] sur l'écran verrouillé.
struct ByScreen<Large: View, Small: View>: View {
  @ViewBuilder let large: Large
  @ViewBuilder let small: Small

  var body: some View {
    if #available(iOS 18.0, *) {
      ByFamily(large: large, small: small)
    } else {
      large
    }
  }
}

@available(iOS 18.0, *)
private struct ByFamily<Large: View, Small: View>: View {
  let large: Large
  let small: Small

  @Environment(\.activityFamily) private var family

  var body: some View {
    if family == .small { small } else { large }
  }
}
