import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../navigation/maneuver.dart';
import 'parked_curb.dart';

/// Le trajet en cours, tel qu'on le suit sans ouvrir l'app.
@immutable
class TripStatus {
  const TripStatus({
    required this.headline,
    this.maneuver,
    this.roundaboutExit,
    this.exitAngleDegrees,
    this.drivesOnLeft = false,
    this.distance,
    this.detail,
    this.eta,
    this.remaining,
    this.isDone = false,
    this.isLast = false,
  });

  /// La voie à prendre, ou le lieu où l'on arrive.
  final String headline;

  /// Absente quand il n'y a rien à faire : on cherche un nouvel itinéraire, ou
  /// l'on est garé.
  final ManeuverKind? maneuver;
  final int? roundaboutExit;
  final double? exitAngleDegrees;
  final bool drivesOnLeft;

  /// « 350 m », jusqu'à la manœuvre.
  final String? distance;

  /// Une ligne de plus : la rue où chercher, le signal perdu, quoi faire.
  final String? detail;

  /// « 18 h 42 », puis « 6 min · 2,4 km ».
  final String? eta;
  final String? remaining;

  /// Vrai quand il n'y a plus rien à suivre.
  final bool isDone;

  /// Dernier mot d'une app qui va s'endormir : il s'efface de lui-même.
  final bool isLast;

  Map<String, Object> toMap() => {
    'headline': headline,
    'maneuver': ?maneuver?.name,
    'exit': ?roundaboutExit,
    'exitAngle': ?exitAngleDegrees,
    'drivesOnLeft': drivesOnLeft,
    'distance': ?distance,
    'detail': ?detail,
    'eta': ?eta,
    'remaining': ?remaining,
    'isDone': isDone,
    'isLast': isLast,
  };
}

/// Fin du ticket, ou moment où la rue change de règle.
@immutable
class TicketStatus {
  const TicketStatus({
    required this.endsAt,
    required this.title,
    required this.over,
    this.note,
  });

  factory TicketStatus.of(
    DateTime endsAt, {
    StreetChange? change,
    String? note,
  }) {
    if (change == null) {
      return TicketStatus(
        endsAt: endsAt,
        title: capitalized(grammar.until(endsAt.toLocal(), endsAt.toLocal())),
        over: tr('Ticket terminé'),
        note: note,
      );
    }
    final (isBan, hour) = (change.isBan, change.localTime);
    return TicketStatus(
      endsAt: endsAt,
      title: tr(isBan ? 'Interdit {from}' : 'Payant {from}', {
        'from': grammar.from(hour, hour),
      }),
      over: tr(isBan ? 'Interdit {since}' : 'Payant {since}', {
        'since': grammar.since(hour, hour),
      }),
      note: note,
    );
  }

  final DateTime endsAt;

  /// « Jusqu’à 14 h 30 », puis, l'heure passée, « Ticket terminé ».
  final String title;
  final String over;

  /// Repère de la voiture (« Niveau -2, place 214 »).
  final String? note;

  Map<String, Object> toMap() => {
    'endsAt': endsAt.millisecondsSinceEpoch,
    'title': title,
    'over': over,
    'note': ?note,
  };
}

/// Ce que l'app montre quand on ne la regarde pas : écran verrouillé et Dynamic
/// Island des iPhone, et de là Apple Watch et CarPlay. Rien ne passe par un
/// serveur.
abstract interface class LiveStatus {
  /// [onAllowed] : voir [AndroidLiveStatus.onAllowed].
  factory LiveStatus.device({void Function()? onAllowed}) =>
      switch (defaultTargetPlatform) {
        _ when kIsWeb => const NoLiveStatus(),
        TargetPlatform.iOS => NativeLiveStatus(),
        TargetPlatform.android => AndroidLiveStatus(onAllowed: onAllowed),
        _ => const NoLiveStatus(),
      };

  /// Montre [status], ou retire le trajet s'il est `null`.
  void showTrip(TripStatus? status);

  /// Montre [status], ou retire le ticket s'il est `null`. Celui qu'on a retiré
  /// de l'écran n'y revient qu'avec une autre fin.
  void showTicket(TicketStatus? status);
}

class NoLiveStatus implements LiveStatus {
  const NoLiveStatus();

  @override
  void showTrip(TripStatus? status) {}

  @override
  void showTicket(TicketStatus? status) {}
}

/// Android montre lui-même la notification du trajet, tant que le GPS est lu ;
/// encore faut-il qu'on l'ait permise (`MainActivity.kt`).
class AndroidLiveStatus extends NoLiveStatus {
  AndroidLiveStatus({this.onAllowed});

  static const _channel = MethodChannel('parkradar/live');

  /// Appelé quand on vient de la permettre. Le GPS est déjà lu, et Android ne
  /// montrera jamais la notification d'une lecture commencée avant l'accord :
  /// il faut la recommencer.
  final void Function()? onAllowed;

  bool _hasAsked = false;

  @override
  void showTrip(TripStatus? status) {
    if (status == null || _hasAsked) return;
    _hasAsked = true;
    _channel.invokeMethod<bool>('allow').then((isNew) {
      if (isNew ?? false) onAllowed?.call();
    }, onError: (Object _) {});
  }
}

/// Activités en direct d'iOS (`ios/Runner/LiveStatus.swift`).
class NativeLiveStatus implements LiveStatus {
  static const _channel = MethodChannel('parkradar/live');

  /// Dernier trajet montré : l'écran ne se redessine que s'il change.
  Map<String, Object>? _trip;

  @override
  void showTrip(TripStatus? status) {
    final trip = status?.toMap();
    if (mapEquals(trip, _trip)) return;
    _trip = trip;
    _send('trip', trip);
  }

  @override
  void showTicket(TicketStatus? status) => _send('ticket', status?.toMap());

  Future<void> _send(String method, Map<String, Object>? arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Système sans activités en direct.
    } on PlatformException {
      // L'app marche sans.
    }
  }
}
