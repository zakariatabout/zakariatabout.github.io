import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/main.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les menus et les libellés fournis par le système parlent français.
void main() {
  testWidgets('tout le système parle français', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ParkingApp());
    // Rien n'attend un chargement : l'écran est là dès la première image.
    final context = tester.element(find.byType(MapScreen));

    expect(Localizations.localeOf(context), const Locale('fr'));
    final material = MaterialLocalizations.of(context);
    expect(material.pasteButtonLabel, 'Coller');
    expect(material.selectAllButtonLabel, 'Tout sélectionner');
    expect(CupertinoLocalizations.of(context).cutButtonLabel, 'Couper');
    expect(WidgetsLocalizations.of(context).copyButtonLabel, 'Copier');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
