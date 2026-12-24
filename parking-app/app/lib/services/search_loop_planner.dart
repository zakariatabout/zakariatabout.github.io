import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../models/driving_times.dart';
import '../models/street_segment.dart';
import 'street_portions.dart';
import 'walking.dart';

/// Difficulté de recherche communiquée à l'utilisateur.
///
/// Décision de l'étude design : le produit ne montre jamais de pourcentage
/// (invérifiable pour l'utilisateur), il parle en temps de recherche estimé,
/// la seule unité qu'un conducteur peut confronter à son vécu.
enum SearchDifficulty {
  easy,
  moderate,
  hard,
  veryHard;

  String get label => switch (this) {
    easy => tr('Facile'),
    moderate => tr('Moyen'),
    hard => tr('Difficile'),
    veryHard => tr('Très difficile'),
  };

  String get expectedTimeLabel => switch (this) {
    easy => tr('Moins de 5\u00A0min'),
    moderate => tr('5 à 10\u00A0min'),
    hard => tr('10 à 20\u00A0min'),
    veryHard => tr('Plus de 20\u00A0min'),
  };

  static SearchDifficulty fromMinutes(double minutes) {
    if (minutes < 5) return easy;
    if (minutes < 10) return moderate;
    if (minutes < 20) return hard;
    return veryHard;
  }
}

class SearchLoop {
  SearchLoop({
    required this.orderedSegments,
    required this.cumulativeProbability,
    this.contenders = const [],
    this.tourDuration,
    this.searchMinutes,
    this.isCalibrated = false,
    this.isEstimated = true,
    this.isExploration = false,
  });

  /// Tronçons à parcourir, dans l'ordre conseillé.
  final List<ScoredSegment> orderedSegments;

  /// Rues entre lesquelles le tour a été choisi. Avec les temps de conduite
  /// de l'une à l'autre, le tour se recalcule plus court.
  final List<LatLng> contenders;

  /// Durée du tour complet, au départ de la destination et retour ; null tant
  /// que les temps de conduite sont inconnus.
  final Duration? tourDuration;

  /// Durée moyenne de recherche, en minutes. Null sans modèle de
  /// disponibilité, ou sans temps de conduite : une distance à vol d'oiseau
  /// ignore les sens uniques.
  final double? searchMinutes;

  /// Estimation prudente du succès de la stratégie.
  ///
  /// Les rues proches ne sont pas considérées comme indépendantes : la
  /// contribution des rues supplémentaires est décotée selon leur proximité.
  /// Tant qu'aucun modèle terrain n'est chargé, [isCalibrated] reste faux et
  /// l'UI ne doit pas afficher cette valeur comme un pourcentage certain.
  final double cumulativeProbability;
  final bool isCalibrated;

  /// Faux pour un tour construit sur les seules règles de rue, sans modèle de
  /// disponibilité : ni durée ni difficulté ne peuvent alors être annoncées.
  final bool isEstimated;

  /// Vrai quand la règle de ces rues n'est pas publiée, ou l'est trop peu :
  /// on va y lire les panneaux, sans savoir si l'on peut s'y garer.
  final bool isExploration;

  /// Places où le stationnement est permis le long du tour, libres ou non.
  int get places =>
      orderedSegments.fold(0, (total, segment) => total + segment.capacity);

  /// Difficulté tirée de la durée moyenne ; null sans estimation.
  SearchDifficulty? get difficulty => switch (searchMinutes) {
    final minutes? => SearchDifficulty.fromMinutes(minutes),
    null => null,
  };
}

/// Portion de rue où le stationnement est permis à l'arrivée, ou dont la
/// règle reste à lire sur place.
class LoopCandidate {
  const LoopCandidate({
    required this.segment,
    required this.places,
    this.occupiedPlaces = 0,
    this.vacantPlaces = 0,
  }) : hasRules = true;

  /// Rue sans règle publiée. [room] est le nombre de voitures qui tiendraient
  /// le long de ses trottoirs : il sert à comparer les rues, et ne s'affiche
  /// jamais.
  const LoopCandidate.unknown({required this.segment, required int room})
    : places = room,
      occupiedPlaces = 0,
      vacantPlaces = 0,
      hasRules = false;

  final StreetSegment segment;

  /// Places permises, libres ou non.
  final int places;

  /// Parmi elles, places que des capteurs disent occupées ou libres.
  final int occupiedPlaces;
  final int vacantPlaces;

  /// Faux si personne n'a publié la règle de cette rue.
  final bool hasRules;

  /// Places qu'aucun capteur ne dit occupées.
  int get openPlaces => places - occupiedPlaces;
}

