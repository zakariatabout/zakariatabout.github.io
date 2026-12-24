import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/curb_rules.dart';

DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 12, 20 + day, hour, minute);

CurbRules _rules(Map<String, String> tags) =>
    CurbRules.fromTags((attribute) => tags[attribute]);

void main() {
  test('rien de déclaré : permis, prix inconnu — jamais « gratuit »', () {
    final answer = _rules(const {}).at(_at(1, 12));

    expect(answer.permission, CurbPermission.allowed);
    expect(answer.isCertain, isTrue);
    expect(answer.until, isNull);
  });

  test('zone payante de Berlin : payant puis gratuit à 22\u00A0h', () {
    final rules = _rules(const {
      'fee': 'yes',
      'fee:conditional': 'no @ (Mo-Sa 00:00-09:00,22:00-24:00; Su)',
      'zone': '67',
    });

    final noon = rules.at(_at(1, 12));
    expect(noon.permission, CurbPermission.paid);
    expect(noon.until, _at(1, 22));
    expect(noon.next, CurbPermission.free);

    final sunday = rules.at(_at(7, 12));
    expect(sunday.permission, CurbPermission.free);
    expect(sunday.until, _at(8, 9));
    expect(sunday.next, CurbPermission.paid);
    expect(rules.zone, '67');
  });

  test('livraison la journée, libre la nuit', () {
    final rules = _rules(const {
      'restriction:conditional': 'loading_only @ (06:00-22:00)',
      'fee': 'no',
    });

    expect(rules.at(_at(2, 10)).permission, CurbPermission.loadingOnly);
    expect(rules.at(_at(2, 10)).until, _at(2, 22));
    expect(rules.at(_at(2, 23)).permission, CurbPermission.free);
  });

  test('nettoyage deux jours par semaine : interdit pendant la plage', () {
    final rules = _rules(const {
      'restriction:conditional': 'no_parking @ (Tu,Fr 08:00-20:30)',
    });

    expect(rules.at(_at(2, 9)).permission, CurbPermission.forbidden);
    expect(rules.at(_at(2, 20, 30)).permission, CurbPermission.allowed);
    // Lundi midi : permis jusqu'à mardi 8 h, l'app peut prévenir.
    final monday = rules.at(_at(1, 12));
    expect(monday.permission, CurbPermission.allowed);
    expect(monday.until, _at(2, 8));
    expect(monday.next, CurbPermission.forbidden);
  });

  test('« none » lève une interdiction pendant une plage', () {
    final rules = _rules(const {
      'restriction': 'no_parking',
      'restriction:conditional': 'none @ (Mo-Fr 10:00-18:00)',
    });

    expect(rules.at(_at(1, 9)).permission, CurbPermission.forbidden);
    expect(rules.at(_at(1, 11)).permission, CurbPermission.allowed);
  });

  test('accès réservé : à qui, en clair', () {
    expect(
      _rules(const {
        'access': 'private',
        'private': 'residents',
      }).at(_at(1, 9)).reservedFor,
      'résidents',
    );
    expect(
      _rules(const {'access': 'customers'}).at(_at(1, 9)).reservedFor,
      'clients',
    );
    expect(
      _rules(const {'access': 'yes'}).at(_at(1, 9)).permission,
      CurbPermission.allowed,
    );
  });

  test('condition illisible : réponse incertaine, texte conservé', () {
    final rules = _rules(const {
      'fee': 'yes',
      'fee:conditional': 'no @ (stay < 30 minutes)',
    });

    final answer = rules.at(_at(1, 12));
    expect(answer.permission, CurbPermission.paid);
    expect(answer.isCertain, isFalse);
    expect(rules.rawRules, ['no @ (stay < 30 minutes)']);
  });

  test('heure du lieu inconnue : les règles horaires ne sont pas jugées', () {
    final timed = _rules(const {
      'fee': 'yes',
      'fee:conditional': 'no @ (Su)',
    }).at(null);
    expect(timed.permission, CurbPermission.paid);
    expect(timed.isCertain, isFalse);

    expect(_rules(const {'fee': 'no'}).at(null).isCertain, isTrue);
  });

  test('un tarif déclaré suffit à dire « payant »', () {
    final rules = _rules(const {'charge': '3 EUR/hour'});

    expect(rules.at(_at(1, 12)).permission, CurbPermission.paid);
    expect(rules.charge, '3 EUR/hour');
  });

  test('durée maximale traduite, ou laissée telle quelle', () {
    expect(CurbRules.maxStayLabel('2 hours'), '2\u00A0h');
    expect(CurbRules.maxStayLabel('30 minutes'), '30\u00A0min');
    expect(CurbRules.maxStayLabel('1.5 h'), '1\u00A0h\u00A030');
    expect(CurbRules.maxStayLabel('1.5 days'), '36\u00A0h');
    expect(CurbRules.maxStayLabel('1 day'), '1\u00A0jour');
    expect(CurbRules.maxStayLabel('unlimited'), isNull);
    expect(CurbRules.maxStayLabel('load-unload'), 'load-unload');
  });

  test('clauses sans parenthèses : la suite prolonge la condition', () {
    final clauses = ConditionalClause.parseAll('no @ Mo-Fr 19:00-08:00; Sa,Su');

    expect(clauses, hasLength(1));
    expect(clauses.single.value, 'no');
    expect(clauses.single.schedule!.isActiveAt(_at(6, 12)), isTrue);
    expect(ConditionalClause.parseAll('sans arobase'), isEmpty);
  });
}
