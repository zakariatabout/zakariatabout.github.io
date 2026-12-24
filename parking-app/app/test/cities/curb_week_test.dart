import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/cities/curb_week.dart';
import 'package:parking_app/services/curb_rules.dart';

const _workdays = [0, 1, 2, 3, 4];
const _everyDay = [0, 1, 2, 3, 4, 5, 6];

/// 21 décembre 2026 : un lundi. [day] 0 pour ce jour-là.
DateTime _at(int day, int hour) => DateTime(2026, 12, 21 + day, hour);

CurbRules _rules(CurbWeek week) => CurbRules.of(week.terms);

void main() {
  test('une semaine entière : la règle la plus longue vaut par défaut', () {
    final week = CurbWeek()
      ..add(
        const CurbTerm.paid(price: r'$2.00 /h', stay: '2 hour'),
        days: _workdays,
        from: 9 * 60,
        to: 18 * 60,
      )
      ..add(const CurbTerm.free(), days: _workdays, from: 0, to: 9 * 60)
      ..add(const CurbTerm.free(), days: _workdays, from: 18 * 60, to: 24 * 60)
      ..add(const CurbTerm.free(), days: const [5, 6], from: 0, to: 24 * 60);

    expect(week.terms, [
      const CurbTerm.free(),
      const CurbTerm.paid(
        price: r'$2.00 /h',
        stay: '2 hour',
      ).during('Mo,Tu,We,Th,Fr 09:00-18:00'),
    ]);
    final rules = _rules(week);
    expect(rules.at(_at(0, 10)).permission, CurbPermission.paid);
    expect(rules.at(_at(0, 18)).permission, CurbPermission.free);
    expect(rules.at(_at(5, 10)).permission, CurbPermission.free);
  });

  test('l’ordre des lignes ne change rien : les règles sont partagées', () {
    CurbWeek week(bool isReversed) {
      final rows = [
        (const CurbTerm.free(), 0, 9 * 60),
        (const CurbTerm.forbidden(isCleaning: true), 9 * 60, 11 * 60),
        (const CurbTerm.free(), 11 * 60, 24 * 60),
      ];
      final week = CurbWeek();
      for (final (term, from, to) in isReversed ? rows.reversed : rows) {
        week.add(term, days: _everyDay, from: from, to: to);
      }
      return week;
    }

    expect(identical(_rules(week(false)), _rules(week(true))), isTrue);
  });

  test('un trou dans la semaine n’est jamais une autorisation', () {
    final week = CurbWeek()
      ..add(const CurbTerm.free(), days: _workdays, from: 0, to: 24 * 60);

    expect(
      _rules(week).at(_at(0, 10)).permission,
      CurbPermission.free,
      reason: 'lundi, la ville le dit',
    );
    expect(
      _rules(week).at(_at(5, 10)).permission,
      CurbPermission.forbidden,
      reason: 'samedi, la ville ne dit rien',
    );
  });

  test('deux lignes qui se contredisent : la plus stricte l’emporte', () {
    CurbAnswer at(List<CurbTerm> terms) {
      final week = CurbWeek();
      for (final term in terms) {
        week.add(term, days: _everyDay, from: 0, to: 24 * 60);
      }
      return _rules(week).at(_at(0, 10));
    }

    const free = CurbTerm.free();
    const paid = CurbTerm.paid(stay: '4 hour');
    const short = CurbTerm.paid(stay: '2 hour');
    const loading = CurbTerm.reserved('loading_only');
    const banned = CurbTerm.forbidden();
    for (final pair in [
      [free, paid],
      [paid, free],
    ]) {
      expect(at(pair).permission, CurbPermission.paid);
    }
    for (final pair in [
      [short, paid],
      [paid, short],
    ]) {
      expect(at(pair).maxStayMinutes, 120);
    }
    for (final pair in [
      [paid, loading],
      [loading, paid],
    ]) {
      expect(at(pair).permission, CurbPermission.loadingOnly);
    }
    for (final pair in [
      [banned, loading, free],
      [free, loading, banned],
    ]) {
      expect(at(pair).permission, CurbPermission.forbidden);
    }
  });

  test('autant d’heures que la semaine, mais un trou : rien par défaut', () {
    // Lundi est écrit deux fois, dimanche pas du tout.
    final week = CurbWeek()
      ..add(
        const CurbTerm.free(),
        days: const [0, 1, 2, 3, 4, 5],
        from: 0,
        to: 24 * 60,
      )
      ..add(const CurbTerm.paid(), days: const [0], from: 0, to: 24 * 60);

    expect(_rules(week).at(_at(6, 10)).permission, CurbPermission.forbidden);
  });

  test('passer minuit : la fin tombe le lendemain matin', () {
    final week = CurbWeek()
      ..add(
        const CurbTerm.forbidden(),
        days: const [6],
        from: 22 * 60,
        to: 6 * 60,
      );
    final rules = CurbRules.of(week.terms, otherwise: const CurbTerm.free());

    expect(rules.at(_at(6, 23)).permission, CurbPermission.forbidden);
    expect(rules.at(_at(7, 5)).permission, CurbPermission.forbidden);
    expect(rules.at(_at(7, 6)).permission, CurbPermission.free);
    expect(rules.at(_at(0, 5)).permission, CurbPermission.forbidden);
    expect(rules.at(_at(1, 5)).permission, CurbPermission.free);
  });

  test('un rang dans le mois : le 3e lundi, pas le 4e', () {
    final week = CurbWeek()
      ..add(
        const CurbTerm.forbidden(isCleaning: true),
        days: const [0],
        from: 8 * 60,
        to: 10 * 60,
        weeks: '1,3',
      );
    final rules = CurbRules.of(week.terms, otherwise: const CurbTerm.free());

    // Le 21 décembre 2026 est le 3e lundi du mois ; le 28, le 4e.
    expect(rules.at(_at(0, 9)).permission, CurbPermission.forbidden);
    expect(rules.at(_at(7, 9)).permission, CurbPermission.free);
  });

  test('une ligne illisible reste écrite, et rien n’est affirmé', () {
    final week = CurbWeek()
      ..add(const CurbTerm.free(), days: _everyDay, from: 0, to: 24 * 60)
      ..addUnread(const CurbTerm.forbidden(), 'No Parking · school days');

    expect(week.unread, ['No Parking · school days']);
    final answer = _rules(week).at(_at(0, 10));
    expect(answer.permission, CurbPermission.free);
    expect(answer.isCertain, isFalse);
  });

  test('jours et heures des villes', () {
    expect(CurbWeek.daysIn('mon,wed,thu'), {0, 2, 3});
    expect(CurbWeek.daysIn('Monday, Sunday'), {0, 6});
    for (final unread in [null, '', 'mon,holiday', 'lu']) {
      expect(CurbWeek.daysIn(unread), isNull, reason: '$unread');
    }
    expect(CurbWeek.minutesOf('09:30'), 570);
    expect(CurbWeek.minutesOf('23:59'), 24 * 60, reason: 'c’est minuit');
    for (final unread in [null, '', '25:00', '9h', '10:75']) {
      expect(CurbWeek.minutesOf(unread), isNull, reason: '$unread');
    }
    expect(CurbWeek.areWeeks(null), isTrue);
    expect(CurbWeek.areWeeks('1,3'), isTrue);
    expect(CurbWeek.areWeeks('last'), isFalse);
  });
}