/// Rue en lice pour le tour.
class _Stop {
  _Stop(this.segment, {required this.chance, required LatLng destination})
    : point = segment.segment.midpoint,
      walk = walkSeconds(segment.segment.distanceTo(destination));

  final ScoredSegment segment;
  final LatLng point;

  /// Chance supposée d'y trouver une place, prise isolément.
  final double chance;

  /// Marche jusqu'à la destination, en secondes.
  final double walk;
}

/// Début d'un tour : les rues déjà parcourues et ce qu'elles ont coûté.
class _Tour {
  const _Tour._({
    required this.stops,
    required this.elapsed,
    required this.missed,
    required this.driving,
    required this.walking,
  });

  const _Tour.start()
    : stops = const [],
      elapsed = 0,
      missed = 1,
      driving = 0,
      walking = 0;

  final List<_Stop> stops;

  /// Conduite depuis la destination jusqu'à la dernière rue, en secondes.
  final double elapsed;

  /// Probabilité de n'avoir encore rien trouvé.
  final double missed;

  /// Conduite et marche des issues heureuses, pondérées par leur probabilité.
  final double driving;
  final double walking;

  _Tour extendedTo(
    _Stop stop, {
    required double chance,
    required double seconds,
  }) {
    final arrival = elapsed + seconds;
    final parkedHere = missed * chance;
    return _Tour._(
      stops: [...stops, stop],
      elapsed: arrival,
      missed: missed * (1 - chance),
      driving: driving + parkedHere * arrival,
      walking: walking + parkedHere * stop.walk,
    );
  }

  /// Durée espérée pour qui recommence le tour jusqu'à trouver ; [found] est
  /// la part des issues heureuses du premier. Sans ces tours en plus, un
  /// quartier saturé paraîtrait aussi facile qu'un autre.
  double untilParked(double found, LatLng destination, DrivingTimes times) {
    final first = stops.first.point;
    // D'un passage au suivant dans la même rue : au moins le tour du pâté de
    // maisons. Le tour suivant part de la dernière rue, plus de la
    // destination.
    final lap = math.max(
      elapsed +
          times.seconds(stops.last.point, first) -
          times.seconds(destination, first),
      120.0,
    );
    final nextMissed = math.pow(missed, _renewal(lap));
    return found / (1 - missed) + missed * lap / (1 - nextMissed);
  }

  /// Ce qu'une rue vue pleine a retrouvé de ses chances après [seconds] : elle
  /// l'est encore, le plus souvent, quelques minutes plus tard. Quatre minutes
  /// est l'ordre de grandeur pour quinze places où l'on reste deux heures.
  static double _renewal(double seconds) => 1 - math.exp(-seconds / 240);
}

/// Construit la boucle de recherche : la séquence de rues qui maximise les
/// chances de se garer sans s'éloigner de la destination.
class SearchLoopPlanner {
  const SearchLoopPlanner({
    this.targetProbability = 0.90,
    this.maxSegments = 6,
    this.maxWalkMeters = 500,
  });

  /// On ajoute des rues à la boucle jusqu'à atteindre cette probabilité cumulée.
  final double targetProbability;
  final int maxSegments;

  /// Distance de marche maximale acceptée entre la place et la destination.
  final double maxWalkMeters;

  static const Distance _distance = Distance();

  /// Score d'attractivité d'un tronçon : probabilité de place pondérée par la
  /// proximité de la destination (une place à 400 m vaut moins qu'à 100 m).
  double attractiveness(ScoredSegment s, LatLng destination) {
    final walk = s.segment.distanceTo(destination);
    if (walk > maxWalkMeters) return 0;
    // Pénalité de marche douce : 1.0 à 0 m, ~0.5 à maxWalk.
    final walkFactor = 1.0 / (1.0 + walk / maxWalkMeters);
    return s.probabilityFree * walkFactor;
  }

  /// Part retenue des chances du modèle, que rien n'a encore étalonné. Prises
  /// telles quelles, elles donnent 2 à 3 min de recherche là où l'étude
  /// SARECO de 2005, citée de seconde main, rapporte 8 à 10 min en moyenne
  /// (Saint-Germain et Commerce). Réduites ainsi, elles s'en approchent.
  static const double _caution = 0.4;

  /// Tour parmi [scored], avec une estimation des chances. [times] donne les
  /// temps de conduite entre les [SearchLoop.contenders] du tour précédent, et
  /// [current] est celui que l'utilisateur a sous les yeux.
  SearchLoop plan(
    List<ScoredSegment> scored,
    LatLng destination, {
    DrivingTimes? times,
    SearchLoop? current,
  }) => _tourOf(
    [
      for (final segment in streetPortions(scored))
        if (segment.probabilityFree > 0.01)
          (
            stop: _Stop(
              segment,
              chance: segment.probabilityFree * _caution,
              destination: destination,
            ),
            appeal: attractiveness(segment, destination),
          ),
    ],
    destination,
    times: times,
    current: current,
    isEstimated: true,
  );

