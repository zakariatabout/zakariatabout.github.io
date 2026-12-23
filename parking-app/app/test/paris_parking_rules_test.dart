import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/paris_parking_rules.dart';

void main() {
  group('ParisStreetParkingRules', () {
    test('payant du lundi au samedi de 9 h à 20 h', () {
      // Vendredi 13 novembre 2026.
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 11, 13, 8, 59)),
        isFalse,
      );
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 11, 13, 9)),
        isTrue,
      );
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 11, 13, 19, 59)),
        isTrue,
      );
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 11, 13, 20)),
        isFalse,
      );
      // Samedi 14 novembre 2026 : payant.
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 11, 14, 12)),
        isTrue,
      );
    });

    test('gratuit le dimanche et les jours fériés, août compris payant', () {
      // Dimanche 15 novembre 2026.
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 11, 15, 12)),
        isFalse,
      );
      // Mercredi 11 novembre 2026 (Armistice).
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 11, 11, 12)),
        isFalse,
      );
      // Mardi 4 août 2026 : pas d'exception estivale.
      expect(
        ParisStreetParkingRules.isPaidAt(DateTime(2026, 8, 4, 12)),
        isTrue,
      );
    });

    test('calcule Pâques et les fériés mobiles', () {
      expect(ParisStreetParkingRules.easterSunday(2026), DateTime(2026, 4, 5));
      expect(ParisStreetParkingRules.easterSunday(2027), DateTime(2027, 3, 28));
      // Lundi de Pâques, Ascension, lundi de Pentecôte 2026.
      expect(
        ParisStreetParkingRules.isPublicHoliday(DateTime(2026, 4, 6)),
        isTrue,
      );
      expect(
        ParisStreetParkingRules.isPublicHoliday(DateTime(2026, 5, 14)),
        isTrue,
      );
      expect(
        ParisStreetParkingRules.isPublicHoliday(DateTime(2026, 5, 25)),
        isTrue,
      );
      expect(
        ParisStreetParkingRules.isPublicHoliday(DateTime(2026, 4, 7)),
        isFalse,
      );
    });

    test('annonce le prochain basculement', () {
      // En pleine plage payante : fin à 20 h.
      expect(
        ParisStreetParkingRules.nextChange(DateTime(2026, 11, 13, 15, 30)),
        DateTime(2026, 11, 13, 20),
      );
      // Vendredi soir : reprise samedi 9 h.
      expect(
        ParisStreetParkingRules.nextChange(DateTime(2026, 11, 13, 21)),
        DateTime(2026, 11, 14, 9),
      );
      // Samedi soir : dimanche gratuit, reprise lundi 9 h.
      expect(
        ParisStreetParkingRules.nextChange(DateTime(2026, 11, 14, 21)),
        DateTime(2026, 11, 16, 9),
      );
      // Tôt le matin d'un jour payant : reprise à 9 h le jour même.
      expect(
        ParisStreetParkingRules.nextChange(DateTime(2026, 11, 13, 7)),
        DateTime(2026, 11, 13, 9),
      );
      // Veille de férié (mardi 10 novembre au soir) : reprise jeudi 9 h.
      expect(
        ParisStreetParkingRules.nextChange(DateTime(2026, 11, 10, 22)),
        DateTime(2026, 11, 12, 9),
      );
    });

    test('dit à quel instant la rue redevient payante', () {
      DateTime? after(DateTime instant) =>
          ParisStreetParkingRules.paidAgainAfter(instant);
      // Vendredi 15 h 30 à Paris : elle l'est déjà.
      expect(after(DateTime.utc(2026, 11, 13, 14, 30)), isNull);
      // Vendredi 21 h : samedi 9 h, soit 8 h en temps universel l'hiver.
      expect(
        after(DateTime.utc(2026, 11, 13, 20)),
        DateTime.utc(2026, 11, 14, 8),
      );
      // Samedi 28 mars au soir : l'heure change dans la nuit de dimanche, et
      // lundi 9 h ne fait plus que 7 h en temps universel.
      expect(
        after(DateTime.utc(2026, 3, 28, 20)),
        DateTime.utc(2026, 3, 30, 7),
      );
    });

    test('reconnaît le début du payant, pas une heure quelconque', () {
      bool starts(DateTime instant) =>
          ParisStreetParkingRules.isPaidStart(instant);
      expect(starts(DateTime.utc(2026, 11, 14, 8)), isTrue);
      expect(starts(DateTime.utc(2026, 11, 14, 8, 30)), isFalse);
      expect(starts(DateTime.utc(2026, 11, 13, 19)), isFalse);
      // Dimanche 9 h : rien ne devient payant.
      expect(starts(DateTime.utc(2026, 11, 15, 8)), isFalse);
    });

    test('ne compte que la durée réellement payante d’un séjour', () {
      // Arrivée vendredi 19 h pour 2 h : 1 h payante seulement.
      expect(
        ParisStreetParkingRules.paidDurationWithin(
          DateTime(2026, 11, 13, 19),
          const Duration(hours: 2),
        ),
        const Duration(hours: 1),
      );
      // Dimanche : rien à payer.
      expect(
        ParisStreetParkingRules.paidDurationWithin(
          DateTime(2026, 11, 15, 10),
          const Duration(hours: 3),
        ),
        Duration.zero,
      );
      // Arrivée 8 h pour 3 h : 2 h payantes (9 h–11 h).
      expect(
        ParisStreetParkingRules.paidDurationWithin(
          DateTime(2026, 11, 13, 8),
          const Duration(hours: 3),
        ),
        const Duration(hours: 2),
      );
      // Séjour entièrement payant.
      expect(
        ParisStreetParkingRules.paidDurationWithin(
          DateTime(2026, 11, 13, 10),
          const Duration(hours: 2),
        ),
        const Duration(hours: 2),
      );
    });
  });
}
