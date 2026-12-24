import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../services/cities/city_feeds.dart';
import '../services/live/live_feeds.dart';

/// Source de données ou service tiers crédité dans « À propos ».
@immutable
class ParkAboutSource {
  const ParkAboutSource({
    required this.name,
    required this.notice,
    required this.url,
  });

  /// Nom à créditer.
  final String name;

  /// Mention demandée par la source : producteur, licence, usage.
  final String notice;

  /// Page de licence ou de référence, toujours en `https`.
  final String url;

  /// Adresse sans protocole. Elle reste affichée en clair, y compris quand
  /// le lien n'est pas cliquable : l'utilisateur peut toujours la recopier.
  String get displayUrl {
    var text = url.replaceFirst(RegExp(r'^https?://'), '');
    if (text.startsWith('www.')) text = text.substring(4);
    return text.replaceFirst(RegExp(r'/$'), '');
  }
}

/// Feuille « À propos, sources et vos données ».
///
/// Contenu d'un `showModalBottomSheet` défilant. Les textes décrivent ce que
/// fait réellement l'app (voir `parking-app/docs/FLUX_DE_DONNEES.md`) : toute
/// évolution des services appelés, de la précision envoyée ou du stockage
/// local doit être répercutée ici.
///
/// [onOpenLink] reçoit une adresse `https`. S'il est nul, les liens sont de
/// simples textes : l'adresse reste lisible, sans cible tactile.
class ParkAboutSheet extends StatelessWidget {
  const ParkAboutSheet({super.key, required this.version, this.onOpenLink});

  /// Version affichée, par exemple « 1.3.0 ».
  final String version;

  /// Ouvre une adresse `https` ; nul : aucun lien n'est cliquable.
  final ValueChanged<String>? onOpenLink;

  static String get summary => tr(
    'ParkRadar montre où se garer autour de votre destination, partout '
    'dans le monde\u00A0: les rues et leurs règles, les parkings et leurs '
    'prix, les bornes de recharge. Puis il vous y guide.',
  );

  static String get disclaimer => tr(
    'Ce sont des indications, pas des garanties\u00A0: aucune place n’est '
    'réservée, et une place annoncée libre peut être prise avant votre '
    'arrivée. La signalisation sur place prévaut toujours.',
  );

  /// Ce qui part de l'appareil et ce qui y reste.
  static List<String> get dataFacts => [
    tr(
      'Pas de compte à créer, pas de publicité, pas d’outil de mesure '
      'd’audience ni de traceur publicitaire dans l’app.',
    ),
    tr(
      'Votre position n’est lue que quand l’app est à l’écran, et pendant un '
      'trajet, même écran verrouillé\u00A0: jusqu’à l’arrivée, ou dès que '
      'vous vous garez. Une fois que vous l’avez autorisée, elle vous situe '
      'sur la carte, vous guide et note où vous êtes garé. Vous êtes suivi '
      'sur cet appareil seulement\u00A0: ce qui en part est dit '
      'ci-dessous.',
    ),
    tr(
      'Votre destination et les rues proposées, arrondies au mètre, sont '
      'envoyées au service d’itinéraire OSRM, exploité par l’association '
      'FOSSGIS, qui indique enregistrer les requêtes dans ses journaux. '
      'Quand un itinéraire part de votre position, elle y est jointe, '
      'arrondie elle aussi, avec votre sens de marche si vous roulez. '
      'Pendant le guidage, le tracé de la route part vers un autre serveur '
      'de la même association, Valhalla, qui rend les limitations de '
      'vitesse et les tunnels. Si vous regardez tout le trajet, il propose '
      'aussi d’autres itinéraires, à partir de votre position.',
    ),
    tr(
      'Votre recherche part vers le service d’adresses de l’IGN et, pour le '
      'reste du monde, vers Photon et Postpass, avec votre région arrondie '
      'à une dizaine de kilomètres pour classer les réponses.',
    ),
    tr(
      'Les coordonnées de votre destination, arrondies à une dizaine de '
      'mètres, partent vers Postpass (et, quand il est en panne ou lent, '
      'puis dans les dix minutes qui suivent, vers dresel.systems aussi), '
      'vers Paris Data si elle est à Paris, et vers la source de la ville '
      'quand elle publie ses places en direct\u00A0; les portions de carte '
      'affichées, vers OpenFreeMap et OpenStreetMap. Comme tout site web, ces services voient l’adresse '
      'IP de votre connexion.',
    ),
    tr(
      'Sont enregistrés sur cet appareil, sans copie chez ParkRadar\u00A0: '
      'l’endroit où vous êtes garé, votre minuteur, vos réglages, vos '
      'lieux et destinations récentes, et un historique de vos guidages '
      '(date, durée, résultat, sans position). Vous pouvez tout effacer '
      'dans Réglages. L’endroit exact où vous êtes garé ne part que si '
      'vous touchez «\u00A0Retrouver ma voiture\u00A0»\u00A0: arrondi au '
      'mètre, avec votre position, il va à ce serveur Valhalla, qui rend le '
      'chemin à pied\u00A0; de même pour une destination rejointe à pied. '
      'La boussole, elle, ne quitte pas votre téléphone.',
    ),
    tr(
      'Partager votre heure d’arrivée ou l’endroit de la voiture, c’est vous '
      'qui le faites, à qui vous voulez. Le lien porte ce lieu et rien '
      'd’autre\u00A0: ni votre position du moment, ni votre nom. '
      'ParkRadar n’en garde aucune trace.',
    ),
    tr(
      'Sur iPhone, ouvrir la fiche d’un parking, d’une borne ou d’une rue '
      'demande à Apple la photo de cet endroit. Votre position n’y est pas '
      'jointe.',
    ),
    tr(
      'Communauté, à Paris seulement\u00A0: pour afficher les signalements '
      'd’autres conducteurs, l’app envoie au serveur de ParkRadar une zone '
      'large autour de votre destination, pas le point exact. Partager '
      'votre stationnement est facultatif et n’est proposé que si ce '
      'service répond\u00A0: l’app envoie alors une zone arrondie '
      'd’environ {from} à {to} et un identifiant aléatoire propre à cette '
      'installation, jamais votre position exacte.',
      {'from': formatDistance(70), 'to': formatDistance(110)},
    ),
  ];

