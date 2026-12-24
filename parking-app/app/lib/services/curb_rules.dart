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

  /// La même valeur, là où les jours fériés sont ceux de la France.
  TimedValue inFrance() {
    if (!clauses.any((clause) => clause.rawCondition.contains('PH'))) {
      return this;
    }
    return TimedValue(
      base: base,
      clauses: [
        for (final clause in clauses)
          if (WeeklySchedule.inFrance(clause.rawCondition) case final condition)
            ConditionalClause(
              value: clause.value,
              rawCondition: condition,
              schedule: WeeklySchedule.tryParse(condition),
            ),
      ],
    );
  }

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

/// Ce qu'un trottoir permet pendant certaines heures, dit par une ville.
class CurbTerm {
  const CurbTerm._({
    this.when,
    this.fee = 'unknown',
    this.restriction = 'none',
    this.price,
    this.stay,
  });

  /// Stationnement permis sans payer.
  const CurbTerm.free({String? when, String? stay})
    : this._(when: when, fee: 'no', stay: stay);

  /// Stationnement payant ; [price] : « $3.50 /h », tel que la ville l'écrit.
  const CurbTerm.paid({String? when, String? price, String? stay})
    : this._(when: when, fee: 'yes', price: price, stay: stay);

  /// Stationnement permis ; la ville ne dit pas s'il est payant.
  const CurbTerm.allowed({String? when, String? stay})
    : this._(when: when, stay: stay);

  const CurbTerm.forbidden({String? when, bool isCleaning = false})
    : this._(
        when: when,
        restriction: isCleaning ? CurbRules.cleaning : 'no_parking',
      );

  /// Réservé à un [use] de `restriction` : `loading_only`, `bus_stop`,
  /// `taxi`, `residents`…
  const CurbTerm.reserved(String use, {String? when})
    : this._(when: when, restriction: use);

  /// La même règle, à ces heures-là seulement.
  CurbTerm during(String hours) => CurbTerm._(
    when: hours,
    fee: fee,
    restriction: restriction,
    price: price,
    stay: stay,
  );

  /// La même règle, à ce prix.
  CurbTerm at(String price) => CurbTerm._(
    when: when,
    fee: fee,
    restriction: restriction,
    price: price,
    stay: stay,
  );

  /// Heures où elle vaut, dans la syntaxe `opening_hours` ; null : toujours.
  final String? when;
  final String fee;
  final String restriction;
  final String? price;
  final String? stay;

  /// Vrai si l'interdiction laisse passer la balayeuse.
  bool get isCleaning => restriction == CurbRules.cleaning;

  @override
  bool operator ==(Object other) =>
      other is CurbTerm && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;

