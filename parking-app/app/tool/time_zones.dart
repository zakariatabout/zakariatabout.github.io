// ignore_for_file: implementation_imports
/// Fabrique `lib/services/time_zone_data.dart` à partir d'une base IANA.
///
/// Des pays changent d'heure légale chaque année, parfois à quelques semaines
/// près : à refaire avant chaque publication, sur un Mac à jour.
///
/// ```sh
/// base=$(mktemp -d)
/// zic -b fat -d "$base" /usr/share/zoneinfo/tzdata.zi
/// dart run tool/time_zones.dart "$base" "$(cat /usr/share/zoneinfo/+VERSION)"
/// dart format lib/services/time_zone_data.dart
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:parking_app/services/world_city_zones.dart';
import 'package:timezone/src/tools.dart';
import 'package:timezone/src/tzdb.dart';
import 'package:timezone/timezone.dart';
import 'package:timezone/tzdata.dart' as tzfile;

/// Fuseaux que des sources de données nomment elles-mêmes, en plus de ceux des
/// villes.
const _named = {'Europe/Paris', 'Asia/Hong_Kong'};

/// Aucune règle montrée par l'app ne remonte plus loin.
final int _from = DateTime.utc(2024).millisecondsSinceEpoch;

void main(List<String> arguments) {
  final [folder, version] = arguments;
  final database = LocationDatabase();
  for (final zone in {...worldCityZones.keys, ..._named}) {
    final bytes = File('$folder/$zone').readAsBytesSync();
    final location = tzfile.Location.fromBytes(zone, bytes);
    database.add(_recent(tzfileLocationToNativeLocation(location)));
  }
  final encoded = base64Encode(tzdbSerialize(database));
  final lines = [
    for (var i = 0; i < encoded.length; i += 74)
      "    '${encoded.substring(i, (i + 74).clamp(0, encoded.length))}'",
  ];
  File('lib/services/time_zone_data.dart').writeAsStringSync('''
// Données générées par `tool/time_zones.dart` : ne pas modifier à la main.
// Source : base IANA $version (domaine public).
library;

/// Heures légales des fuseaux de `worldCityZones`, au format du paquet
/// timezone, en base64.
const String timeZoneData =
${lines.join('\n')};
''');
  stdout.writeln('${database.locations.length} fuseaux, base $version');
}

/// [location] sans ses changements d'heure d'avant [_from].
Location _recent(Location location) {
  final times = location.transitionAt;
  var first = times.lastIndexWhere((time) => time <= _from);
  if (first < 0) first = 0;
  final used = location.transitionZone.skip(first).toSet().toList();
  return Location(
    location.name,
    [
      TZDateTime.minMillisecondsSinceEpoch,
      if (times.isNotEmpty) ...times.skip(first + 1),
    ],
    times.isEmpty
        ? [0]
        : [
            for (final zone in location.transitionZone.skip(first))
              used.indexOf(zone),
          ],
    times.isEmpty
        ? [location.zones.first]
        : [for (final zone in used) location.zones[zone]],
  );
}
