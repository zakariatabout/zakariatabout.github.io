# Application Flutter ParkRadar

Ce dossier contient les cibles web, iOS et Android de ParkRadar. La
documentation d'architecture, de configuration Supabase et de déploiement est
dans le [README du projet](../README.md).

## Démarrage local

```bash
flutter pub get
../prepare_native_deps.sh
flutter analyze --fatal-infos
flutter test
flutter run -d chrome
```

`prepare_native_deps.sh` n'est utile que sur une machine neuve : le moteur de
carte vectorielle compile un outil natif qui télécharge tinygltf à un commit
que le projet amont a rendu injoignable en réécrivant son historique. Le script
pose la même source (empreinte contrôlée) dans le cache pub ; sans lui,
`flutter test` et `flutter build` échouent avec « unable to read tree ». Il
faut `git`, `cmake` et `python3`.

Le projet utilise par défaut :

- Photon (OpenStreetMap) pour la recherche de lieux dans le monde entier, IGN
  Géoplateforme pour les adresses en France, et un annuaire embarqué de 7 239
  villes qui répond sans réseau ;
- Postpass (OpenStreetMap interrogé en SQL) pour les rues, leurs règles de
  stationnement, les parkings et les bornes ; en cas de panne, les serveurs
  Overpass de dresel.systems, un par continent ;
- Paris Data et LADOT (Los Angeles) pour les inventaires officiels de voirie ;
- les flux ouverts des villes qui publient les places libres de leurs
  parkings (liste dans `lib/services/world_city_data_service.dart`) ;
- OSRM pour les itinéraires et les temps de conduite entre rues ;
- Supabase pour des signalements communautaires agrégés et interrogés par
  polling.

Ces services et le fond de carte peuvent être remplacés par `dart-define`,
notamment `PHOTON_SEARCH_URL`, `GEOCODING_SEARCH_URL`, `POSTPASS_URL`,
`OVERPASS_URL`, `OVERPASS_BACKUP_URL`, `PARIS_DATA_BASE_URL`,
`OSRM_DRIVING_BASE_URL`, `MAP_TILE_URL_TEMPLATE` et `MAP_TILE_ATTRIBUTION`. Voir la liste complète dans
[`lib/config.dart`](lib/config.dart).

## Contrats produit à préserver

- Le score initial est un prior heuristique non calibré : ne pas l'afficher
  comme une certitude ou comme une précision mesurée.
- La confiance, la fraîcheur métier, l'intervalle et les versions de prédiction
  doivent rester visibles ; un inventaire ancien n'est jamais qualifié de frais.
- Un régime Paris absent ou ambigu bloque la recommandation et le guidage de
  l'unité concernée ; l'inventaire ne remplace jamais les arrêtés sur place.
- Un signalement communautaire est un signal temporaire, pas la garantie qu'une
  place reste libre.
- La communauté repose sur un polling agrégé, pas sur du « vrai temps réel ».
- Le stationnement est mémorisé localement avant tout partage ; ce partage de
  zone est un choix explicite et ne doit jamais bloquer la fin du guidage.
- Aucune position n'est envoyée plus précise que nécessaire : itinéraire
  au mètre, rues et données de Paris à ~11 m, lecture communautaire sur une
  grille de ~100 m (`test/data_minimization_test.dart` verrouille ces
  arrondis). La position exacte de la voiture garée ne quitte l'appareil que
  sur une action explicite (« Retrouver ma voiture », partage arrondi).
- Le partage communautaire n'est proposé que si le service répond ; les
  relances s'arrêtent après trois échecs.
- Les prix affichés viennent du jeu « zones tarifaires » et les horaires
  payants de paris.fr ; ce sont des estimations au tarif visiteur. Aucune
  limitation de vitesse n'est affichée faute de source fiable.
- Le guidage ne parle jamais de place « garantie » : il conduit vers des
  rues où une place est probable, puis propose un parking couvert.
- `COMMUNITY_LEGACY_FALLBACK` reste à `false` en fonctionnement normal.
- La clé Supabase embarquée doit être publishable ; ne jamais inclure de clé
  `service_role`.

## Supabase

Avant de valider la communauté, suivre
[`../supabase/ROLLOUT.md`](../supabase/ROLLOUT.md) : cron, schéma, secret HMAC et
Edge Function sont indissociables. La RPC d'écriture est privée au
`service_role`; l'app appelle l'Edge Function avec sa seule clé publishable.
La présence des valeurs Supabase par défaut ne prouve pas que le backend
distant est à jour. `../verify_backend.sh` exige un secret de monitoring non
embarqué, traverse un véritable `INSERT` de sonde puis le supprime dans la même
transaction.

## Build web publié

Depuis le dossier parent :

```bash
./build_web.sh
```

Le script valide l'application, compile avec `--base-href /parking/` et copie
le résultat dans le dossier `/parking` du dépôt. Le build doit être vérifié sur
une branche de travail avant toute fusion dans `main`.
