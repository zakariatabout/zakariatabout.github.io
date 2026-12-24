import 'l10n.dart';

/// Noms que l'app donne elle-même à un lieu ou à une rue.
///
/// L'état et le disque les gardent en français : on les y reconnaît quelle que
/// soit la langue. L'écran et la voix les disent par [shownName].
abstract final class OwnNames {
  static const unnamedStreet = 'Rue sans nom';
  static const destination = 'Destination';
  static const mapPoint = 'Point sur la carte';
  static const aroundMe = 'Autour de moi';
  static const savedPoint = 'Point enregistré';
  static const sharedCar = 'Voiture garée ici';
  static const myCar = 'Ma voiture';
  static const home = 'Domicile';
  static const work = 'Travail';
}

/// [name] dans la langue en cours si c'est un nom donné par l'app ; un vrai nom
/// ne change pas.
String shownName(String name) => switch (name) {
  OwnNames.unnamedStreet => tr('Rue sans nom'),
  OwnNames.destination => tr('Destination'),
  OwnNames.mapPoint => tr('Point sur la carte'),
  OwnNames.aroundMe => tr('Autour de moi'),
  OwnNames.savedPoint => tr('Point enregistré'),
  OwnNames.sharedCar => tr('Voiture garée ici'),
  OwnNames.myCar => tr('Ma voiture'),
  OwnNames.home => tr('Domicile'),
  OwnNames.work => tr('Travail'),
  _ => name,
};

/// Trottoir d'une rue, « Côté nord », tel qu'on le lit après le nom de la rue.
String shownSide(String side) => switch (side) {
  'Côté nord' => tr('côté nord'),
  'Côté nord-est' => tr('côté nord-est'),
  'Côté est' => tr('côté est'),
  'Côté sud-est' => tr('côté sud-est'),
  'Côté sud' => tr('côté sud'),
  'Côté sud-ouest' => tr('côté sud-ouest'),
  'Côté ouest' => tr('côté ouest'),
  'Côté nord-ouest' => tr('côté nord-ouest'),
  _ => side,
};
