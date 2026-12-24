import '../services/route_progress_tracker.dart';

/// Avancée dans les rues d'un tour de recherche : laquelle vient ensuite, et
/// si l'on y roule déjà.
///
/// Tout se lit sur l'abscisse parcourue : croiser une rue du tour, ou en
/// longer une parallèle, n'est pas y chercher.
class TourProgress {
  /// [stretches] : portion de l'itinéraire dans chaque rue, dans l'ordre du
  /// tour ; `null` pour une rue où il ne passe pas. Celles d'avant [index]
  /// sont déjà faites.
  TourProgress(this._stretches, {this.index = 0});

  /// Aucun tour : rien à suivre.
  TourProgress.none() : this(const []);

  final List<RouteStretch?> _stretches;

  /// Rang de la rue où l'on cherche, ou vers laquelle on roule.
  int index;

  /// Vrai tant qu'on roule dans la rue [index].
  bool isSearching = false;

  /// Nombre de rues où l'on est déjà passé, celle en cours comprise.
  int get searched => isSearching ? index + 1 : index;

  bool get isEmpty => _stretches.isEmpty;

  /// Abscisse où commence la prochaine rue où chercher ; `null` s'il n'en
  /// reste pas.
  double? get nextMeters =>
      _stretches.skip(searched).nonNulls.firstOrNull?.fromMeters;

  /// Vrai si l'on roule dans une rue où chercher entre les abscisses [from] et
  /// [to]. Son milieu tranche : elle commence un peu avant le virage qui y mène.
  bool searchesWithin(double from, double to) => _stretches
      .skip(searched)
      .nonNulls
      .map((street) => (street.fromMeters + street.toMeters) / 2)
      .any((middle) => middle >= from && middle < to);

  /// Prend en compte l'abscisse [alongMeters] ; vrai si l'on vient d'entrer
  /// dans une rue du tour.
  bool advance(double alongMeters) {
    while (index < _stretches.length) {
      final stretch = _stretches[index];
      if (stretch != null && alongMeters <= stretch.toMeters) break;
      index++;
      isSearching = false;
    }
    if (isSearching || index >= _stretches.length) return false;
    return isSearching = alongMeters >= _stretches[index]!.fromMeters;
  }
}
