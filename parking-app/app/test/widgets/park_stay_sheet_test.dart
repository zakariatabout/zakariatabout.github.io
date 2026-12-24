import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/stay_options.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/garage_summary.dart';
import 'package:parking_app/services/stay_price.dart';
import 'package:parking_app/widgets/park_place_rows.dart';
import 'package:parking_app/widgets/park_stay_sheet.dart';

const _here = LatLng(48.853, 2.369);

final _spot = ParkingSpot(
  regime: ParkingRegime.payant,
  points: const [_here],
  streetName: 'Rue de Charonne',
  rules: const CurbRules(),
);

final _garage = GarageSummary.of(
  ParkingGarage(
    id: 'p',
    name: 'Parking Bastille',
    position: LatLng(_here.latitude + 0.002, _here.longitude),
    isPublic: true,
    source: GarageSource.openStreetMap,
  ),
  destination: _here,
  now: DateTime.utc(2026, 12, 22, 15),
);

/// 6 € l'heure dans la rue, 4 h au plus ; 4 € l'heure au parking.
StayOptions _optionsFor(Duration stay) => StayOptions(
  stay: stay,
  street: stay.inHours > 4
      ? null
      : (
          spot: _spot,
          distanceMeters: 80,
          price: StayPrice(6.0 * stay.inHours, '€'),
        ),
  streetLimit: stay.inHours > 4 ? const Duration(hours: 4) : null,
  garage: (summary: _garage, price: StayPrice(4.0 * stay.inHours, '€')),
);

final _taps = <String>[];

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _taps.clear();
  var stay = StayOptions.usual;
  await tester.pumpWidget(
    MaterialApp(
      theme: ParkRadarTheme.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              ParkStayLine(
                options: _optionsFor(stay),
                onTap: () => _taps.add('ligne'),
              ),
              Expanded(
                child: ParkStaySheet(
                  options: _optionsFor(stay),
                  optionsFor: _optionsFor,
                  arrival: DateTime.utc(2026, 7, 13, 14, 35),
                  onChanged: (chosen) => setState(() => stay = chosen),
                  onOpenStreet: (spot) => _taps.add('rue ${spot.streetName}'),
                  onOpenGarage: (garage) =>
                      _taps.add('fiche ${garage.garage.name}'),
                  onGoToGarage: (garage) =>
                      _taps.add('vers ${garage.garage.name}'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('le moins cher devant, et tout répond', (tester) async {
    await _pump(tester);
    expect(
      find.text('2\u00A0h\u00A0: parking 8\u00A0€ · rue 12\u00A0€'),
      findsOneWidget,
    );
    expect(
      find.text('Arrivée à 14\u00A0h\u00A035, départ à 16\u00A0h\u00A035.'),
      findsOneWidget,
    );
    final garage = find.text('Parking Bastille');
    final street = find.text('Rue de Charonne');
    expect(
      tester.getTopLeft(garage).dy,
      lessThan(tester.getTopLeft(street).dy),
    );
    expect(find.text('8\u00A0€ · le moins cher'), findsOneWidget);

    await tester.tap(find.byType(ParkStayLine));
    await tester.tap(garage);
    await tester.tap(street);
    await tester.tap(find.byType(ParkGoButton));
    expect(_taps, [
      'ligne',
      'fiche Parking Bastille',
      'rue Rue de Charonne',
      'vers Parking Bastille',
    ]);
  });

  testWidgets('changer la durée change les prix, et la ligne', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const Key('stay-8')));
    await tester.pump();
    expect(
      find.text('8\u00A0h\u00A0: parking 32\u00A0€ · rue 4\u00A0h au plus'),
      findsOneWidget,
    );
    expect(find.text('Rue de Charonne'), findsNothing);
    expect(
      find.textContaining('on ne peut pas rester aussi longtemps ici'),
      findsOneWidget,
    );
    // Seul en lice, il n'est pas « le moins cher ».
    expect(find.textContaining('le moins cher'), findsNothing);
  });

  for (final language in AppLanguage.values) {
    testWidgets('texte ×1,6 sur un petit écran, ${language.name}', (
      tester,
    ) async {
      useLanguage(language);
      await _pump(tester, size: const Size(320, 900), textScale: 1.6);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('stay-8')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
