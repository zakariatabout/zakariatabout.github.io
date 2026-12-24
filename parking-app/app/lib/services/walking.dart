/// Durée de marche estimée, en secondes, pour une distance à vol d'oiseau :
/// 4,7 km/h, et un trajet réel plus long d'un tiers.
double walkSeconds(double crowMeters) => crowMeters * 4 / 3 / 78 * 60;

/// La même, en minutes entières.
int walkMinutes(double crowMeters) {
  final minutes = (walkSeconds(crowMeters) / 60).round();
  return minutes < 1 ? 1 : minutes;
}