  @override
  String toString() => '$when|$fee|$restriction|$price|$stay';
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
    this.maxStayMinutes,
    this.limit,
    this.price,
    this.isCleaning = false,
    this.isCleaningNext = false,
    this.isCertain = true,
  });

  final CurbPermission permission;

  /// « résidents », « clients »… quand [permission] vaut `reserved`.
  final String? reservedFor;

  /// Heure murale jusqu'à laquelle cette réponse vaut, si elle change. Comme
  /// les autres heures d'ici, elle se compare à celle que rend [wallClock].
  final DateTime? until;

  /// Ce qui sera permis à [until].
  final CurbPermission? next;

  /// Durée maximale telle que déclarée (« 2 hours »), dans la langue de l'app.
  final String? maxStay;

  /// La même en minutes ; null si elle n'est pas chiffrée.
  final int? maxStayMinutes;

  /// Avant [until], la prochaine durée maximale plus courte que celle du
  /// moment.
  final ({DateTime from, String stay})? limit;

  /// Avant [until], le prochain tarif, tel que déclaré.
  final ({DateTime from, String charge})? price;

  /// Interdit pour laisser passer la balayeuse, maintenant ou à [until].
  final bool isCleaning;
  final bool isCleaningNext;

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
    this.charges = const TimedValue(),
    this.zone,
    this.isPriceOnly = false,
    this.rawRules = const [],
  });

  /// Règles d'un trottoir dites période par période : la dernière qui
  /// s'applique l'emporte sur les précédentes. Aux heures dont aucune ne parle,
  /// [otherwise].
  factory CurbRules.of(
    List<CurbTerm> terms, {
    CurbTerm otherwise = const CurbTerm.forbidden(),
    String? zone,
    bool isPriceOnly = false,
    List<String> rawRules = const [],
  }) {
    // Une ville écrit la même règle sur des centaines de trottoirs : ils se
    // partagent alors l'objet, et ses réponses.
    final key = [
      otherwise,
      ...terms,
      zone,
      isPriceOnly,
      ...rawRules,
    ].join('\n');
    if (_shared.length > 2000) _shared.clear();
    return _shared[key] ??= () {
      final always = terms.lastIndexWhere((term) => term.when == null);
      final base = always < 0 ? otherwise : terms[always];
      final clauses = terms.sublist(always + 1);
      final prices = {
        for (final term in [base, ...clauses])
          if (term.fee == 'yes') term.price,
      };
      TimedValue timed(String? Function(CurbTerm term) read) => TimedValue(
        base: read(base),
        clauses: clauses.any((term) => read(term) != read(base))
            ? [
                for (final term in clauses)
                  ConditionalClause(
                    value: read(term) ?? '',
                    rawCondition: term.when!,
                    schedule: WeeklySchedule.tryParse(term.when!),
                  ),
              ]
            : const [],
      );
      return CurbRules(
        fee: timed((term) => term.fee),
        maxStay: timed((term) => term.stay ?? 'unlimited'),
        restriction: timed((term) => term.restriction),
        charge: _span(prices.nonNulls.toSet()),
        charges: prices.length > 1
            ? timed((term) => term.price)
            : const TimedValue(),
        zone: zone,
        isPriceOnly: isPriceOnly,
        rawRules: rawRules,
      );
    }();
  }

  static final _shared = <String, CurbRules>{};

  static final _amount = RegExp(r'^(\D*)(\d+(?:\.\d+)?)(\D*)$');

  /// « $2 /h » et « $4.50 /h » : « $2 - $4.50 /h ». Ce qui infléchit chaque
  /// tarif, écrit après « ; », ne vaut que pour lui.
  static String? _span(Set<String> all) {
    if (all.length < 2) return all.firstOrNull;
    final prices = {for (final price in all) price.split('; ').first};
    if (prices.length < 2) return prices.first;
    final read = [for (final price in prices) ?_amount.firstMatch(price)]
      ..sort((a, b) => double.parse(a[2]!).compareTo(double.parse(b[2]!)));
    if (read.length < prices.length ||
        read.any((m) => m[1] != read[0][1] || m[3] != read[0][3])) {
      return prices.join('; ');
    }
    final [low, ..., high] = read;
    return '${low[1]}${low[2]} - ${high[1]}${high[2]}${high[3]}';
  }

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
      charges: TimedValue.fromJson(raw['charges']),
      zone: text('zone'),
      isPriceOnly: raw['isPriceOnly'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    for (final (key, value) in [
      ('fee', fee),
      ('maxStay', maxStay),
      ('restriction', restriction),
      ('access', access),
      ('disabled', disabled),
      ('charges', charges),
    ])
      if (!value.isEmpty) key: value.toJson(),
    'reservedDetail': ?reservedDetail,
    'charge': ?charge,
    'zone': ?zone,
    if (isPriceOnly) 'isPriceOnly': true,
  };

  final TimedValue fee;
  final TimedValue maxStay;
  final TimedValue restriction;
  final TimedValue access;
  final TimedValue disabled;

  /// `private=residents` : à qui l'accès privé est réservé.
  final String? reservedDetail;

  /// Tarif déclaré, jamais converti : « 3 EUR/hour ». S'il change avec
  /// l'heure, l'étendue des prix.
  final String? charge;

  /// Le tarif heure par heure, quand il change dans la journée.
  final TimedValue charges;

  /// Tarif à l'heure murale [wall] ; null si la source ne le dit pas.
  String? chargeAt(DateTime? wall) {
    if (wall == null || charges.isEmpty) return charge;
    final now = charges.at(wall);
    return now == null || now.isEmpty ? null : now;
  }

  /// Zone de stationnement réglementé (« 67 »).
  final String? zone;

  /// Vrai si la source ne publie que le payant : un panneau peut interdire de
  /// se garer sans qu'elle le dise.
  final bool isPriceOnly;

  /// Conditions telles qu'écrites dans la source.
  final List<String> rawRules;

  /// Les mêmes règles, là où les jours fériés sont ceux de la France.
  CurbRules inFrance() => CurbRules(
    fee: fee.inFrance(),
    maxStay: maxStay.inFrance(),
    restriction: restriction.inFrance(),
    access: access.inFrance(),
    disabled: disabled.inFrance(),
    reservedDetail: reservedDetail,
    charge: charge,
    charges: charges.inFrance(),
    zone: zone,
    isPriceOnly: isPriceOnly,
    rawRules: rawRules,
  );

  /// Vrai si la source dit quelque chose du prix.
  bool get statesFee =>
      charge != null ||
      [
        fee.base,
        for (final clause in fee.clauses) clause.value,
      ].any((value) => value != null && value != 'unknown');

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
    cleaning,
  };

  /// Interdit le temps du nettoyage de la rue.
  static const cleaning = 'street_cleaning';

  /// Vrai si cette `restriction` interdit à tous de se garer.
  static bool isBan(String restriction) => _forbidden.contains(restriction);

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
    if (wall == null) {
      final now = _permission(null);
      final timed =
          fee.clauses.isNotEmpty ||
          restriction.clauses.isNotEmpty ||
          access.clauses.isNotEmpty;
      return CurbAnswer(
        permission: now.$1,
        reservedFor: now.$2,
        maxStay: maxStayLabel(maxStay.base),
        maxStayMinutes: maxStayMinutes(maxStay.base),
        isCertain: !timed,
      );
    }
    // Une rue compte des centaines de trottoirs, et la carte repose la même
    // question à chaque image : la réponse vaut jusqu'au prochain changement.
    final moment = wallClock(wall);
    final known = _answers[this];
    if (known != null &&
        known.language == grammar &&
        !moment.isBefore(known.from) &&
        (known.to == null || moment.isBefore(known.to!))) {
      return known.answer;
    }
    final (answer, to) = _answerAt(moment);
    _answers[this] = (language: grammar, from: moment, to: to, answer: answer);
    return answer;
  }

  static final _answers =
      Expando<
        ({Grammar language, DateTime from, DateTime? to, CurbAnswer answer})
      >();

  /// Ce que la rue permet de [from] à [to], période par période, avec son
  /// tarif.
  Iterable<({DateTime from, DateTime to, CurbAnswer answer, String? charge})>
  periods(DateTime from, DateTime to) sync* {
    var cursor = wallClock(from);
    final end = wallClock(to);
    while (cursor.isBefore(end)) {
      final (answer, change) = _answerAt(cursor);
      final next = change == null || change.isAfter(end) ? end : change;
      yield (from: cursor, to: next, answer: answer, charge: chargeAt(cursor));
      cursor = next;
    }
  }

  /// La réponse à [wall], et l'instant où elle cessera de valoir.
  (CurbAnswer, DateTime?) _answerAt(DateTime wall) {
    final now = _permission(wall);
    final stay = maxStay.at(wall);
    final minutes = maxStayMinutes(stay);
    final isMeasured = minutes != null || maxStayLabel(stay) == null;
    final charge = chargeAt(wall);
    DateTime? until;
    CurbPermission? next;
    ({DateTime from, String stay})? limit;
    ({DateTime from, String charge})? price;
    DateTime? validTo;
    var cursor = wall;
    for (var guard = 0; guard < 200; guard++) {
      DateTime? change;
      for (final value in [fee, restriction, access, maxStay, charges]) {
        final candidate = value.nextChange(cursor);
        if (candidate != null &&
            (change == null || candidate.isBefore(change))) {
          change = candidate;
        }
      }
      if (change == null) break;
      validTo ??= change;
      final after = _permission(change);
      if (after.$1 != now.$1) {
        until = change;
        next = after.$1;
        break;
      }
      final later = maxStay.at(change);
      final shorter = maxStayMinutes(later);
      if (limit == null &&
          isMeasured &&
          shorter != null &&
          (minutes == null || shorter < minutes)) {
        limit = (from: change, stay: maxStayLabel(later)!);
      }
      if (chargeAt(change) case final charged?
          when price == null && charged != charge) {
        price = (from: change, charge: charged);
      }
      cursor = change;
    }
    return (
      CurbAnswer(
        permission: now.$1,
        reservedFor: now.$2,
        until: until,
        next: next,
        maxStay: maxStayLabel(stay),
        maxStayMinutes: minutes,
        limit: limit,
        price: price,
        isCleaning: restriction.at(wall) == cleaning,
        isCleaningNext: until != null && restriction.at(until) == cleaning,
        isCertain: !hasOpaqueClause,
      ),
      validTo,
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
          'passenger_loading' => tr('dépose de passagers'),
          'car_sharing' => tr('véhicules partagés'),
          'residents' => tr('résidents'),
          'permit' => tr('titulaires d’un permis'),
          'disabled' => tr('titulaires d’une carte de stationnement'),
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
      'unknown' => (CurbPermission.allowed, null),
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
