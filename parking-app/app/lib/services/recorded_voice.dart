import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'ima_adpcm.dart';

/// Phrases enregistrées du guidage, et l'art de les mettre bout à bout.
///
/// Une voix enregistrée ne sait dire ni un nom de rue ni celui d'un parking :
/// ils restent à l'écran, comme sur une plaque. Le reste de l'annonce se
/// compose de phrases entières, jamais de mots isolés.
class RecordedVoice {
  RecordedVoice({required this.sound, required this.clips});

  static const _path = 'assets/voix/femme';

  /// Vrai si l'app a été construite avec les enregistrements : ils ne sont pas
  /// dans le dépôt, ni sur le site.
  static Future<bool> isIn(AssetBundle bundle) async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle);
      return manifest.listAssets().contains('$_path.wav');
    } catch (_) {
      return false;
    }
  }

  static Future<RecordedVoice> load(AssetBundle bundle) async {
    final (index, sound) = await (
      // Sans cache : un échec y resterait, et l'on ne réessaierait jamais.
      bundle.loadString('$_path.json', cache: false),
      bundle.load('$_path.wav'),
    ).wait;
    return RecordedVoice(
      sound: ImaAdpcm.fromWav(Uint8List.sublistView(sound)),
      clips: {
        for (final MapEntry(:key, :value)
            in (jsonDecode(index) as Map<String, dynamic>).entries)
          key: (start: (value as List)[0] as int, length: value[1] as int),
      },
    );
  }

  final ImaAdpcm sound;
  final Map<String, ({int start, int length})> clips;

  /// L'annonce [codes], en un seul fichier WAV prêt à jouer.
  Uint8List assemble(List<String> codes) {
    final parts = <Int16List>[];
    for (final (index, code) in codes.indexed) {
      final clip = clips[code]!;
      parts.add(sound.decode(clip.start, clip.length));
      if (index < codes.length - 1) {
        // Une virgule, ou un point.
        final pause = code.startsWith('dans-') ? 0.06 : 0.24;
        parts.add(Int16List((sound.sampleRate * pause).round()));
      }
    }
    return wavOf(parts, sampleRate: sound.sampleRate);
  }

  /// Phrases qui disent [text] ; vide s'il n'y a rien d'utile à dire, `null`
  /// s'il manque un enregistrement : la voix du téléphone prend alors la
  /// phrase entière, jamais une moitié.
  static List<String>? codesFor(String text) {
    final (:words, :lead) = _simplified(text);
    final codes = [...lead];
    var at = 0;
    while (at < words.length) {
      final (code, length) = _longestAt(words, at) ?? (null, 0);
      if (code == null) return null;
      codes.add(code);
      at += length;
    }
    return codes;
  }

  /// [text] sans les noms propres, en mots ; [lead] est ce qui s'est déjà
  /// traduit en phrases.
  static ({List<String> words, List<String> lead}) _simplified(String text) {
    final lead = <String>[];
    var rest = text;
    if (_tourStep.firstMatch(rest) case final match?) {
      final step = int.parse(match[1]!);
      if (step > 8) return (words: const ['?'], lead: const []);
      lead.add(step == int.parse(match[2]!) ? 'derniere-rue' : 'rue-$step');
      rest = match[3]!;
    } else if (rest.contains(_searching) && !rest.startsWith(_searching)) {
      // Une seule rue : son nom, puis la consigne.
      rest = rest.substring(rest.indexOf(_searching));
    }
    rest = rest
        .replaceAll('\u00A0', ' ')
        .replaceAll(_placeName, '')
        .replaceAll(_roadName, '')
        .replaceAllMapped(_exitNumber, (match) => match[1]!);
    if (_distance.firstMatch(rest) case final match?) {
      final before = rest.substring(0, match.start);
      final meters = _metersOf(match);
      final after = rest.substring(match.end);
      if (match[1] == 'Dans' && meters <= 400) {
        // La fin du tour a son annonce, à l'arrivée.
        if (after == 'fin du tour') return (words: const [], lead: const []);
        lead.add('dans-${_nearest(meters, _near)}');
        rest = after;
      } else {
        // « Dans 1,2 kilomètre, tournez… » : d'abord la distance, puis la
        // manœuvre.
        lead.add('continuez-${_nearest(meters, _far)}');
        rest = after.isEmpty ? '' : 'puis $after';
      }
      if (before.isNotEmpty) {
        final first = codesFor(before);
        if (first == null) return (words: const ['?'], lead: const []);
        return (words: _wordsOf(rest), lead: [...first, ...lead]);
      }
    }
    return (words: _wordsOf(rest), lead: lead);
  }

  static final _tourStep = RegExp(r'^Étape (\d+) sur (\d+)\. .*?(Roulez .*)$');
  static final _searching = RegExp('Roulez doucement et ');
  static final _placeName = RegExp(r' : .*?(?=, sur votre |\.$|$)');
  static final _roadName = RegExp(
    r'( sur (?!votre )|, direction ).*?(?=, puis |\. Tenez |\.?$)',
  );
  static final _exitNumber = RegExp(r'([Pp]renez la sortie) \d\S*');
  static final _distance = RegExp(
    r'(Dans|Continuez pendant) ([\d,]+) (kilo)?mètres?(?:, |\.$|$)',
  );

  static double _metersOf(RegExpMatch match) =>
      double.parse(match[2]!.replaceAll(',', '.')) *
      (match[3] == null ? 1 : 1000);

  static const _near = [
    30, 40, 50, 60, 70, 80, 90, 100, 150, 200, 250, 300, 400, //
  ];
  static const _far = [
    600, 700, 800, 900, 1000, 1500, 2000, 2500, 3000, 4000, 5000, 6000, //
    7000, 8000, 9000, 10000, 12000, 15000, 20000, 25000, 30000, 40000, 50000,
  ];

  static int _nearest(double meters, List<int> known) =>
      known.reduce((a, b) => (a - meters).abs() <= (b - meters).abs() ? a : b);

  static List<String> _wordsOf(String text) => text
      .toLowerCase()
      .replaceAll(RegExp('[.,!:]'), ' ')
      .split(' ')
      .where((word) => word.isNotEmpty)
      .toList();

  static (String, int)? _longestAt(List<String> words, int at) {
    (String, int)? best;
    for (final (code, phrase) in _phrases) {
      if (phrase.length > (best?.$2 ?? 0) &&
          at + phrase.length <= words.length &&
          Iterable<int>.generate(
            phrase.length,
          ).every((index) => phrase[index] == words[at + index])) {
        best = (code, phrase.length);
      }
    }
    return best;
  }

  static final List<(String, List<String>)> _phrases = [
    for (final MapEntry(key: code, value: text) in _texts.entries)
      (code, _wordsOf(text)),
  ];

  static const _maneuvers = {
    'tournez-gauche': 'tournez à gauche',
    'tournez-droite': 'tournez à droite',
    'serrez-gauche': 'serrez à gauche',
    'serrez-droite': 'serrez à droite',
    'franchement-gauche': 'tournez franchement à gauche',
    'franchement-droite': 'tournez franchement à droite',
    'restez-gauche': 'restez à gauche',
    'restez-droite': 'restez à droite',
    'demi-tour': 'faites demi-tour',
    'tout-droit': 'continuez tout droit',
    'rond-point': 'prenez le rond-point',
    'inserez': 'insérez-vous',
    'inserez-gauche': 'insérez-vous à gauche',
    'inserez-droite': 'insérez-vous à droite',
    'bretelle': 'prenez la bretelle',
    'bretelle-gauche': 'prenez la bretelle à gauche',
    'bretelle-droite': 'prenez la bretelle à droite',
    'sortie': 'prenez la sortie',
    'sortie-gauche': 'prenez la sortie à gauche',
    'sortie-droite': 'prenez la sortie à droite',
    'rond-point-1': 'au rond-point prenez la 1re sortie',
    'rond-point-2': 'au rond-point prenez la 2e sortie',
    'rond-point-3': 'au rond-point prenez la 3e sortie',
    'rond-point-4': 'au rond-point prenez la 4e sortie',
  };

  static final Map<String, String> _texts = {
    ..._maneuvers,
    for (final MapEntry(:key, :value) in _maneuvers.entries)
      'puis-$key': 'puis $value',
    'rond-point-5': 'au rond-point prenez la 5e sortie',
    'rond-point-6': 'au rond-point prenez la 6e sortie',
    'rond-point-7': 'au rond-point prenez la 7e sortie',
    'rond-point-8': 'au rond-point prenez la 8e sortie',
    'bout-gauche': 'au bout de la rue tournez à gauche',
    'bout-droite': 'au bout de la rue tournez à droite',
    'bout': 'au bout de la rue continuez',
    'quittez-rond-point': 'sortez du rond-point',
    'demarrez': 'démarrez',
    'continuez': 'continuez',
    'bientot': 'vous arrivez à destination',
    'bientot-gauche': 'vous arrivez à destination sur votre gauche',
    'bientot-droite': 'vous arrivez à destination sur votre droite',
    'arrive': 'vous êtes arrivé',
    'arrive-gauche': 'vous êtes arrivé sur votre gauche',
    'arrive-droite': 'vous êtes arrivé sur votre droite',
    'voie-gauche': 'tenez la voie de gauche',
    'voie-droite': 'tenez la voie de droite',
    'voie-milieu': 'tenez la voie du milieu',
    'voies-gauche': 'tenez les voies de gauche',
    'voies-droite': 'tenez les voies de droite',
    'voies-milieu': 'tenez les voies du milieu',
    'depart': 'le guidage démarre',
    'recalcul': 'recalcul de l’itinéraire',
    'gps-perdu': 'signal gps perdu recherche en cours',
    'cherchez': 'roulez doucement et cherchez une place',
    'explorez': 'roulez doucement et lisez bien les panneaux',
    'fin-du-tour':
        'fin du tour si vous n’avez pas trouvé de place relancez un tour ou '
        'choisissez un parking couvert',
    'fin-exploration':
        'fin du tour si rien ne convient relancez un tour ou choisissez un '
        'parking',
  };
}
