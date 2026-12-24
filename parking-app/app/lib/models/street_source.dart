import '../l10n/l10n.dart';

/// Ce qu'une ville ne publie pas de ses trottoirs, et que seuls les panneaux
/// disent.
enum StreetSourceGap {
  paidHours,
  prices,
  cleaning,
  bans,
  holidays;

  String get label => switch (this) {
    paidHours => tr('les heures payantes'),
    prices => tr('les tarifs'),
    cleaning => tr('les jours de nettoyage'),
    bans => tr('les interdictions'),
    holidays => tr('les exceptions des jours fériés'),
  };
}

/// Ville qui publie les règles de ses trottoirs.
class StreetSource {
  const StreetSource({
    required this.id,
    required this.city,
    required this.publisher,
    required this.url,
    required this.license,
    this.notice,
    this.isComplete = false,
    this.gaps = const {},
  });

  /// Court et stable : il commence l'identifiant de chaque emplacement.
  final String id;

  /// « San Francisco », dans la langue de la ville.
  final String city;

  /// Service qui publie : « SFMTA ».
  final String publisher;

  /// Page des données.
  final String url;

  /// Nom de la licence : « CC BY 4.0 », « PDDL ».
  final String license;

  /// Mention que la licence demande de montrer, mot pour mot.
  final String? notice;

  /// Vrai si la ville décrit tous ses trottoirs, interdits compris : les
  /// relevés de contributeurs n'ont alors rien à y ajouter.
  final bool isComplete;

  final Set<StreetSourceGap> gaps;
}

/// « SFMTA », « Camden et TfL ».
String publishersOf(Iterable<StreetSource> sources) =>
    grammar.join([for (final source in sources) source.publisher]);