  /// Une ligne par source, avec la mention qu'elle demande.
  static List<ParkAboutSource> get sources => [
    ParkAboutSource(
      name: 'OpenStreetMap',
      notice: tr(
        'Données cartographiques © les contributeurs d’OpenStreetMap, '
        'disponibles sous licence ODbL (Open Database License).',
      ),
      url: 'https://www.openstreetmap.org/copyright',
    ),
    ParkAboutSource(
      name: 'OpenMapTiles',
      notice: tr('Schéma et style des tuiles du fond de carte © OpenMapTiles.'),
      url: 'https://openmaptiles.org/',
    ),
    ParkAboutSource(
      name: 'OpenFreeMap',
      notice: tr(
        'Diffusion du fond de carte vectoriel. En secours, la carte '
        'utilise les tuiles d’OpenStreetMap.',
      ),
      url: 'https://openfreemap.org/',
    ),
    ParkAboutSource(
      name: 'Ville de Paris · Paris Data',
      notice: tr(
        'Stationnement sur voie publique (emplacements, zones tarifaires, '
        'secteurs résidentiels), noms des voies, stationnement en ouvrage, '
        'horodateurs, bornes Belib’, travaux perturbant la circulation, '
        'marchés découverts, secteurs Paris Respire. Ville de Paris, '
        'données lues en direct, sous licence ODbL.',
      ),
      url: 'https://opendata.paris.fr/pages/lalicence/',
    ),
    ParkAboutSource(
      name: 'Ville de Paris · ${tr('Zone à trafic limité')}',
      notice: tr(
        'Jeu «\u00A0Zone à Trafic Limité (ZTL)\u00A0». Ville de Paris, '
        'données lues en direct, sous Licence Ouverte (Etalab).',
      ),
      url: 'https://opendata.paris.fr/explore/dataset/ztl/',
    ),
    ParkAboutSource(
      name: 'Ville de Paris · ${tr('horaires payants')}',
      notice: tr(
        'Jours et heures du stationnement payant repris de la page '
        '«\u00A0Payer son stationnement\u00A0» de paris.fr.',
      ),
      url: 'https://www.paris.fr/pages/payer-son-stationnement-2129',
    ),
    ParkAboutSource(
      name: 'Ville de Paris · ${tr('carte mobilité inclusion')}',
      notice: tr(
        'Règles de stationnement des titulaires de la carte reprises de la '
        'page «\u00A0Le stationnement pour les personnes en situation de '
        'handicap\u00A0» de paris.fr.',
      ),
      url:
          'https://www.paris.fr/pages/le-stationnement-pour-les-personnes-en-situation-de-handicap-7844',
    ),
    ParkAboutSource(
      name: 'IGN · Géoplateforme',
      notice: tr(
        'Recherche d’adresses et de lieux par le service de géocodage de la '
        'Géoplateforme (données BAN et BD TOPO®).',
      ),
      url: 'https://cartes.gouv.fr/cgu/',
    ),
    ParkAboutSource(
      name: 'OSRM · FOSSGIS',
      notice: tr(
        'Itinéraires calculés par le moteur OSRM sur un serveur de '
        'l’association FOSSGIS, à partir des données OpenStreetMap (ODbL).',
      ),
      url: 'https://routing.openstreetmap.de/about.html',
    ),
    ParkAboutSource(
      name: 'Valhalla · FOSSGIS',
      notice: tr(
        'Limitations de vitesse et tunnels le long du trajet, relevés par '
        'les contributeurs d’OpenStreetMap (ODbL). Au volant, seuls les '
        'panneaux de la rue font foi.',
      ),
      url: 'https://valhalla.github.io/valhalla/',
    ),
    ParkAboutSource(
      name: 'Postpass · Geofabrik',
      notice: tr(
        'Rues, règles de stationnement, parkings et bornes du monde entier, '
        'relevés par les contributeurs d’OpenStreetMap (ODbL) et lus par le '
        'service Postpass.',
      ),
      url: 'https://github.com/woodpeck/postpass',
    ),
    ParkAboutSource(
      name: 'Overpass · dresel.systems',
      notice: tr(
        'Secours de Postpass\u00A0: les mêmes données OpenStreetMap (ODbL), '
        'lues par un serveur Overpass tenu en Allemagne.',
      ),
      url: 'https://ovp.dresel.systems/',
    ),
    ParkAboutSource(
      name: 'Photon · komoot',
      notice: tr(
        'Recherche mondiale d’adresses et de lieux, à partir des données '
        'OpenStreetMap (ODbL).',
      ),
      url: 'https://photon.komoot.io/',
    ),
    ParkAboutSource(
      name: tr('Apple Plans'),
      notice: tr(
        'Photos des rues, sur iPhone. Ce sont des photos d’archive, à la '
        'date écrite dessous\u00A0: elles montrent l’endroit, pas les places '
        'libres.',
      ),
      url: 'https://www.apple.com/legal/internet-services/maps/',
    ),
    ParkAboutSource(
      name: tr('Annuaire des villes'),
      notice: tr(
        'Noms et populations des grandes villes tirés de Wikidata (CC0) et '
        'd’OpenStreetMap (ODbL).',
      ),
      url: 'https://www.wikidata.org/wiki/Wikidata:Licensing',
    ),
    ParkAboutSource(
      name: tr('Une erreur sur la carte\u00A0?'),
      notice: tr(
        'OpenStreetMap est une carte collaborative\u00A0: vous pouvez '
        'signaler ou corriger une erreur.',
      ),
      url: 'https://www.openstreetmap.org/fixthemap',
    ),
  ];

