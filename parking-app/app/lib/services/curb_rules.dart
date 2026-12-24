import '../l10n/l10n.dart';
import 'weekly_schedule.dart';

/// Une clause conditionnelle d'OpenStreetMap : « valeur @ (condition) ».
class ConditionalClause {
  const ConditionalClause({
    required this.value,
    required this.rawCondition,
    this.schedule,
  });

  final String value;
  final String rawCondition;

  /// Horaires de la condition, ou null si elle sort de ce que l'app comprend
  /// (durée de séjour, mois, commentaire…).
  final WeeklySchedule? schedule;

  /// Découpe « no @ (Mo-Sa 20:00-24:00; Su); yes @ (…) » en clauses. Une
  /// valeur illisible rend une liste vide.
  static List<ConditionalClause> parseAll(String? raw) {
    if (raw == null) return const [];
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < raw.length; i++) {
      switch (raw[i]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ';' when depth <= 0:
          parts.add(raw.substring(start, i));
          start = i + 1;
      }
    }
    parts.add(raw.substring(start));
    // Sans parenthèses, « no @ Mo-Fr 08:00-18:00; Sa 08:00-12:00 » : la
    // suite sans « @ » prolonge la condition précédente.
    final merged = <String>[];
    for (final part in parts) {
      if (part.trim().isEmpty) continue;
      if (!part.contains('@') && merged.isNotEmpty) {
        merged[merged.length - 1] = '${merged.last};$part';
      } else {
        merged.add(part);
      }
    }
    final clauses = <ConditionalClause>[];
    for (final part in merged) {
      final at = part.indexOf('@');
      if (at <= 0) return const [];
      final value = part.substring(0, at).trim();
      var condition = part.substring(at + 1).trim();
      if (condition.startsWith('(') && condition.endsWith(')')) {
        condition = condition.substring(1, condition.length - 1).trim();
      }
      if (value.isEmpty || condition.isEmpty) return const [];
      clauses.add(
        ConditionalClause(
          value: value,
          rawCondition: condition,
          schedule: WeeklySchedule.tryParse(condition),
        ),
      );
    }
    return clauses;
  }
}

/// Une valeur qui peut changer selon l'heure (base + clauses).
class TimedValue {
  const TimedValue({this.base, this.clauses = const []});

  factory TimedValue.parse(String? base, String? conditional) =>
      TimedValue(base: base, clauses: ConditionalClause.parseAll(conditional));

  /// Jamais d'exception : une donnée malformée donne une valeur vide.
  factory TimedValue.fromJson(Object? raw) {
    if (raw is! Map) return const TimedValue();
    final base = raw['base'];
    final clauses = raw['clauses'];
    return TimedValue(
      base: base is String ? base : null,
      clauses: [
        if (clauses is List)
          for (final clause in clauses)
            if (clause case [final String value, final String condition])
              ConditionalClause(
                value: value,
                rawCondition: condition,
                schedule: WeeklySchedule.tryParse(condition),
              ),
      ],
    );
  }

  final String? base;
  final List<ConditionalClause> clauses;

  Map<String, dynamic> toJson() => {
    'base': ?base,
    if (clauses.isNotEmpty)
      'clauses': [
        for (final clause in clauses) [clause.value, clause.rawCondition],
      ],
  };

  bool get isEmpty => base == null && clauses.isEmpty;

  /// Vrai si une clause existe mais n'a pas pu être comprise.
  bool get hasOpaqueClause => clauses.any((clause) => clause.schedule == null);

  bool get mentionsHolidays =>
      clauses.any((clause) => clause.schedule?.mentionsHolidays ?? false);

  /// Valeur en vigueur à l'heure murale [wall] : la dernière clause qui
  /// s'applique l'emporte, sinon la valeur de base.
  String? at(DateTime wall) {
    var value = base;
    for (final clause in clauses) {
      if (clause.schedule?.isActiveAt(wall) ?? false) value = clause.value;
    }
    return value;
  }

  /// Prochain instant où [at] change de valeur, ou null.
  DateTime? nextChange(DateTime wall) {
    final current = at(wall);
    var cursor = wall;
    for (var guard = 0; guard < 64; guard++) {
      DateTime? next;
      for (final clause in clauses) {
        final change = clause.schedule?.nextChange(cursor);
        if (change != null && (next == null || change.isBefore(next))) {
          next = change;
        }
      }
      if (next == null) return null;
      if (at(next) != current) return next;
      cursor = next;
    }
    return null;
  }
}

/// Ce que la rue permet à un automobiliste de passage, à un instant donné.
enum CurbPermission {
  /// Stationnement permis sans payer.
  free,

  /// Stationnement permis, payant.
  paid,

  /// Stationnement permis ; la source ne dit pas s'il est payant.
  allowed,

  /// Permis seulement pendant une recharge.
  chargingOnly,

