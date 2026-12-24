import ActivityKit
import SwiftUI
import WidgetKit

/// La fin du ticket, ou le moment où la rue change de règle : le compte à
/// rebours avance sans que l'app tourne.
struct TicketActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TicketAttributes.self) { context in
      ByScreen {
        TicketBanner(ticket: Ticket(context))
      } small: {
        TicketTile(ticket: Ticket(context))
      }
      .activityBackgroundTint(Palette.night)
      .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let ticket = Ticket(context)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          ParkSign().frame(width: 48, height: 48).padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 0) {
            TicketTitle(ticket: ticket)
            if !ticket.isOver {
              Countdown(ticket: ticket)
                .font(.title.bold())
                .foregroundStyle(ticket.tint)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 8) {
            TicketDetails(ticket: ticket)
            FindCarButton(isWide: true)
          }
          .padding(.top, 6)
          .padding(.horizontal, 8)
        }
      } compactLeading: {
        ParkSign().frame(width: 24, height: 24)
      } compactTrailing: {
        if ticket.isOver {
          Image(systemName: "exclamationmark.circle.fill").foregroundStyle(ticket.tint)
        } else {
          Countdown(ticket: ticket, alignment: .trailing)
            .font(.system(size: 14, weight: .bold))
            .frame(width: 56)
            .foregroundStyle(ticket.tint)
        }
      } minimal: {
        ParkSign().frame(width: 22, height: 22)
      }
      .keylineTint(ticket.tint)
    }
    .withSmallScreens()
  }
}

private struct Ticket {
  let state: TicketAttributes.ContentState

  /// L'heure est passée : iOS redessine de lui-même.
  let isOver: Bool

  init(_ context: ActivityViewContext<TicketAttributes>) {
    state = context.state
    isOver = context.isStale
  }

  var title: String { isOver ? state.over : state.title }
  var tint: Color { isOver ? Palette.alert : Palette.sky }
  var interval: ClosedRange<Date> { state.start...max(state.start, state.end) }
}

private struct Countdown: View {
  let ticket: Ticket
  var alignment = TextAlignment.leading

  var body: some View {
    Text(timerInterval: ticket.interval, countsDown: true)
      .monospacedDigit()
      .multilineTextAlignment(alignment)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
  }
}

private struct TicketTitle: View {
  let ticket: Ticket
  var font = Font.headline

  var body: some View {
    Text(ticket.title)
      .font(font)
      .foregroundStyle(ticket.isOver ? Palette.alert : .white)
      .lineLimit(ticket.isOver ? 2 : 1)
      .minimumScaleFactor(0.75)
  }
}

/// Repère de la voiture, puis le temps qui file.
private struct TicketDetails: View {
  let ticket: Ticket

  var body: some View {
    if let note = ticket.state.note {
      Text(note)
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.85))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    if !ticket.isOver {
      ProgressView(
        timerInterval: ticket.interval, countsDown: true,
        label: { EmptyView() }, currentValueLabel: { EmptyView() }
      )
      .tint(ticket.tint)
      .accessibilityHidden(true)
    }
  }
}

/// Avant iOS 17, toucher la bannière ouvre déjà l'app.
private struct FindCarButton: View {
  var isWide = false

  var body: some View {
    if #available(iOS 17.0, *) {
      Button(intent: FindMyCar()) {
        Label(isWide ? "Retrouver ma voiture" : "Retrouver", systemImage: "figure.walk")
          .font(.subheadline.weight(.semibold))
          .lineLimit(1)
          .frame(maxWidth: isWide ? .infinity : nil)
      }
      .tint(Palette.sky)
      .accessibilityLabel("Retrouver ma voiture")
    }
  }
}

/// Bannière de l'écran verrouillé.
private struct TicketBanner: View {
  let ticket: Ticket

  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 12) {
        ParkSign().frame(width: 48, height: 48)
        VStack(alignment: .leading, spacing: 0) {
          TicketTitle(ticket: ticket)
          if !ticket.isOver {
            Countdown(ticket: ticket)
              .font(.system(size: 30, weight: .bold))
              .foregroundStyle(.white)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        FindCarButton()
      }
      TicketDetails(ticket: ticket)
    }
    .padding(16)
    .bannerText()
  }
}

/// Apple Watch et CarPlay.
private struct TicketTile: View {
  let ticket: Ticket

  var body: some View {
    HStack(spacing: 8) {
      ParkSign().frame(width: 34, height: 34)
      VStack(alignment: .leading, spacing: 0) {
        if !ticket.isOver {
          Countdown(ticket: ticket).font(.title3.bold()).foregroundStyle(.white)
        }
        TicketTitle(ticket: ticket, font: .subheadline.weight(.semibold))
      }
      Spacer(minLength: 0)
    }
    .padding(8)
    .bannerText()
  }
}
