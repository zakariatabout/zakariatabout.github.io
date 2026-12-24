import SwiftUI

/// La flèche du bandeau de guidage, avec les cotes exactes de l'app
/// (`lib/navigation/maneuver_icon.dart`) : une même manœuvre se reconnaît
/// partout du premier coup d'œil. Tout est en fraction du côté de l'icône.
struct ManeuverArrow: View {
  let maneuver: String
  var exit: Int?
  var exitAngle: Double?
  var drivesOnLeft = false
  var color = Color.white

  private static let line = 0.13
  private static let ring = 0.10
  private static let headLength = 0.28

  /// Au-dessous, le rang de sortie ne se lirait pas dans l'anneau.
  private static let smallestForRank = 32.0

  /// Chaque figure est dessinée d'un seul côté ; l'autre est son miroir exact.
  private var isMirrored: Bool {
    switch maneuver {
    case "uTurn": return !drivesOnLeft
    case "roundabout": return drivesOnLeft
    case "slightLeft", "left", "sharpLeft", "forkLeft", "mergeLeft", "rampLeft", "arriveLeft":
      return true
    default: return false
    }
  }

  var body: some View {
    Canvas { context, size in
      let side = min(size.width, size.height)
      var figure = context
      figure.scaleBy(x: side, y: side)
      if isMirrored {
        figure.translateBy(x: 1, y: 0)
        figure.scaleBy(x: -1, y: 1)
      }
      draw(in: figure)
      if maneuver == "roundabout", let exit, side >= Self.smallestForRank {
        context.draw(
          Text("\(exit)").font(.system(size: side * 0.23, weight: .heavy)).foregroundColor(color),
          at: CGPoint(x: side / 2, y: side / 2))
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityHidden(true)
  }

  private func draw(in context: GraphicsContext) {
    switch maneuver {
    case "slightLeft", "slightRight":
      turn(context, corner: CGPoint(x: 0.34, y: 0.54), angle: 45, reach: 0.56)
    case "left", "right":
      turn(context, corner: CGPoint(x: 0.25, y: 0.37), angle: 90, reach: 0.62, radius: 0.2)
    case "sharpLeft", "sharpRight":
      turn(context, corner: CGPoint(x: 0.26, y: 0.17), angle: 135, reach: 0.76)
    case "rampLeft", "rampRight":
      // La voie principale continue, on la quitte en biais.
      ghost(context, from: CGPoint(x: 0.34, y: 0.9), to: CGPoint(x: 0.34, y: 0.12))
      turn(context, corner: CGPoint(x: 0.34, y: 0.7), angle: 45, reach: 0.64)
    case "forkLeft", "forkRight":
      let junction = CGPoint(x: 0.48, y: 0.66)
      ghost(context, from: junction, to: move(junction, 180 - 34, -0.54))
      turn(context, corner: junction, angle: 34, reach: 0.66)
    case "mergeLeft", "mergeRight":
      let tip = CGPoint(x: 0.56, y: 0.07)
      let neck = CGPoint(x: tip.x, y: tip.y + Self.headLength * 0.6)
      ghost(context, from: CGPoint(x: tip.x, y: 0.9), to: neck)
      var path = Path()
      path.move(to: CGPoint(x: 0.22, y: 0.9))
      path.addCurve(
        to: CGPoint(x: tip.x, y: 0.44),
        control1: CGPoint(x: 0.22, y: 0.66),
        control2: CGPoint(x: tip.x, y: 0.72))
      path.addLine(to: neck)
      stroke(context, path)
      head(context, tip: tip, angle: 0)
    case "uTurn":
      let tip = CGPoint(x: 0.7, y: 0.8)
      var path = Path()
      path.move(to: CGPoint(x: 0.3, y: 0.9))
      path.addLine(to: CGPoint(x: 0.3, y: 0.35))
      path.addArc(
        center: CGPoint(x: 0.5, y: 0.35), radius: 0.2,
        startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
      path.addLine(to: CGPoint(x: tip.x, y: tip.y - Self.headLength * 0.6))
      stroke(context, path)
      head(context, tip: tip, angle: 180)
    case "roundabout":
      roundabout(context)
    case "arrive":
      pin(context, x: 0.5)
    case "arriveLeft", "arriveRight":
      // La rue, et la destination du côté où elle se trouve.
      ghost(context, from: CGPoint(x: 0.2, y: 0.9), to: CGPoint(x: 0.2, y: 0.12))
      pin(context, x: 0.63)
    default:
      let tip = CGPoint(x: 0.5, y: 0.07)
      var path = Path()
      path.move(to: CGPoint(x: 0.5, y: 0.9))
      path.addLine(to: CGPoint(x: 0.5, y: tip.y + Self.headLength * 0.6))
      stroke(context, path)
      head(context, tip: tip, angle: 0)
    }
  }

  /// [distance] plus loin que [point], à [angle] degrés de « tout droit », vers
  /// la droite.
  private func move(_ point: CGPoint, _ angle: Double, _ distance: Double) -> CGPoint {
    let radians = angle * .pi / 180
    return CGPoint(x: point.x + sin(radians) * distance, y: point.y - cos(radians) * distance)
  }

  private func stroke(
    _ context: GraphicsContext, _ path: Path, width: Double = line, isGhost: Bool = false
  ) {
    context.stroke(
      path,
      with: .color(isGhost ? color.opacity(0.38) : color),
      style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
  }

  private func ghost(_ context: GraphicsContext, from start: CGPoint, to end: CGPoint) {
    stroke(context, segment(start, end), isGhost: true)
  }

  private func segment(_ start: CGPoint, _ end: CGPoint) -> Path {
    var path = Path()
    path.move(to: start)
    path.addLine(to: end)
    return path
  }

  /// Tige montante, coude arrondi en [corner], puis branche à [angle] degrés
  /// longue de [reach], pointe comprise.
  private func turn(
    _ context: GraphicsContext, corner: CGPoint, angle: Double, reach: Double,
    radius: Double = 0.15
  ) {
    var path = Path()
    path.move(to: CGPoint(x: corner.x, y: 0.9))
    path.addLine(to: CGPoint(x: corner.x, y: corner.y + radius))
    path.addQuadCurve(to: move(corner, angle, radius), control: corner)
    path.addLine(to: move(corner, angle, reach - Self.headLength * 0.6))
    stroke(context, path)
    head(context, tip: move(corner, angle, reach), angle: angle)
  }

  /// Pointe pleine aux angles adoucis, sommet en [tip].
  private func head(
    _ context: GraphicsContext, tip: CGPoint, angle: Double,
    length: Double = headLength, halfWidth: Double = 0.185
  ) {
    let rounding = 0.05
    let base = move(tip, angle, -(length - rounding / 2))
    var path = Path()
    path.addLines([
      move(tip, angle, -rounding),
      move(base, angle + 90, halfWidth - rounding / 2),
      move(base, angle + 90, -(halfWidth - rounding / 2)),
    ])
    path.closeSubpath()
    context.fill(path, with: .color(color))
    stroke(context, path, width: rounding)
  }

  /// Anneau dont seul l'arc parcouru est plein, de l'entrée à la sortie.
  private func roundabout(_ context: GraphicsContext) {
    let center = CGPoint(x: 0.5, y: 0.5)
    let radius = 0.19
    let circle = Path(
      ellipseIn: CGRect(
        x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    stroke(
      context, segment(CGPoint(x: 0.5, y: 0.93), CGPoint(x: 0.5, y: 0.69)), width: Self.ring)
    guard let exitAngle else {
      stroke(context, circle, width: Self.ring)
      return
    }
    var angle = drivesOnLeft ? -exitAngle : exitAngle
    // Presque revenu sur ses pas : la sortie se dessine à côté de l'entrée.
    if abs(angle) > 135 { angle = exit == 1 ? 135 : -135 }
    stroke(context, circle, width: Self.ring, isGhost: true)
    var arc = Path()
    arc.addArc(
      center: center, radius: radius,
      startAngle: .degrees(90), endAngle: .degrees(angle - 90), clockwise: true)
    stroke(context, arc, width: Self.ring)
    let length = 0.2
    let tip = move(center, angle, 0.48)
    stroke(
      context, segment(move(center, angle, radius), move(tip, angle, -length * 0.6)),
      width: Self.ring)
    head(context, tip: tip, angle: angle, length: length, halfWidth: 0.145)
  }

  /// Épingle de destination, percée d'un point.
  private func pin(_ context: GraphicsContext, x: Double) {
    let center = CGPoint(x: x, y: 0.38)
    let radius = 0.26
    let tip = CGPoint(x: x, y: 0.92)
    let hole = radius * 0.42
    var path = Path()
    path.move(to: tip)
    path.addQuadCurve(
      to: CGPoint(x: center.x - radius, y: center.y),
      control: CGPoint(x: center.x - radius * 1.15, y: center.y + radius * 1.05))
    path.addArc(
      center: center, radius: radius,
      startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
    path.addQuadCurve(
      to: tip, control: CGPoint(x: center.x + radius * 1.15, y: center.y + radius * 1.05))
    path.closeSubpath()
    path.addEllipse(
      in: CGRect(x: center.x - hole, y: center.y - hole, width: hole * 2, height: hole * 2))
    context.fill(path, with: .color(color), style: FillStyle(eoFill: true))
  }
}