  /// Livraison seulement.
  loadingOnly,

  /// Stationnement interdit.
  forbidden,

  /// Réservé (résidents, clients, titulaires d'une carte…).
  reserved,
}

/// Réponse des règles d'un côté de rue à un instant donné.
class CurbAnswer {
  const CurbAnswer({
    required this.permission,
    this.reservedFor,
    this.until,
    this.next,
    this.maxStay,
    this.isCertain = true,
  });

  final CurbPermission permission;

  /// « résidents », « clients »… quand [permission] vaut `reserved`.
  final String? reservedFor;

  /// Heure murale jusqu'à laquelle cette réponse vaut, si elle change.
  final DateTime? until;

  /// Ce qui sera permis à [until].
  final CurbPermission? next;

  /// Durée maximale telle que déclarée (« 2 hours »), déjà en français.
  final String? maxStay;

  /// Faux si une condition n'a pas pu être évaluée : la règle brute doit
  /// alors être montrée.
  final bool isCertain;
}

/// Règles d'un côté de rue, lues dans des étiquettes de stationnement.
///
/// Une étiquette absente est une information INCONNUE, jamais une
/// autorisation ni une gratuité : c'est ce qui sépare `allowed` de `free`.
class CurbRules {
  const CurbRules({
    this.fee = const TimedValue(),
    this.maxStay = const TimedValue(),
    this.restriction = const TimedValue(),
    this.access = const TimedValue(),
    this.disabled = const TimedValue(),
    this.reservedDetail,
    this.charge,
    this.zone,
    this.rawRules = const [],
  });

