import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import 'parked_curb.dart';

/// Planifie les rappels de stationnement (notifications locales).
///
/// Deux rappels par ticket : un peu avant la fin (le temps de revenir à la
/// voiture ou de prolonger), puis à la fin. Un rappel « marché », indépendant
/// du ticket, prévient la veille d'un marché proche de la voiture. Les
/// notifications sont locales à l'appareil : aucun serveur n'est impliqué.
abstract interface class ParkingReminderScheduler {
  /// Avance du premier rappel. Une voiture à déplacer demande plus de temps
  /// qu'un ticket à prolonger.
  static Duration leadFor(StreetChange? change) =>
      Duration(minutes: change != null && change.isBan ? 30 : 10);

  /// Faux quand la plateforme ne sait pas notifier (web, ou plateforme pas
  /// encore câblée) : l'écran le dit au lieu de promettre un rappel.
  bool get isSupported;

  /// Programme les rappels pour un ticket finissant à [endsAt], ou pour une
  /// rue qui devient alors payante ou interdite ([change]). Retourne faux si
  /// l'utilisateur a refusé les notifications ou si la plateforme ne les gère
  /// pas.
  Future<bool> schedule({
    required DateTime endsAt,
    StreetChange? change,
    String? placeNote,
  });

  /// Retire les rappels du ticket (pas le rappel « marché »).
  Future<void> cancel();

  /// Programme le rappel « marché » à [at], en remplaçant le précédent.
  /// Retourne faux si l'utilisateur a refusé les notifications, si [at] est
  /// passé ou si la plateforme ne les gère pas.
  Future<bool> scheduleMarketAlert({
    required DateTime at,
    required String title,
    required String body,
  });

  Future<void> cancelMarketAlert();
}

/// Rappels via le canal natif `parkradar/reminders` (iOS :
/// UNUserNotificationCenter, voir ios/Runner/AppDelegate.swift).
class NativeParkingReminderScheduler implements ParkingReminderScheduler {
  NativeParkingReminderScheduler({
    MethodChannel? channel,
    DateTime Function()? clock,
    bool? supported,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _clock = clock ?? DateTime.now,
       _supported =
           supported ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  static const channelName = 'parkradar/reminders';
  static const soonId = 'parkradar.reminder.soon';
  static const endId = 'parkradar.reminder.end';
  static const marketId = 'parkradar.market.eve';

  final MethodChannel _channel;
  final DateTime Function() _clock;
  final bool _supported;

  @override
  bool get isSupported => _supported;

  @override
  Future<bool> schedule({
    required DateTime endsAt,
    StreetChange? change,
    String? placeNote,
  }) async {
    if (!_supported) return false;
    final now = _clock();
    if (!endsAt.isAfter(now)) return false;
    final suffix = placeNote == null || placeNote.isEmpty
        ? ''
        : tr(' Repère\u00A0: {note}.', {'note': placeNote});
    final lead = ParkingReminderScheduler.leadFor(change);
    final minutes = lead.inMinutes;
    final (:soon, :hint, :end, :state) = switch (change) {
      null => (
        soon: tr('Stationnement\u00A0: plus que {minutes}\u00A0min', {
          'minutes': minutes,
        }),
        hint: tr('Votre ticket se termine bientôt.'),
        end: tr('Stationnement terminé'),
        state: tr('L’heure de fin de votre ticket est atteinte.'),
      ),
      StreetChange(isBan: false) => (
        soon: tr('Stationnement payant dans {minutes}\u00A0min', {
          'minutes': minutes,
        }),
        hint: tr('Déplacez la voiture ou prenez un ticket.'),
        end: tr('Stationnement payant'),
        state: tr('La rue est de nouveau payante.'),
      ),
      StreetChange() => (
        soon: tr('Déplacez la voiture dans les {minutes}\u00A0min', {
          'minutes': minutes,
        }),
        hint: tr('Le stationnement va être interdit dans cette rue.'),
        end: tr('Stationnement interdit'),
        state: tr('Votre voiture n’a plus le droit de rester dans cette rue.'),
      ),
    };
    final soonAt = endsAt.subtract(lead);
    final items = <Map<String, Object>>[
      // Le rappel anticipé n'a de sens que s'il est encore dans le futur.
      if (soonAt.isAfter(now.add(const Duration(seconds: 5))))
        {
          'id': soonId,
          'title': soon,
          'body': '$hint$suffix',
          'at': soonAt.millisecondsSinceEpoch,
        },
      {
        'id': endId,
        'title': end,
        'body': '$state$suffix',
        'at': endsAt.millisecondsSinceEpoch,
      },
    ];
    try {
      final granted = await _channel.invokeMethod<bool>('schedule', {
        'items': items,
        'replace': const [soonId, endId],
      });
      return granted ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> cancel() => _cancel(const [soonId, endId]);

  @override
  Future<bool> scheduleMarketAlert({
    required DateTime at,
    required String title,
    required String body,
  }) async {
    if (!_supported) return false;
    if (!at.isAfter(_clock().add(const Duration(seconds: 5)))) return false;
    try {
      final granted = await _channel.invokeMethod<bool>('schedule', {
        'items': [
          {
            'id': marketId,
            'title': title,
            'body': body,
            'at': at.millisecondsSinceEpoch,
          },
        ],
        'replace': const [marketId],
      });
      return granted ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> cancelMarketAlert() => _cancel(const [marketId]);

  Future<void> _cancel(List<String> ids) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('cancel', {'ids': ids});
    } on PlatformException {
      // Rien à annuler côté système : sans conséquence.
    } on MissingPluginException {
      // Plateforme sans canal natif.
    }
  }
}

/// Plateformes sans notification locale câblée, et tests.
class NoopParkingReminderScheduler implements ParkingReminderScheduler {
  const NoopParkingReminderScheduler();

  @override
  bool get isSupported => false;

  @override
  Future<bool> schedule({
    required DateTime endsAt,
    StreetChange? change,
    String? placeNote,
  }) async => false;

  @override
  Future<void> cancel() async {}

  @override
  Future<bool> scheduleMarketAlert({
    required DateTime at,
    required String title,
    required String body,
  }) async => false;

  @override
  Future<void> cancelMarketAlert() async {}
}
