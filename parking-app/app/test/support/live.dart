import 'dart:convert';
import 'dart:io';

/// Vraie réponse d'une source en direct, enregistrée le 22/12/2026 vers
/// 14 h 58 UTC et relue octet pour octet.
String recorded(String name) => utf8.decode(
  gzip.decode(File('test/fixtures/live/$name.json.gz').readAsBytesSync()),
);

/// Instant où les réponses de [recorded] étaient fraîches.
final recordedAt = DateTime.utc(2026, 12, 22, 14, 58, 40);