  /// Lit les règles avec [read], qui rend la valeur d'un attribut (`fee`,
  /// `restriction:conditional`…) pour le côté ou l'aire concernée.
  factory CurbRules.fromTags(String? Function(String attribute) read) {
    String? clean(String attribute) {
      final value = read(attribute)?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    TimedValue timed(String attribute) => TimedValue.parse(
      clean(attribute)?.toLowerCase(),
      clean('$attribute:conditional'),
    );

    final rules = CurbRules(
      fee: timed('fee'),
      maxStay: TimedValue.parse(clean('maxstay'), clean('maxstay:conditional')),
      restriction: timed('restriction'),
      access: timed('access'),
      disabled: timed('disabled'),
      reservedDetail: clean('private')?.toLowerCase(),
      charge: clean('charge'),
      zone: clean('zone'),
      rawRules: [
        for (final attribute in const [
          'fee:conditional',
          'maxstay:conditional',
          'restriction:conditional',
          'access:conditional',
          'disabled:conditional',
        ])
          ?clean(attribute),
      ],
    );
    return rules;
  }

  /// `null` si la donnée est malformée.
  static CurbRules? fromJson(Object? raw) {
    if (raw is! Map) return null;
    String? text(String key) => raw[key] is String ? raw[key] as String : null;
    return CurbRules(
      fee: TimedValue.fromJson(raw['fee']),
      maxStay: TimedValue.fromJson(raw['maxStay']),
      restriction: TimedValue.fromJson(raw['restriction']),
      access: TimedValue.fromJson(raw['access']),
      disabled: TimedValue.fromJson(raw['disabled']),
      reservedDetail: text('reservedDetail'),
      charge: text('charge'),
      zone: text('zone'),
    );
  }

  Map<String, dynamic> toJson() => {
    for (final (key, value) in [
      ('fee', fee),
      ('maxStay', maxStay),
      ('restriction', restriction),
      ('access', access),
      ('disabled', disabled),
    ])
      if (!value.isEmpty) key: value.toJson(),
    'reservedDetail': ?reservedDetail,
    'charge': ?charge,
    'zone': ?zone,
  };

  final TimedValue fee;
  final TimedValue maxStay;
  final TimedValue restriction;
  final TimedValue access;
  final TimedValue disabled;

  /// `private=residents` : à qui l'accès privé est réservé.
  final String? reservedDetail;

  /// Tarif déclaré, jamais converti : « 3 EUR/hour ».
  final String? charge;

  /// Zone de stationnement réglementé (« 67 »).
  final String? zone;

  /// Conditions telles qu'écrites dans la source.
  final List<String> rawRules;

  /// Vrai si la source dit quelque chose du prix.
  bool get statesFee => !fee.isEmpty || charge != null;

  bool get mentionsHolidays =>
      fee.mentionsHolidays ||
      restriction.mentionsHolidays ||
      access.mentionsHolidays;

  bool get hasOpaqueClause =>
      fee.hasOpaqueClause ||
      restriction.hasOpaqueClause ||
      access.hasOpaqueClause;

  static const _forbidden = {
    'no_parking',
    'no_stopping',
    'no_standing',
    'no',
    'fire_lane',
  };

  static const _open = {
    'yes',
    'permissive',
    'public',
    'designated',
    'destination',
  };

  /// Règle en vigueur à l'heure murale [wall] ; null si l'heure du lieu est
  /// inconnue. Seules les valeurs sans condition sont alors utilisées.
  CurbAnswer at(DateTime? wall) {
    final now = _permission(wall);
    if (wall == null) {
      final timed =
          fee.clauses.isNotEmpty ||
          restriction.clauses.isNotEmpty ||
          access.clauses.isNotEmpty;
      return CurbAnswer(
        permission: now.$1,
        reservedFor: now.$2,
        maxStay: maxStayLabel(maxStay.base),
        isCertain: !timed,
      );
    }
    DateTime? until;
    CurbPermission? next;
    var cursor = wall;
    for (var guard = 0; guard < 64; guard++) {
      DateTime? change;
      for (final value in [fee, restriction, access]) {
        final candidate = value.nextChange(cursor);
        if (candidate != null &&
            (change == null || candidate.isBefore(change))) {
          change = candidate;
        }
      }
      if (change == null) break;
      final after = _permission(change);
      if (after.$1 != now.$1) {
        until = change;
        next = after.$1;
        break;
      }
      cursor = change;
    }
    return CurbAnswer(
      permission: now.$1,
      reservedFor: now.$2,
      until: until,
      next: next,
      maxStay: maxStayLabel(maxStay.at(wall)),
      isCertain: !hasOpaqueClause,
    );
  }

  (CurbPermission, String?) _permission(DateTime? wall) {
    String? value(TimedValue timed) =>
        wall == null ? timed.base : timed.at(wall)?.toLowerCase();

    final rule = value(restriction);
    if (rule != null && rule != 'none') {
      if (_forbidden.contains(rule)) return (CurbPermission.forbidden, null);
      if (rule == 'loading_only') return (CurbPermission.loadingOnly, null);
      if (rule == 'charging_only') return (CurbPermission.chargingOnly, null);
      return (
        CurbPermission.reserved,
        switch (rule) {
          'bus_zone' || 'bus_stop' => tr('bus'),
          'taxi' || 'taxi_rank' => tr('taxis'),
          _ => tr('un usage particulier'),
        },
      );
    }
    final who = value(access);
    if (who != null && !_open.contains(who)) {
      return (
        CurbPermission.reserved,
        switch (who) {
          'private' when reservedDetail == 'residents' => tr('résidents'),
          'residents' ||
          'permit_holder' ||
          'permit' => tr('titulaires d’un permis'),
          'customers' => tr('clients'),
          'delivery' => tr('livraisons'),
          'disabled' => tr('titulaires d’une carte de stationnement'),
          'employees' => tr('personnel'),
          _ => tr('usage privé'),
        },
      );
    }
    final feeNow = value(fee);
    return switch (feeNow) {
      'no' || 'free' => (CurbPermission.free, null),
      'yes' || 'ticket' => (CurbPermission.paid, null),
      // Une durée comme valeur de `fee` (« Mo-Fr 08:00-18:00 ») est une
      // ancienne écriture : on ne l'interprète pas.
      _ when charge != null => (CurbPermission.paid, null),
      _ => (CurbPermission.allowed, null),
    };
  }

  static final _duration = RegExp(
    r'^(\d+(?:\.\d+)?)\s*(minutes?|mins?|m|hours?|hrs?|hr|h|days?|d)$',
  );

  /// Durée maximale en minutes, ou null si elle est illimitée ou illisible.
  static int? maxStayMinutes(String? raw) {
    final match = _duration.firstMatch(raw?.trim().toLowerCase() ?? '');
    if (match == null) return null;
    final amount = double.parse(match.group(1)!);
    if (amount == 0) return null;
    final minutes = switch (match.group(2)![0]) {
      'm' => 1,
      'h' => 60,
      _ => 1440,
    };
    return (amount * minutes).round();
  }

  /// « 2 hours » → « 2 h », « 30 minutes » → « 30 min » ; la valeur d'origine
  /// si elle ne se traduit pas ; null pour une durée sans limite.
  static String? maxStayLabel(String? raw) {
    final text = raw?.trim();
    if (text == null || text.isEmpty) return null;
    final lower = text.toLowerCase();
    if (const {'unlimited', 'no', 'none', '0'}.contains(lower)) return null;
    final match = _duration.firstMatch(lower);
    if (match == null) return text;
    final amount = double.parse(match.group(1)!);
    final unit = switch (match.group(2)![0]) {
      'm' => 1,
      'h' => 60,
      _ => 24 * 60,
    };
    // Des jours restent des jours : « 72 h » ne se lit pas d'un coup d'œil.
    if (unit == 24 * 60 && amount == amount.roundToDouble()) {
      return trCount(amount.round(), '{count}\u00A0jour', '{count}\u00A0jours');
    }
    return grammar.duration((amount * unit).round());
  }
}