  /// Règles de rue publiées par les villes elles-mêmes.
  static List<ParkAboutSource> get streetSources => [
    for (final feed in cityFeeds())
      ParkAboutSource(
        name: feed.source.city,
        notice: [
          '${feed.source.publisher} · ${feed.source.license}',
          ?feed.source.notice,
        ].join('\n'),
        url: feed.source.url,
      ),
  ];

  /// Places libres publiées par les villes et les exploitants.
  static List<ParkAboutSource> get liveSources => [
    for (final feed in liveFeeds)
      ParkAboutSource(
        name: feed.source.place,
        notice: [
          '${feed.source.provider} · ${feed.source.license}',
          ?feed.source.notice,
        ].join('\n'),
        url: feed.source.url,
      ),
  ];

  static List<String> get limits => [
    tr(
      'Les données changent d’une ville à l’autre. Là où la ville ne publie '
      'pas ses règles, elles viennent de contributeurs bénévoles et manquent '
      'dans beaucoup de quartiers\u00A0: l’app le dit alors, et propose les '
      'parkings.',
    ),
    tr(
      'Le temps de recherche n’est estimé qu’à Paris, par un modèle qui n’a '
      'pas encore été vérifié par des relevés de terrain.',
    ),
    tr(
      'Les places libres en direct ne sont connues que dans les parkings et sur '
      'les places équipées de capteurs des villes citées ci-dessus.',
    ),
    tr(
      'Pas de trafic en direct\u00A0: l’heure d’arrivée ne compte pas les '
      'bouchons, et l’itinéraire ne contourne pas les travaux.',
    ),
    tr(
      'Les limitations de vitesse ne sont pas connues partout, et peuvent avoir '
      'changé\u00A0: seul le panneau de la rue compte.',
    ),
    tr(
      'Tarifs et horaires indicatifs\u00A0: le prix affiché sur place ou dans '
      'l’application de paiement fait foi.',
    ),
    tr(
      'Même officielles, les données peuvent être incomplètes ou '
      'anciennes\u00A0: fiez-vous aux panneaux.',
    ),
    tr(
      'Les signalements de la communauté sont des indices de courte durée, '
      'jamais la preuve qu’une place vous attend.',
    ),
  ];