  /// Au-delà, une portion de rue plus longue n'attire pas davantage : mieux
  /// vaut une autre rue, plus proche.
  static const int _usefulPlaces = 15;

  /// Tour des rues où le stationnement est permis, sans modèle de
  /// disponibilité : d'abord les places que des capteurs disent libres, puis
  /// les rangées les plus fournies à courte distance de marche.
  ///
  /// L'ordre est une commodité de conduite, pas une probabilité : le résultat
  /// n'en porte aucune.
  SearchLoop? planByPlaces(
    List<LoopCandidate> candidates,
    LatLng destination, {
    DrivingTimes? times,
    SearchLoop? current,
    bool isExploration = false,
  }) {
    double appeal(LoopCandidate candidate) {
      final walk = candidate.segment.distanceTo(destination);
      if (walk > maxWalkMeters) return 0;
      final proximity = 1 + math.pow(walk / 200, 2);
      return (math.min(candidate.openPlaces, _usefulPlaces) *
                  (candidate.hasRules ? 1 : _unknownShare) +
              (candidate.vacantPlaces > 0 ? _usefulPlaces : 0)) /
          proximity;
    }

    final loop = _tourOf(
      [
        for (final candidate in candidates)
          if (candidate.openPlaces > 0)
            (
              stop: _Stop(
                ScoredSegment(
                  segment: candidate.segment,
                  capacity: candidate.hasRules ? candidate.places : 0,
                  occupancy: 0,
                  probabilityFree: 0,
                ),
                chance: _evenChance(candidate),
                destination: destination,
              ),
              appeal: appeal(candidate),
            ),
      ],
      destination,
      times: times,
      current: current,
      isEstimated: false,
      isExploration: isExploration,
    );
    return loop.orderedSegments.isEmpty ? null : loop;
  }

  /// Une rue où l'on sait pouvoir se garer passe avant deux rues inconnues.
  static const _unknownShare = 0.5;

  /// Sans modèle, chaque place permise se voit accorder la même petite chance
  /// d'être libre. Cela ne sert qu'à départager les rues : rien n'en est
  /// affiché.
  static double _evenChance(LoopCandidate candidate) =>
      candidate.vacantPlaces > 0
      ? 0.9
      : 1 -
            math
                .pow(
                  1 - 0.03 * (candidate.hasRules ? 1 : _unknownShare),
                  math.min(candidate.openPlaces, _usefulPlaces),
                )
                .toDouble();

  /// Rues comparées une à une avant de retenir les meilleures.
  static const int _maxContenders = 16;

  SearchLoop _tourOf(
    List<({_Stop stop, double appeal})> candidates,
    LatLng destination, {
    required DrivingTimes? times,
    required SearchLoop? current,
    required bool isEstimated,
    bool isExploration = false,
  }) {
    final ranked =
        candidates.where((candidate) => candidate.appeal > 0).toList()
          ..sort((a, b) => b.appeal.compareTo(a.appeal));
    final stops = [
      for (final candidate in ranked.take(_maxContenders)) candidate.stop,
    ];
    final contenders = [for (final stop in stops) stop.point];
    // Sans modèle, rien ne dit qu'une rue suffit.
    final enough = isEstimated ? targetProbability : double.infinity;
    final tour = times != null && times.covers([destination, ...contenders])
        ? _quickestTour(
            stops,
            destination,
            times,
            enough: enough,
            current: current,
          )
        : null;
    if (tour == null) {
      final (selected, missed) = _mostAppealing(stops, enough: enough);
      return SearchLoop(
        orderedSegments: [
          for (final stop in _nearestNeighborOrder(selected, destination))
            stop.segment,
        ],
        cumulativeProbability: isEstimated ? 1 - missed : 0,
        contenders: contenders,
        isEstimated: isEstimated,
        isExploration: isExploration,
      );
    }
    final way = tour.stops.last.point;
    return SearchLoop(
      orderedSegments: [for (final stop in tour.stops) stop.segment],
      cumulativeProbability: isEstimated ? 1 - tour.missed : 0,
      contenders: contenders,
      isEstimated: isEstimated,
      isExploration: isExploration,
      tourDuration: Duration(
        seconds: (tour.elapsed + times!.seconds(way, destination)).round(),
      ),
      searchMinutes: isEstimated
          ? tour.untilParked(tour.driving, destination, times) / 60
          : null,
    );
  }

