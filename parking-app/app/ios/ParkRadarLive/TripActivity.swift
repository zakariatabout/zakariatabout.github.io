import ActivityKit
import SwiftUI
import WidgetKit

/// Le guidage quand l'app n'est pas à l'écran : la prochaine manœuvre, sa
/// distance, la voie à prendre et l'heure d'arrivée.
struct TripActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TripAttributes.self) { context in
      let step = TripStep(context)
      ByScreen {
        TripBanner(step: step)
      } small: {
        TripTile(step: step)
      }
      .activityBackgroundTint(Palette.night)
      .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let step = TripStep(context)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          TripSign(step: step)
            .frame(width: 54, height: 54)
            .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          TripText(step: step, distanceSize: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          TripArrival(step: step)
            .padding(.top, 6)
            .padding(.horizontal, 8)
        }
      } compactLeading: {
        TripSign(step: step)
          .frame(width: 24, height: 24)
      } compactTrailing: {
        if let distance = step.distance {
          Text(distance)
            .font(.system(size: 15, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(step.tint)
        }
      } minimal: {
        TripSign(step: step)
          .frame(width: 22, height: 22)
      }
      .keylineTint(step.tint)
    }
    .withSmallScreens()
  }
}

/// Ce qu'il y a à dire de ce trajet. Sans nouvelles de l'app, plus une flèche ni
/// une distance : elles ne vaudraient plus rien.
private struct TripStep {
  let state: TripAttributes.ContentState
  let isStale: Bool

  init(_ context: ActivityViewContext<TripAttributes>) {
    state = context.state
    isStale = context.isStale
  }

  var headline: String {
    isStale ? String(localized: "Guidage interrompu") : state.headline
  }
  var detail: String? {
    isStale ? String(localized: "Touchez pour le reprendre") : state.detail
  }
  var distance: String? { isStale ? nil : state.distance }
  var eta: String? { isStale ? nil : state.eta }
  var remaining: String? { isStale ? nil : state.remaining }
  var tint: Color { state.isDone ? Palette.mint : Palette.sky }
  var background: [Color] {
    state.isDone
      ? [Palette.doneTop, Palette.done] : [Palette.tripTop, Palette.trip]
  }
}

private struct TripSign: View {
  let step: TripStep

  var body: some View {
    if step.isStale {
      symbol("pause.fill", scale: 0.55)
    } else if let maneuver = step.state.maneuver {
      ManeuverArrow(
        maneuver: maneuver,
        exit: step.state.exit,
        exitAngle: step.state.exitAngle,
        drivesOnLeft: step.state.drivesOnLeft)
    } else if step.state.isDone {
      ParkSign()
    } else {
      symbol("arrow.triangle.2.circlepath", scale: 0.85)
    }
  }

  private func symbol(_ name: String, scale: Double) -> some View {
    Image(systemName: name)
      .resizable()
      .scaledToFit()
      .fontWeight(.bold)
      .foregroundStyle(.white)
      .scaleEffect(scale)
      .accessibilityHidden(true)
  }
}

private struct TripText: View {
  let step: TripStep
  let distanceSize: Double

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let distance = step.distance {
        Text(distance)
          .font(.system(size: distanceSize, weight: .heavy))
          .monospacedDigit()
          .contentTransition(.numericText(countsDown: true))
      }
      Text(step.headline)
        .font(step.distance == nil ? .title3.bold() : .headline)
        .lineLimit(step.detail == nil || step.eta == nil ? 2 : 1)
        .minimumScaleFactor(0.75)
      if let detail = step.detail {
        Text(detail)
          .font(.subheadline)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
          .opacity(0.9)
      }
    }
    .foregroundStyle(.white)
    .accessibilityElement(children: .combine)
  }
}

private struct TripArrival: View {
  let step: TripStep

  var body: some View {
    if let eta = step.eta {
      ViewThatFits(in: .horizontal) {
        row(String(localized: "Arrivée \(eta)"))
        row(eta)
      }
      .font(.subheadline)
      .monospacedDigit()
      .lineLimit(1)
      .foregroundStyle(.white)
    }
  }

  private func row(_ eta: String) -> some View {
    HStack {
      Text(eta).fontWeight(.semibold)
      Spacer(minLength: 8)
      if let remaining = step.remaining {
        Text(remaining).opacity(0.8)
      }
    }
  }
}

/// Bannière de l'écran verrouillé.
private struct TripBanner: View {
  let step: TripStep

  /// Écran toujours allumé : il s'assombrit.
  @Environment(\.isLuminanceReduced) private var isDimmed

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        TripSign(step: step).frame(width: 58, height: 58)
        TripText(step: step, distanceSize: 32)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background {
        if !isDimmed {
          LinearGradient(
            colors: step.background, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
      }
      TripArrival(step: step)
        .padding(.horizontal, 16)
        .padding(.vertical, step.eta == nil ? 0 : 10)
    }
    .bannerText()
  }
}

/// Apple Watch et CarPlay : la flèche, la distance, la voie.
private struct TripTile: View {
  let step: TripStep

  var body: some View {
    HStack(spacing: 8) {
      TripSign(step: step).frame(width: 40, height: 40)
      VStack(alignment: .leading, spacing: 0) {
        if let distance = step.distance {
          Text(distance).font(.title3.bold()).monospacedDigit()
        }
        Text(step.headline)
          .font(step.distance == nil ? .headline : .subheadline)
          .lineLimit(step.distance == nil ? 2 : 1)
          .minimumScaleFactor(0.8)
      }
      .foregroundStyle(.white)
      Spacer(minLength: 0)
    }
    .padding(8)
    .bannerText()
  }
}