  static String get independenceNote => tr(
    'ParkRadar est une application indépendante\u00A0: ce n’est pas un '
    'service officiel des villes citées, de l’IGN ou d’OpenStreetMap.',
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = context.parkRadarColors.info;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final open = onOpenLink;
    Widget tile(ParkAboutSource source) => _SourceTile(
      key: ValueKey('about-source-${source.url}'),
      source: source,
      onOpen: open == null ? null : () => open(source.url),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListView(
          key: const Key('about-sheet'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            ParkRadarSpacing.md,
            0,
            ParkRadarSpacing.md,
            ParkRadarSpacing.lg,
          ),
          children: [
            // ── 1. L'app ────────────────────────────────────────────────
            Semantics(
              header: true,
              child: Text('ParkRadar', style: theme.textTheme.titleLarge),
            ),
            Text(tr('Version {version}', {'version': version}), style: muted),
            const SizedBox(height: ParkRadarSpacing.sm),
            Text(summary, style: theme.textTheme.bodyMedium),
            const SizedBox(height: ParkRadarSpacing.sm),
            DecoratedBox(
              key: const Key('about-disclaimer'),
              decoration: BoxDecoration(
                color: info.background,
                border: Border.all(color: info.border),
                borderRadius: ParkRadarRadii.control,
              ),
              child: Padding(
                padding: const EdgeInsets.all(ParkRadarSpacing.sm),
                child: Text(
                  disclaimer,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: info.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),

            // ── 2. Vos données ──────────────────────────────────────────
            _SectionTitle(tr('Vos données')),
            for (final fact in dataFacts) _Bullet(fact),

            // ── 3. Sources et licences ──────────────────────────────────
            _SectionTitle(tr('Sources et licences')),
            for (final source in sources) tile(source),
            _SourceGroup(
              key: const Key('about-streets'),
              title: tr('Règles des rues, ville par ville'),
              tiles: [for (final source in streetSources) tile(source)],
            ),
            _SourceGroup(
              key: const Key('about-live'),
              title: tr('Places libres en direct, ville par ville'),
              tiles: [for (final source in liveSources) tile(source)],
            ),

            // ── 4. Limites connues ──────────────────────────────────────
            _SectionTitle(tr('Limites connues')),
            for (final limit in limits) _Bullet(limit),
            const SizedBox(height: ParkRadarSpacing.sm),
            Text(independenceNote, style: muted),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: ParkRadarSpacing.lg,
        bottom: ParkRadarSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ParkRadarSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // La puce est décorative : le lecteur d'écran lit la phrase seule.
          ExcludeSemantics(child: Text('•', style: style)),
          const SizedBox(width: ParkRadarSpacing.xs),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}

/// Sources de même nature, une par ville : repliées, elles laissent lire le
/// reste.
class _SourceGroup extends StatelessWidget {
  const _SourceGroup({super.key, required this.title, required this.tiles});

  final String title;
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(left: ParkRadarSpacing.sm),
      shape: const Border(),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: Text(
        trCount(tiles.length, '{count} source', '{count} sources'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      children: tiles,
    );
  }
}

/// Ligne d'une source : nom, mention, adresse. Avec [onOpen], toute la ligne
/// est une cible tactile d'au moins 48 pt annoncée comme un lien.
class _SourceTile extends StatelessWidget {
  const _SourceTile({super.key, required this.source, this.onOpen});

  final ParkAboutSource source;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final interactive = onOpen != null;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: ParkRadarSizes.minimumTouchTarget,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: ParkRadarSpacing.xs),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(source.name, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    source.notice,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    source.displayUrl,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: interactive
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (interactive) ...[
              const SizedBox(width: ParkRadarSpacing.xs),
              Icon(
                Icons.open_in_new,
                size: ParkRadarSizes.compactIcon,
                color: scheme.primary,
              ),
            ],
          ],
        ),
      ),
    );
    if (!interactive) {
      // Simple texte : les trois lignes sont lues d'un seul tenant.
      return MergeSemantics(child: content);
    }
    return Semantics(
      link: true,
      linkUrl: Uri.parse(source.url),
      label: '${source.name}. ${source.notice}',
      hint: tr('Ouvre {address}', {'address': source.displayUrl}),
      onTap: onOpen,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onOpen,
          borderRadius: ParkRadarRadii.control,
          child: content,
        ),
      ),
    );
  }
}
