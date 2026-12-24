import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/services/curb_rules.dart';

DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, 20 + day, hour, minute);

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

  group('règles dites période par période', () {
    const cleaning = CurbTerm.forbidden(isCleaning: true);

    test('la dernière qui s’applique l’emporte', () {
      final rules = CurbRules.of([
        const CurbTerm.free(),
        const CurbTerm.paid(price: r'$2.00 /h').during('Mo-Sa 08:00-18:00'),
        cleaning.during('Mo 09:00-11:00'),
      ]);
      expect(rules.at(_at(1, 8)).permission, CurbPermission.paid);
      expect(rules.at(_at(1, 9)).permission, CurbPermission.forbidden);
      expect(rules.at(_at(1, 9)).isCleaning, isTrue);
      expect(rules.at(_at(1, 11)).permission, CurbPermission.paid);
      expect(rules.at(_at(1, 11)).isCleaning, isFalse);
      expect(rules.at(_at(1, 18)).permission, CurbPermission.free);
    });

    test('la dernière règle sans horaire efface les précédentes', () {
      final rules = CurbRules.of([
        const CurbTerm.paid().during('Mo-Fr 08:00-18:00'),
        const CurbTerm.free(),
      ]);
      expect(rules.at(_at(1, 10)).permission, CurbPermission.free);
    });

    test('aux heures dont personne ne parle, ce que dit la source', () {
      final terms = [const CurbTerm.paid().during('Mo-Fr 08:00-18:00')];
      expect(
        CurbRules.of(terms).at(_at(1, 20)).permission,
        CurbPermission.forbidden,
        reason: 'un silence n’est pas une autorisation',
      );
      expect(
        CurbRules.of(
          terms,
          otherwise: const CurbTerm.allowed(),
        ).at(_at(1, 20)).permission,
        CurbPermission.allowed,
      );
    });

    test('la même règle sur mille trottoirs est le même objet', () {
      CurbRules rules(String price) => CurbRules.of([
        CurbTerm.paid(price: price).during('Mo-Fr 08:00-18:00'),
      ]);
      expect(identical(rules(r'$1.00 /h'), rules(r'$1.00 /h')), isTrue);
      expect(identical(rules(r'$1.00 /h'), rules(r'$2.00 /h')), isFalse);
    });

    test('le tarif change dans la journée', () {
      final rules = CurbRules.of([
        const CurbTerm.free(),
        const CurbTerm.paid(price: r'$2.50 /h').during('Mo-Fr 09:00-15:00'),
        const CurbTerm.paid(price: r'$4.75 /h').during('Mo-Fr 15:00-18:00'),
        const CurbTerm.paid().during('Sa 09:00-18:00'),
      ]);
      expect(rules.charge, r'$2.50 - $4.75 /h');
      expect(rules.chargeAt(null), r'$2.50 - $4.75 /h');
      expect(rules.chargeAt(_at(1, 10)), r'$2.50 /h');
      expect(rules.chargeAt(_at(1, 16)), r'$4.75 /h');
      expect(rules.chargeAt(_at(6, 10)), isNull, reason: 'prix non publié');

      final morning = rules.at(_at(1, 10));
      expect(morning.until, _at(1, 18));
      expect(morning.price, (from: _at(1, 15), charge: r'$4.75 /h'));
      expect(rules.at(_at(1, 16)).price, isNull);
    });

    test('des prix qui ne se comparent pas sont tous écrits', () {
      final rules = CurbRules.of([
        const CurbTerm.paid(price: r'$2.50 /h').during('Mo-Fr 09:00-15:00'),
        const CurbTerm.paid(price: r'$12 per day').during('Sa'),
      ]);
      expect(rules.charge, r'$2.50 /h; $12 per day');
    });

    test('une durée plus courte arrive', () {
      final rules = CurbRules.of([
        const CurbTerm.free(stay: '72 hour'),
        const CurbTerm.free(stay: '2 hour').during('Mo-Fr 08:00-18:00'),
      ]);
      final night = rules.at(_at(1, 5));
      expect(night.maxStayMinutes, 72 * 60);
      expect(night.limit, (from: _at(1, 8), stay: '2\u00A0h'));
      expect(night.until, isNull, reason: 'gratuit reste gratuit');
      // Une durée plus longue n'est pas une limite.
      final day = rules.at(_at(1, 12));
      expect(day.maxStayMinutes, 120);
      expect(day.limit, isNull);
    });

    test('la réponse gardée ne survit pas au changement', () {
      final rules = CurbRules.of([
        const CurbTerm.free(),
        const CurbTerm.paid().during('Mo-Fr 08:00-18:00'),
      ]);
      CurbPermission at(int hour) => rules.at(_at(1, hour)).permission;
      expect(at(10), CurbPermission.paid);
      expect(at(17), CurbPermission.paid);
      expect(at(18), CurbPermission.free);
      expect(at(7), CurbPermission.free, reason: 'on peut revenir en arrière');
      expect(at(8), CurbPermission.paid);
    });

    test('elle change de langue avec l’app', () {
      final rules = CurbRules.of(const [CurbTerm.reserved('residents')]);
      expect(rules.at(_at(1, 8)).reservedFor, 'résidents');
      useLanguage(AppLanguage.english);
      expect(rules.at(_at(1, 8)).reservedFor, isNot('résidents'));
    });

    test('l’heure du téléphone ou du lieu : la même question', () {
      final rules = CurbRules.of([
        const CurbTerm.free(),
        const CurbTerm.paid().during('Mo-Fr 08:00-18:00'),
      ]);
      final wall = DateTime.utc(2026, 12, 21, 9);
      expect(rules.at(wall).until, _at(1, 18));
      expect(rules.at(_at(1, 9)).until, _at(1, 18));
    });

    test('rien ne se perd en les gardant avec la voiture garée', () {
      final rules = CurbRules.of(
        [
          const CurbTerm.free(stay: '72 hour'),
          const CurbTerm.paid(
            price: r'$2.50 /h',
            stay: '2 hour',
          ).during('Mo-Fr 09:00-15:00'),
          const CurbTerm.paid(price: r'$4.75 /h').during('Mo-Fr 15:00-18:00'),
          cleaning.during('Mo[1,3] 08:00-09:00'),
        ],
        zone: 'S',
        isPriceOnly: true,
      );
      final copy = CurbRules.fromJson(jsonDecode(jsonEncode(rules.toJson())))!;
      expect(copy.toJson(), rules.toJson());
      expect(copy.isPriceOnly, isTrue);
      expect(copy.zone, 'S');
      for (final hour in [7, 8, 10, 16, 20]) {
        final (a, b) = (rules.at(_at(1, hour)), copy.at(_at(1, hour)));
        expect(b.permission, a.permission, reason: '$hour h');
        expect(b.until, a.until);
        expect(b.maxStay, a.maxStay);
        expect(b.price, a.price);
        expect(b.isCleaning, a.isCleaning);
        expect(copy.chargeAt(_at(1, hour)), rules.chargeAt(_at(1, hour)));
      }
    });
  });
}