  /// Rues les plus attirantes, jusqu'à la probabilité [enough], et celle de
  /// n'y rien trouver.
  (List<_Stop>, double) _mostAppealing(
    List<_Stop> stops, {
    required double enough,
  }) {
    final selected = <_Stop>[];
    var missed = 1.0;
    for (final stop in stops) {
      if (selected.length >= maxSegments) break;
      missed *= 1 - _chanceAfter(stop, selected);
      selected.add(stop);
      if (1 - missed >= enough) break;
    }
    return (selected, missed);
  }

  /// Tours partiels gardés à chaque étape de la recherche.
  static const int _beamWidth = 120;

  /// Rues et ordre qui font gagner le plus de temps, conduite et marche
  /// jusqu'à la destination comprises ; null si aucune route ne les relie.
  /// Le tour s'arrête dès que la probabilité [enough] est atteinte.
  _Tour? _quickestTour(
    List<_Stop> stops,
    LatLng destination,
    DrivingTimes times, {
    required double enough,
    required SearchLoop? current,
  }) {
    _Tour extend(_Tour tour, _Stop stop) => tour.extendedTo(
      stop,
      chance: _chanceAfter(stop, tour.stops),
      seconds: times.seconds(
        tour.stops.lastOrNull?.point ?? destination,
        stop.point,
      ),
    );
    double cost(_Tour tour) =>
        tour.untilParked(tour.driving + tour.walking, destination, times);
    final finished = <_Tour>[];
    var partial = [const _Tour.start()];
    while (partial.isNotEmpty) {
      final next = <({_Tour tour, double cost})>[];
      for (final tour in partial) {
        var isExtended = false;
        if (tour.stops.length < maxSegments && 1 - tour.missed < enough) {
          for (final stop in stops) {
            if (tour.stops.contains(stop)) continue;
            final longer = extend(tour, stop);
            final longerCost = cost(longer);
            if (!longerCost.isFinite) continue;
            next.add((tour: longer, cost: longerCost));
            isExtended = true;
          }
        }
        if (!isExtended && tour.stops.isNotEmpty) finished.add(tour);
      }
      next.sort((a, b) => a.cost.compareTo(b.cost));
      partial = [for (final entry in next.take(_beamWidth)) entry.tour];
    }
    if (finished.isEmpty) return null;
    final best = finished.reduce((a, b) => cost(b) < cost(a) ? b : a);
    final kept = _currentStops(
      current,
      stops,
    ).fold(const _Tour.start(), extend);
    return kept.stops.isNotEmpty && cost(kept) < cost(best) * _worthChanging
        ? kept
        : best;
  }

  /// Un tour déjà affiché ne change que pour gagner au moins 15 % : sinon, il
  /// se réécrirait sous les yeux à chaque heure qui sonne.
  static const double _worthChanging = 1.15;

  /// Étapes du tour [current] parmi [stops] ; aucune s'il en manque une.
  static List<_Stop> _currentStops(SearchLoop? current, List<_Stop> stops) {
    if (current?.tourDuration == null) return const [];
    final byPoint = {for (final stop in stops) stop.point: stop};
    final steps = [
      for (final scored in current!.orderedSegments)
        ?byPoint[scored.segment.midpoint],
    ];
    return steps.length == current.orderedSegments.length ? steps : const [];
  }

  /// Chance de trouver une place dans la rue [stop] quand on n'en a pas
  /// trouvé dans les rues [visited].
  double _chanceAfter(_Stop stop, List<_Stop> visited) {
    if (visited.isEmpty) return math.min(stop.chance, 0.95);
    final nearest = visited
        .map((other) => _distance(stop.point, other.point))
        .reduce(math.min);
    return math.min(stop.chance * correlationDiscount(nearest), 0.95);
  }

  /// Plus proche voisin depuis la destination, pour limiter les zigzags :
  /// faute de temps de conduite, seulement.
  List<_Stop> _nearestNeighborOrder(List<_Stop> stops, LatLng start) {
    final remaining = [...stops];
    final ordered = <_Stop>[];
    var current = start;
    while (remaining.isNotEmpty) {
      var bestIdx = 0;
      var bestDist = double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final d = _distance(remaining[i].point, current);
        // Les rues les plus prometteuses sont légèrement favorisées pour
        // être visitées en premier.
        final adjusted = d / (0.5 + remaining[i].chance);
        if (adjusted < bestDist) {
          bestDist = adjusted;
          bestIdx = i;
        }
      }
      final next = remaining.removeAt(bestIdx);
      ordered.add(next);
      current = next.point;
    }
    return ordered;
  }
}
