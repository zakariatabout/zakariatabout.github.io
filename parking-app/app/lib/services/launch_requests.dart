import '../l10n/l10n.dart';
import 'launch_requests_native.dart'
    if (dart.library.js_interop) 'launch_requests_web.dart'
    as device;

/// Ce qu'on demande sans passer par l'écran : un appui long sur l'icône de
/// l'app, ou une phrase à Siri.
enum LaunchRequest {
  car('figure.walk'),
  park('parkingsign.circle'),
  home('house'),
  work('briefcase'),
  around('location');

  const LaunchRequest(this.symbol);

  /// Dessin du raccourci, parmi ceux d'iOS.
  final String symbol;

  /// Son nom, sous l'icône de l'app.
  String get title => switch (this) {
    car => tr('Retrouver ma voiture'),
    park => tr('Je suis garé ici'),
    home => tr('Domicile'),
    work => tr('Travail'),
    around => tr('Autour de moi'),
  };

  static LaunchRequest? named(Object? name) => values.asNameMap()[name];
}

abstract interface class LaunchRequests {
  factory LaunchRequests.device() => device.createLaunchRequests();

  /// Les demandes, à commencer par celle qui a ouvert l'app.
  Stream<LaunchRequest> get asked;

  /// Raccourcis de l'icône, le plus utile d'abord. L'adresse d'un lieu n'y
  /// figure jamais : tout le monde peut les lire.
  Future<void> offer(List<LaunchRequest> shortcuts);
}

/// Aucune demande.
class NoLaunchRequests implements LaunchRequests {
  const NoLaunchRequests();

  @override
  Stream<LaunchRequest> get asked => const Stream.empty();

  @override
  Future<void> offer(List<LaunchRequest> shortcuts) async {}
}
