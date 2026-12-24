# ParkRadar — flux de données réels

Relevé factuel de ce qui sort de l'appareil, de ce qui y reste, et de ce que
gardent les serveurs. Il sert de base à la feuille « À propos » de l'app, à la
politique de confidentialité et au questionnaire de confidentialité d'Apple.

- **État décrit** : ParkRadar **1.3.0+4**, arbre de travail du 13 novembre
  2026 relu entre 16 h 21 et 16 h 28, **non commité** (dernier commit :
  `bef2f85`, version 1.2.0+3).
- **Numéros de ligne** : ceux de l'arbre de travail au moment du relevé. Le
  nom du symbole est donné à chaque fois ; il prime si le fichier a bougé
  depuis. Empreintes des fichiers relus : § 10.
- **Méthode** : lecture du code, lecture des pages officielles des
  fournisseurs, quelques requêtes en lecture seule. **Aucune capture du trafic
  réseau d'un appareil n'a été faite** : les flux sont déduits du code.

Conventions :

| Marque | Sens |
|---|---|
| **[V]** | vérifié dans le code (fichier, symbole et ligne cités) |
| **[S]** | vérifié à la source officielle le 13/11/2026 (adresse citée) |
| **[O]** | observé par une requête en lecture seule le 13/11/2026 |
| **[C]** | calculé à partir de valeurs vérifiées |
| **[H]** | hypothèse, non vérifiée |

Les chemins sont relatifs à `parking-app/app/` sauf mention contraire.

---

## 0 ter. Mise à jour 1.7.0 (24 décembre 2026) — guidage écran verrouillé

Un seul hôte nouveau appelé par l'app, `valhalla1.openstreetmap.de` (limitations
de vitesse, chemin à pied, autres itinéraires) ; sur iPhone, les photos des rues
passent en plus par Plans d'Apple. Ce qui change [V] :

- **Position en arrière-plan** : pendant un trajet, et seulement alors, la
  position se lit encore écran verrouillé ou derrière une autre app
  (`drivingLocationSettings`, `lib/services/location_service.dart`). L'iPhone
  affiche sa pastille bleue, Android une notification « Trajet en cours ».
  L'autorisation reste « pendant l'utilisation » : l'app ne demande jamais
  « toujours ».
- **Arrêt tout seul** (`_restIfIdle`, `lib/screens/map_screen.dart` ;
  `ParkingDetector.isIdle`, `lib/navigation/parking_detector.dart`) : la lecture
  cesse dès que la voiture est garée, trois minutes après l'arrivée, après un
  quart d'heure sans bouger, ou une demi-heure sans rouler.
- **Écran verrouillé, Dynamic Island, Centre de contrôle** (iPhone ;
  `lib/services/live_status.dart`, `ios/Runner/LiveStatus.swift`,
  `ios/ParkRadarLive`) : la manœuvre, la rue, l'heure d'arrivée, la fin du
  ticket et le repère passent à iOS par ses activités en direct, sans serveur
  ni notification distante. L'heure de fin du dernier ticket montré est gardée
  sur l'appareil (`liveTicketEnd`) : retiré d'un geste, il ne revient pas.
- **Icône de l'app, Siri, recherche de l'iPhone**
  (`ios/Shared/LaunchIntents.swift`, `ios/Runner/LaunchRequests.swift`,
  `MainActivity.kt`) : seul le nom du geste demandé passe à l'app (« retrouver
  ma voiture », « domicile »…), jamais une adresse ni une position.
- **Voiture notée toute seule** (`ParkingDetector`) : quand la voiture s'arrête
  puis que le téléphone s'en éloigne à pied, l'endroit est calculé et gardé
  **sur l'appareil**, au même endroit que lorsqu'on touche « Place trouvée ».
  Rien n'en part, et rien n'est proposé à la communauté dans ce cas.
- **Recalcul** : la demande part dès le premier doute, sans attendre que
  l'écart soit confirmé (`_prepareDetour`,
  `lib/controllers/parking_map_controller.dart`). Elle porte ce que portait déjà
  un recalcul : position au mètre, sens de marche, destination. Les demandes
  s'espacent de 4 s à 2 min.
- **Limitations de vitesse et tunnels** (`RoadRulesService`,
  `lib/services/road_rules_service.dart`) : destinataire nouveau,
  `valhalla1.openstreetmap.de` (moteur Valhalla, association FOSSGIS). Pendant
  le guidage seulement, une demande par itinéraire, puis une tous les 150 km :
  le **tracé de la route** en part, à 5 décimales, donc le point de départ et
  la destination, déjà connus du serveur OSRM de la même association. En-têtes :
  `User-Agent` (hors web) et `X-Client-Id`, l'adresse publique de l'app. La
  réponse reste en mémoire et disparaît avec l'itinéraire. Sans réponse, pas de
  panneau ; on redemande après 30 s. Rien d'autre n'en dépend.
  Conditions lues le 24/12/2026 : usage raisonnable, une demande par seconde ;
  l'exploitant demande aux applications publiées l'en-tête `X-Client-Id` et un
  mot dans les « GitHub Discussions » du projet (**pas encore envoyé**)
  (`https://valhalla.github.io/valhalla/`). La page des conditions de FOSSGIS
  n'a pas pu être lue (accès refusé aux robots).
- **Chemin à pied** (`WalkingRouteService`,
  `lib/services/walking_route_service.dart`) : même serveur Valhalla. Après un
  appui sur « Retrouver ma voiture » seulement, à moins de 5 km : votre position
  du moment et celle de la voiture partent, puis de nouveau si vous vous
  écartez du chemin, au plus une fois toutes les 12 s. La boussole, elle, ne
  quitte pas le téléphone. Sans réponse, la flèche montre la voiture à vol
  d'oiseau.
- **Autres itinéraires** (`RouteOptionsService`,
  `lib/services/route_options_service.dart`) : même serveur Valhalla. En
  touchant « Voir tout l'itinéraire » pendant un guidage, et seulement alors :
  votre position du moment, le sens de marche et l'endroit où vous allez, à
  5 décimales, en partent une fois, deux si tous les chemins sont à péage. Le
  serveur OSRM calcule ensuite chaque chemin retenu (deux demandes en général,
  espacées de 1,1 s). On ne redemande qu'un kilomètre plus loin, s'il n'en
  reste aucun. Sans réponse, l'écran ne montre que l'itinéraire suivi.
- **Photos des rues** (`lib/services/street_photos.dart`,
  `ios/Runner/StreetPhotos.swift` ; iPhone, iOS 16 et plus) : à l'ouverture de
  la fiche d'un parking, d'une borne ou d'une rue, ses coordonnées passent à
  MapKit (`MKLookAroundSceneRequest`), et iOS demande la photo à Apple. **La
  position de l'utilisateur n'y figure pas.** L'image reste en mémoire le temps
  de la fiche. Rien sur Android ni sur le web, rien pour une fiche qu'on n'ouvre
  pas. Les hôtes contactés par iOS et ce qu'Apple conserve n'ont pas été relevés
  [H].
- **Partage** (`lib/models/shared_place.dart`, `_shareArrival` et `_shareCar`
  dans `lib/screens/map_screen.dart`, `ios/Runner/ShareSheet.swift`) : à la
  demande seulement, l'app remet au système un texte et un lien vers
  `/parking/#lieu=…` ou `#voiture=…`, à 5 décimales. Ce qui suit `#` n'est pas
  envoyé au serveur du site par le navigateur. Ni position du moment, ni nom, ni
  suivi. Celui qui ouvre le lien charge les données de cet endroit comme pour
  une destination.
- **Autorisations** : iOS, modes d'arrière-plan `location` et `audio`
  (`ios/Runner/Info.plist`) ; Android, `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_LOCATION` et `WAKE_LOCK`, plus `POST_NOTIFICATIONS`,
  demandée au premier trajet (Android 13 et plus).

---

## 0. Mise à jour 1.5.0 (22 décembre 2026) — toutes les grandes villes

L'app n'est plus limitée à Paris. Le tableau du § 1 est à jour ; les §§ 2 à 10
gardent le relevé de la 1.3.0, complété ici.

### 0.1 Destinataires nouveaux ou changés [V]

| Sujet | Ce qui change | Ce qui sort de l'appareil |
|---|---|---|
| Recherche hors de France | moteur mondial Photon, `photon.komoot.io/api/` (`_askPhoton`, `lib/services/geocoding_service.dart`) | le texte saisi, 7 réponses au plus, la langue (`fr`) et un point de voisinage **arrondi au dixième de degré, environ 11 km**. Si une des cinq premières réponses n'a de nom que dans une écriture étrangère, la même question repart une fois en anglais. Après un échec, Photon n'est plus interrogé pendant 2 minutes. |
| Recherche en France | l'IGN n'est plus limité à Paris (`citycode` retiré) | le point de voisinage n'est plus toujours le centre de Paris : c'est la destination affichée, sinon la dernière position connue, **arrondie au dixième de degré**. À Paris, c'est toujours le centre de la ville. |
| Grandes villes | annuaire embarqué de 7 239 villes (`lib/services/world_city_index.dart`) | rien : la réponse vient de l'appareil |
| Recherche de secours | si Photon ne répond pas et que la ville est connue, lecture d'OpenStreetMap par Postpass (`lib/services/osm_place_search.dart`) | les mots saisis, sans accents ni ponctuation, et **le centre public de la ville**, jamais la position |
| Rues, règles, parkings, bornes | Postpass, `postpass.geofabrik.de/api/interpreter`, **remplace Overpass** (`lib/services/osm_area_service.dart`). Overpass ne sert plus que si `OVERPASS_URL` est renseigné. | une requête par destination : centre à 4 décimales (environ 11 m), carrés de 450 m (rues) et 1 000 m (parkings, bornes) |
| Secours de Postpass (23/12/2026) | si la source est en panne, n'a pas répondu en 4 s, ou a manqué depuis moins de 10 min : serveur Overpass du continent de la destination, `ovp.dresel.systems/api…/interpreter` (`OsmRegion`, `lib/services/osm_region.dart`) | une requête : le même centre à 4 décimales, rayons de 450 et 1 000 m |
| Villes qui publient leurs règles de rue (1.8.0) | `lib/services/cities/`, liste au § 0.1 bis | un rectangle de 400 m de part et d'autre du centre, **arrondi au millième de degré, environ 110 m** : deux adresses du même quartier font la même demande. Los Angeles reçoit ensuite les numéros des places qu'elle a rendues ; Hong Kong envoie l'état de toutes ses places, sans qu'on en désigne une. |
| Places libres des parkings en direct (1.8.0) | `lib/services/live/`, liste au § 0.1 bis | centre à 4 décimales et rayon de 1 500 m, ou le fichier entier de la ville, sans rien de localisé |
| Temps de conduite entre rues | service `table` du même serveur OSRM (`drivingTimes`, `lib/services/routing_service.dart`) | la **destination** et 16 points de rue au plus, à 5 décimales. **La position de l'utilisateur n'y figure pas.** Réponse gardée 1 h en mémoire. |
| Nom officiel des rues de Paris | jeu `denominations-emprises-voies-actuelles` de Paris Data (`lib/services/paris_parking_service.dart`) | centre à 4 décimales |
| Tarifs des deux zones de Paris | jeu des zones tarifaires, lu en entier (`fetchTariffs`) | rien de localisé |
| Ville en 3D | tuiles vectorielles d'OpenFreeMap, `tiles.openfreemap.org` (`lib/scene3d/city_tile_store.dart`), **désormais sur le web aussi** | les numéros des tuiles de zoom 14 (environ 1,6 km de large à Paris) autour de l'endroit regardé et de la destination. Ce qui a manqué est redemandé toutes les 15 s, une tuile à la fois tant que le serveur ne répond pas. Gardées en mémoire, perdues à la fermeture. Le réglage « Ville en 3D » coupe ces demandes. |
| Itinéraire demandé en roulant | même serveur OSRM (`Course`, `lib/models/course.dart` ; `routeOrThrow`) | en plus du reste, le **sens de marche** (degré entier). Le point de départ est alors pris jusqu'à 3 s devant la voiture, calculé sur l'appareil. Si aucune rue ne va dans ce sens, la demande repart une fois sans lui. |
| Recalcul pendant le guidage | après trois mesures hors de l'itinéraire ou à contresens (`_maybeReroute`) | la position du moment, au plus une fois toutes les 10 s (30 s en 1.3.0), de moins en moins souvent si l'écart dure |

Chaque ville n'est contactée **que pour une destination située dans sa zone**.
Tant que l'écran montre un état en direct, il est relu toutes les 2 minutes,
30 fois au plus (`_maxLiveRefreshes`), avec les mêmes paramètres.

### 0.1 bis Serveurs des villes (1.8.0) [V]

`test/data_flow_docs_test.dart` échoue si l'app contacte un serveur de ville
absent de ce tableau ou de la politique de confidentialité.

| Ville | Serveur | Ce qui est lu |
|---|---|---|
| San Francisco | `data.sf.gov` | parcmètres, horaires, tarifs, nettoyage |
| Los Angeles | `data.lacity.org` | parcmètres, capteurs |
| New York | `data.cityofnewyork.us` | panneaux, parcmètres, tarifs |
| Washington | `maps2.dcgis.dc.gov` | règles par trottoir |
| Seattle | `services.arcgis.com` | règles par trottoir |
| Vancouver | `opendata.vancouver.ca` | parcmètres |
| Calgary | `data.calgary.ca` | zones et tarifs |
| Londres | `opendata.camden.gov.uk`, `services1.arcgis.com` | places de Camden ; axes rouges de Transport for London |
| Barcelone | `opendata-ajuntament.barcelona.cat` | tronçons de stationnement réglementé |
| Prague | `mp.iprpraha.cz` | zones payantes |
| Toulouse | `data.toulouse-metropole.fr` | places, horodateurs, zones de tarif ; tarifs des parkings |
| Hong Kong | `portal.csdi.gov.hk`, `resource.data.one.gov.hk`, `api.data.gov.hk` | places de rue et leurs capteurs ; parkings en direct |
| Brisbane | `data.brisbane.qld.gov.au` | parcmètres |
| Perth | `services7.arcgis.com` | places et panneaux |
| Nantes, Strasbourg, Bordeaux, Orléans | `data.nantesmetropole.fr`, `data.strasbourg.eu`, `opendata.bordeaux-metropole.fr`, `data.orleans-metropole.fr` | parkings en direct |
| Lille, Montpellier, Grenoble, Lyon | `data.lillemetropole.fr`, `portail-api-data.montpellier.fr`, `data.mobilites-m.fr`, `download.data.grandlyon.com`, `data.grandlyon.com` | parkings en direct |
| Gand, Bâle, Bologne, Dortmund | `data.stad.gent`, `data.bs.ch`, `opendata.comune.bologna.it`, `open-data.dortmund.de` | parkings en direct |
| Florence, Valence, Brno, Edmonton | `datigis.comune.fi.it`, `geoportal.valencia.es`, `services6.arcgis.com`, `data.edmonton.ca` | parkings en direct |
| Singapour | `api.data.gov.sg`, `data.gov.sg` | parkings en direct, leurs positions |
| Luxembourg, Pays-Bas (téléphones seulement) | `feed.vdl.lu`, `npropendata.rdw.nl` | parkings en direct |
| Bade-Wurtemberg et villes voisines | `api.mobidata-bw.de` | parkings en direct |

### 0.2 Autres changements [V]

- **Ouverture de la carte** : elle s'ouvre sur la voiture garée, sinon sur la
  dernière position que le téléphone connaît déjà (si l'autorisation a été
  donnée), sinon sur le dernier lieu enregistré, sinon sur la plus grande
  ville du pays réglé dans l'appareil (Paris en France). Aucune autorisation
  n'est demandée au lancement, mais les **tuiles de carte de cet endroit** sont
  chargées dès l'ouverture.
- **Point bleu** : si la position est déjà autorisée, elle est lue en continu
  tant que l'app est à l'écran, hors guidage (`_followMe`,
  `lib/screens/map_screen.dart` ; une mesure tous les 5 m,
  `strollingLocationSettings`, `lib/services/location_service.dart`). La
  lecture s'arrête quand l'app quitte l'écran. Rien n'en est envoyé ni
  enregistré ; quand la carte suit le point, les tuiles des lieux traversés
  sont chargées, comme pour tout déplacement de la carte.
- **Communauté** : hors de Paris, aucune requête ne part. Le service refuse
  toute coordonnée hors du rectangle parisien avant l'envoi
  (`_validateReport`, `lib/services/community_service.dart`).
- **Voiture garée** : dans un parking, son nom et son prix sont gardés avec le
  minuteur, sur l'appareil seulement (`ParkedGarage`,
  `lib/services/parking_timer_store.dart`). Hors de Paris, les règles de la rue
  le sont aussi, si elles sont connues (`ParkedCurb`,
  `lib/services/parked_curb.dart`).
- **« Je suis garé »** (`_parkHere`, `lib/screens/map_screen.dart`) : l'endroit
  devient une destination, donc arrondi comme elle avant tout envoi, pour lire
  les règles et les prix de la rue. Il n'entre pas dans les lieux récents.
- **Réglages** : le choix « Ville en 3D » s'ajoute à `app_settings_v1`.
- **Règles rappelées dans l'app** : elles viennent de la ville quand elle les
  publie, des contributeurs d'OpenStreetMap ailleurs. L'app le dit dans chaque
  fiche.
- **Langue** : la recherche mondiale reçoit la langue de l'app quand Photon la
  connaît (français, anglais, allemand).

### 0.3 Vérifié et non vérifié

- **[O]** Le 22/12/2026, avant l'arrivée de la ville en 3D, la version web
  locale a été suivie dans un navigateur sans fenêtre. Destination à Shibuya : `postpass.geofabrik.de` (1 requête) et
  `tile.openstreetmap.org`. Destination à la Bastille : `opendata.paris.fr`,
  `postpass.geofabrik.de`, `router.project-osrm.org`, le serveur Supabase et
  `tile.openstreetmap.org`. Aucun autre hôte, aucune police chargée chez un
  tiers. Depuis, `tiles.openfreemap.org` s'y ajoute.
- **[V]** `test/data_minimization_test.dart` verrouille ces arrondis pour la
  recherche, Postpass, les villes qui publient leurs trottoirs, Paris Data,
  l'itinéraire, les temps de conduite et la communauté ;
  `test/live_cities_test.dart` le fait pour les villes en direct.
- Non vérifié : aucune capture du trafic réseau d'un iPhone ou d'un Android ;
  la durée de conservation des journaux chez Komoot (Photon), Geofabrik
  (Postpass), le LADOT, les villes en direct et MobiData BW.

### 0.4 Limites d'usage de Photon et de Postpass

Pages lues le 22/12/2026 [S].

- **Photon** (`https://github.com/komoot/photon`) : le serveur public est
  offert pour des recherches « very occasional » ; pour le reste, la page
  demande d'installer sa propre instance. Aucune garantie de disponibilité.
- **Postpass** (`https://postpass.geofabrik.de/`) : gratuit, « au mieux », sans
  garantie ni contrat ; l'accès peut être retiré à tout moment. La page demande
  de ne pas envoyer de requêtes en parallèle, de garder les réponses en cache
  et de s'identifier par le `User-Agent`. Une app appelée à devenir populaire
  ne doit s'en servir que pour le développement et les essais. L'app garde
  chaque zone 24 h en mémoire et n'envoie qu'une requête à la fois.
- Aucune des deux pages ne publie de déclaration de confidentialité ni de
  durée de conservation des journaux.
- **dresel.systems**, secours de Postpass (`https://ovp.dresel.systems/`, FAQ et
  mentions légales lues le 23/12/2026) : usage libre, même commercial, sans
  clé ; 4 requêtes à la fois au plus par adresse IP ; prévenir l'exploitant
  avant un usage nettement plus grand ; aucune garantie de service. Journaux :
  adresse IP, heure et requête, 14 jours, à Fürth (Allemagne).
- **Conséquence** : ces deux serveurs conviennent à un usage personnel ou à des
  essais. Une diffusion publique demande des instances propres ou sous
  contrat, à indiquer par `PHOTON_SEARCH_URL` et `POSTPASS_URL` : voir § 8.1.

---

## 0 bis. Mise à jour 1.4.0 (13 novembre 2026, soir)

La suite de ce document décrit la 1.3.0 ; ses numéros de ligne datent de ce
relevé. La 1.4.0 ne contactait **aucun nouvel hôte**. Ce qui changeait :

| Sujet | Ce qui change | Ce qui sort de l'appareil |
|---|---|---|
| Carte « Places » (un repère par emplacement) | lecture plus complète des enregistrements déjà téléchargés de `stationnement-voie-publique-emplacements` (point, régimes `regpri` / `regpar`, `typsta`, numéro de voie, arrondissement, `zoneres`, `datereleve`) — `lib/services/paris_parking_service.dart`, logique dans `lib/services/curb_spot_rules.dart` | rien de plus : même requête qu'en 1.3.0 |
| « Voir les places autour de moi » | sur un toucher explicite, la position actuelle devient la destination (`_showSpotsAroundMe`, `lib/screens/map_screen.dart`) | la position, **arrondie comme toute destination** (4 décimales, environ 11 m) vers Overpass et Paris Data ; elle n'est pas rangée dans les lieux récents |
| Marchés | la requête `marches-decouverts` demande en plus le champ `geo_shape` (emprise) — `_marketFields`, `lib/services/paris_city_data_service.dart` | rien de plus : même filtre, même centre arrondi |
| Alerte marché de la voiture garée | la distance voiture → emprise est calculée **sur l'appareil** au moment de se garer (`ParkedMarket.near`, `lib/services/parking_timer_store.dart`), à partir des marchés déjà chargés autour de la destination | rien : la position de la voiture n'est envoyée nulle part pour ce calcul |
| Rappel « marché » (iOS) | notification locale la veille à 19 h, identifiant `parkradar.market.eve`, programmée sur demande (`ios/Runner/AppDelegate.swift`) | rien : notification locale, aucun serveur |
| Parkings couverts | exploitant, grille complète, page de l'exploitant, lues dans `stationnement-en-ouvrage` ; complément OpenStreetMap par Overpass (`lib/services/osm_parking_service.dart`) | une requête Overpass de plus au choix d'une destination, **même hôte, même centre arrondi à 4 décimales** |

Ce qui reste sur l'appareil en plus (clé `parking_timer_v1`, effacée en
libérant la place ou par « Effacer mes données locales ») : les marchés
proches de la voiture (nom, jours, horaires, distance arrondie au mètre) et
l'heure du rappel « marché » demandé. L'emprise elle-même n'est pas
conservée.

Règles affichées et leur source, vérifiées le 13/11/2026 :

- zones de livraison partagées ouvertes à tous de 20 h à 7 h, le dimanche et
  les jours fériés ; zones à double ligne réservées en permanence ; voies
  rotatives sans tarif résident — Ville de Paris, « FAQ stationnement »
  (`https://www.paris.fr/pages/stationnement-foire-aux-questions-7571`) [S] ;
- zone tarifaire par arrondissement (1er au 11e : zone 1 ; 12e au 20e :
  zone 2) — relevée sur les vingt arrondissements en croisant un emplacement
  de chacun avec le jeu `stationnement-sur-voie-publique-zones-tarifaires`
  [O] ;
- géométrie de l'inventaire : un **point** par emplacement (55 enregistrements
  sur 55 autour de la Bastille) [O] ; l'app pose donc un repère par
  emplacement et n'en dessine pas le tracé.

Parkings privés OpenStreetMap, ce qu'il faut savoir :

- la requête part vers le même hôte Overpass que les rues, avec le même
  centre arrondi ; le service attend sa réponse 3 secondes, puis affiche les
  parkings de la Ville sans elle (`osmPatience`,
  `lib/services/paris_city_data_service.dart`) ; si elle arrive ensuite, une
  unique relecture 15 secondes plus tard la fait apparaître
  (`insightsRetryDelay`, `lib/controllers/parking_map_controller.dart`) ;
- mesure du 13/11/2026 vers 19 h 10 [O] : le serveur public a répondu en 27 à
  44 secondes à trois requêtes (parkings et rues) et par une erreur 502 à une
  quatrième. Ce soir-là, les parkings privés ne se sont donc pas affichés dans
  l'app ; les parkings concédés de la Ville (Indigo, Saemes, SAGS, Q-Park…),
  eux, viennent de Paris Data et s'affichent. Ce serveur public n'offre
  aucune garantie : voir § 8.1.

Non vérifié : aucune capture du trafic réseau d'un appareil ; le rappel
« marché » n'a été observé que sur simulateur iOS (bannière affichée par le
système, journaux SpringBoard) ; l'affichage des parkings privés
OpenStreetMap dans l'app n'a pas été observé (serveur trop lent ce soir-là),
seulement leur lecture sur une réponse réelle enregistrée.

---

## 1. Vue d'ensemble

| # | Destinataire (hôte) | Ce qui part | Quand | Précision |
|---|---|---|---|---|
| 1 | IGN — `data.geopf.fr` | texte de recherche, point de voisinage | à chaque saisie stabilisée de 3 caractères ou plus, en France | texte complet (200 caractères au plus) ; point au dixième de degré, environ 11 km (à Paris : centre de la ville) |
| 1 bis | Photon — `photon.komoot.io` | texte de recherche, point de voisinage | même geste, quand le lieu cherché est ou semble être hors de France | comme l'IGN |
| 2 | Postpass — `postpass.geofabrik.de` | coordonnées de la destination, carrés de 450 et 1 000 m | au choix d'une destination ; recherche de secours | 4 décimales, environ 11 m ; en secours, les mots saisis et le centre de la ville |
| 2 bis | Overpass — `ovp.dresel.systems` | coordonnées de la destination, rayons de 450 et 1 000 m | seulement si Postpass tarde plus de 4 s, ou a manqué depuis moins de 10 min | 4 décimales, environ 11 m |
| 3 | Paris Data — `opendata.paris.fr` | coordonnées de la destination, rayons 250 à 1 200 m | au choix d'une destination à Paris | 4 décimales, environ 11 m |
| 3 bis | Villes en direct — `data.lacity.org`, `data.nantesmetropole.fr`, `data.strasbourg.eu`, `data.stad.gent`, `api.data.gov.hk`, `api.mobidata-bw.de` | coordonnées de la destination, rayons 450 à 1 500 m | au choix d'une destination dans leur zone, puis toutes les 2 min tant que l'état est affiché (30 fois au plus) | 4 décimales, environ 11 m |
| 4 | OSRM — `router.project-osrm.org` | point de départ, points de passage, destination, sens de marche en roulant ; pour les temps de conduite, destination et rues seulement | au choix d'une destination (temps entre rues), aperçu, départ du guidage, recalcul | 5 décimales, environ 1 m ; sens de marche au degré |
| 4 bis | Valhalla — `valhalla1.openstreetmap.de` | tracé de l'itinéraire suivi | au départ du guidage et à chaque nouvel itinéraire, puis tous les 150 km | 5 décimales, environ 1 m |
| 4 ter | Valhalla — même hôte | votre position et la voiture garée, ou la destination | au toucher de « Retrouver ma voiture » ou de « Destination à … » (fiche de la voiture garée), puis si l'on s'écarte du chemin, au plus toutes les 12 s | 5 décimales, environ 1 m |
| 4 quater | Valhalla — même hôte | votre position, le sens de marche et l'endroit où vous allez | au toucher de « Voir tout l'itinéraire » pendant un guidage, à plus d'un kilomètre du but | 5 décimales, environ 1 m ; sens de marche au degré |
| 5 | OpenFreeMap — `tiles.openfreemap.org` | numéros des tuiles affichées | ville en 3D (partout) et fond de carte (iOS, Android) | tuile d'environ 1,6 km au plus fin |
| 6 | OpenStreetMap — `tile.openstreetmap.org` | numéros des tuiles affichées | carte de repli (web, démarrage, panne) | tuile d'environ 50 m au plus fin |
| 7 | Supabase — `xkhsvwqzuzmrvdrghshv.supabase.co` (lecture) | rectangle autour de la destination | au choix d'une destination **à Paris**, puis toutes les 20 s tant que le service répond | rectangle calé sur une grille de 0,001° ; voir § 2.8 |
| 8 | Supabase — même hôte (écriture) | type d'événement, zone arrondie, jeton d'installation | seulement si le service répond **et** si l'utilisateur choisit « Partager la zone » | 3 décimales (cellule d'environ 111 m × 73 m) |
| 9 | App de cartes du téléphone | position de la voiture garée, ou destination | seulement au toucher de « En transports », proposé quand elle est à plus de 5 km | 6 décimales |
| 10 | Navigateur | adresse ouverte | à la demande (liens) | — |

Chaque requête expose en plus l'**adresse IP** de l'appareil à l'hôte contacté
(inhérent à HTTP) et un en-tête `User-Agent` (§ 2.10).

Ce qui **ne part jamais** [V] :

- le suivi continu de la position, sur la carte comme pendant le guidage (tout
  est calculé sur l'appareil ; seul un recalcul renvoie la position du moment
  au service d'itinéraire) ;
- la position exacte de la voiture garée, hors « Retrouver ma voiture »
  (au mètre) et « En transports » ;
- la direction que donne la boussole ;
- les réglages, dont la carte mobilité inclusion ;
- la liste des lieux enregistrés, le minuteur et son repère ;
- l'historique local des guidages ;
- le contenu de la synthèse vocale.

Un test du dépôt verrouille les arrondis et l'arrêt de l'interrogation
communautaire : `test/data_minimization_test.dart`, tous les tests verts le
22/12/2026 [O].

---

## 2. Service par service

### 2.1 Recherche d'adresses — IGN Géoplateforme

> Changé en 1.5.0 : toute la France, voisinage arrondi au dixième de degré ;
> Photon répond pour le reste du monde. Voir § 0.1.

- **Hôte** : `https://data.geopf.fr/geocodage/search` [V] `lib/config.dart`,
  `geocodingSearchUrl` (l. 38-41).
- **Envoyé** [V] `lib/services/geocoding_service.dart`, `search` (l. 63-73) :
  `q` = texte saisi (nettoyé, 200 caractères au plus, l. 37-42),
  `index=address,poi`, `limit=6`, `citycode=75056`, `lat=48.8566`,
  `lon=2.3522`. Ces deux dernières valeurs sont **le centre de Paris, fixe** :
  la position de l'utilisateur n'est pas envoyée.
- **En-têtes** [V] l. 77 : `User-Agent` (§ 2.10), `Accept: application/json`.
- **Quand** [V] `lib/controllers/parking_map_controller.dart`, `search` : dès
  3 caractères (l. 338), après 550 ms sans frappe (l. 279, 356). Les saisies
  intermédiaires partent donc aussi, y compris quand l'utilisateur cherche
  l'adresse de son domicile ou de son travail pour l'enregistrer.
- **Stockage local** : le texte n'est pas enregistré. La destination choisie
  entre dans les « récents » (§ 4).
- **Chez le destinataire** : limite de 50 requêtes par seconde et par IP [S]
  (`https://cartes.gouv.fr/cgu/`, article 3.2). Durée de conservation des
  journaux : **non trouvé à la source**.

### 2.2 Rues — API Overpass (OpenStreetMap)

> Remplacé en 1.5.0 par Postpass. Ce paragraphe ne vaut plus que pour un build
> où `OVERPASS_URL` est renseigné. Voir § 0.1.

- **Hôte** : `https://overpass-api.de/api/interpreter` [V] `lib/config.dart`,
  `overpassUrl` (l. 45-48). Aucun second hôte sans configuration explicite
  (l. 49-54).
- **Envoyé** [V] `lib/services/overpass_service.dart`, `_fetchSegmentsFrom`
  (l. 83-96) : requête POST `data=` contenant
  `way(around:400,<latitude>,<longitude>)`, coordonnées de la **destination**
  **arrondies à 4 décimales** (l. 86), soit environ 11 m × 7 m [C].
- **En-têtes** [V] l. 94 : `User-Agent`.
- **Quand** [V] contrôleur, `selectDestination` (l. 453) : au choix d'une
  destination et à « Réessayer ». Cache en mémoire de 24 h (l. 17), perdu à la
  fermeture de l'app.
- **Chez le destinataire** [S]
  (`https://dev.overpass-api.de/overpass-doc/en/preface/commons.html`) : le
  service « keeps track which (anonymized) user puts which request » et
  rattache en général les requêtes à l'adresse IP ; usage attendu sous environ
  10 000 requêtes et 1 Go par jour.

### 2.3 Inventaire du stationnement — Paris Data

- **Hôte** : `https://opendata.paris.fr/api/explore/v2.1/catalog/datasets`
  [V] `lib/config.dart`, `parisDataBaseUrl` (l. 34-37). Plateforme éditée par
  la Ville de Paris, hébergée par Opendatasoft [S]
  (`https://opendata.paris.fr/terms/terms-and-conditions/`). Le nom de domaine
  pointe vers `parisdata.aws-ec2-eu-1.opendatasoft.com` [O].
- **Envoyé** [V] `lib/services/paris_parking_service.dart`,
  `fetchSpotsOrThrow` (l. 176-184) : jeu
  `stationnement-voie-publique-emplacements` (l. 103), filtre
  `within_distance(geo_shape, geom'POINT(<lon> <lat>)', 400m)`, pagination.
  Coordonnées de la **destination**, **arrondies à 4 décimales** (l. 179-180).
- **En-têtes** [V] l. 188 : `User-Agent`.
- **Quand** : au choix d'une destination située dans Paris (contrôleur
  l. 455-457). Cache en mémoire de 6 h (l. 79).

### 2.4 Données de quartier — Paris Data

- **Envoyé** [V] `lib/services/paris_city_data_service.dart`, `_geomPoint`
  (l. 406-408) : le même point, **arrondi à 4 décimales**, pour neuf jeux
  lancés en parallèle par `fetchInsights` (l. 119-192) :

| Jeu | Filtre | Rayon |
|---|---|---|
| `stationnement-en-ouvrage` | distance | 1 200 m (l. 39) |
| `belib-points-de-recharge-pour-vehicules-electriques-disponibilite-temps-reel` | distance | 500 m (l. 40) |
| `chantiers-perturbants` | distance | 700 m (l. 41) |
| `marches-decouverts` | distance | 400 m (l. 42) |
| `horodateurs-mobiliers` | distance, tri par distance | 250 m (l. 43) |
| `stationnement-sur-voie-publique-zones-tarifaires` | point dans la zone | — |
| `ztl` | point dans la zone | — |
| `secteurs-paris-respire` | point dans la zone | — |
| `stationnement-sur-voie-publique-secteurs-residentiels` | point dans la zone | — |

- **En-têtes** [V] l. 469 : `User-Agent`.
- **Quand** : au choix d'une destination dans Paris (contrôleur l. 450).
  Cache en mémoire de 10 min, 90 s pour Belib' (l. 23-24).
- **Seul point envoyé : la destination.** L'écran ne passe plus la position de
  la voiture garée à ce service : la grille tarifaire de la zone est mémorisée
  au moment de se garer (`lib/screens/map_screen.dart`, `_reportParked`,
  l. 1008 ; `lib/services/parking_timer_store.dart`, champ `tariff`) [V].

### 2.5 Itinéraire — OSRM

> Complété en 1.5.0 par les temps de conduite entre rues, sans la position de
> l'utilisateur, et par le sens de marche en roulant. Le recalcul peut partir
> toutes les 10 s. Voir § 0.1.

- **Hôte** : `https://router.project-osrm.org/route/v1/driving` [V]
  `lib/config.dart`, `osrmDrivingBaseUrl` (l. 55-58). Ce nom est un alias de
  `routing.openstreetmap.de` [O] (résolution DNS du 13/11/2026), serveur
  « owned and operated by FOSSGIS » [S]
  (`https://routing.openstreetmap.de/about.html`).
- **Envoyé** [V] `lib/services/routing_service.dart`, `routeOrThrow`
  (l. 76-95) : la liste des points dans le chemin de l'adresse, **à
  5 décimales** (l. 83-84), soit environ 1,1 m × 0,7 m [C], plus
  `overview=full`, `geometries=geojson`, `continue_straight=false`,
  `steps=true`. Les points sont [V] contrôleur, `_loadRoute` (l. 895) :
  **l'origine**, le milieu de chaque rue de la boucle, la destination.
- **L'origine est la position GPS** dans les cas suivants [V] :
  - départ du guidage : mesure fraîche exigée (`map_screen.dart`,
    `_startGuidance`, l. 613-618) ;
  - guidage direct vers un parking (`_startDirectGuidance`, l. 677 ;
    contrôleur l. 822) ;
  - recalcul : position du moment, au plus une fois toutes les 30 s et après
    trois mesures hors itinéraire (contrôleur, `_maybeReroute`, l. 935-943) ;
  - aperçu : dernière position connue, sinon la destination elle-même
    (`_previewRoute`, l. 608 ; contrôleur l. 799) ;
  - démonstration : dernière position connue si l'utilisateur s'est déjà
    localisé, sinon un point fictif (`_startDemo`, l. 642-650).
- **En-têtes** [V] l. 98 : `User-Agent`.
- **Chez le destinataire** [S] (`https://routing.openstreetmap.de/about.html`,
  rubrique « Privacy ») : « Your request for a route is sent to our server
  […] and is saved in the server log file. » Règles d'usage : « One request
  per second max. », « No scraping, no heavy usage. » Durée de conservation :
  **non lue à la source** (la déclaration de confidentialité de FOSSGIS est
  derrière un contrôle anti-robot).

### 2.6 Fond de carte vectoriel — OpenFreeMap (iPhone)

> En 1.5.0, la ville en 3D lit les mêmes tuiles, sur le web aussi. Voir § 0.1.
> Depuis la 1.8.0, Android ne dessine plus ce fond-ci (il fermait l'app sur les
> téléphones sans Vulkan) : il garde la ville en 3D et le fond du § 2.7.

- **Hôtes** : `https://tiles.openfreemap.org/planet` (description du jeu de
  tuiles) [V] `lib/config.dart`, `vectorTileJsonUrl` (l. 101-104), puis
  l'adresse versionnée qu'elle indique, par exemple
  `https://tiles.openfreemap.org/planet/20261101_080013_pt/{z}/{x}/{y}.pbf` [O].
  Le domaine est servi par Cloudflare [O] ; OpenFreeMap écrit « We may use
  Cloudflare as a CDN » [S] (`https://openfreemap.org/privacy`).
- **Envoyé** [V] `lib/map/vector_base_map_gpu.dart` (l. 44-79) : une lecture
  du descriptif au démarrage (`lib/main.dart`, l. 19), puis les tuiles `z/x/y`
  des zones affichées, zoom 14 au plus (l. 59). Une tuile de zoom 14 couvre
  environ 1,6 km de large à Paris [C].
- **Stockage local** [V] l. 110-111 : cache disque de 14 jours, 60 Mo au plus.
- **Chez le destinataire** [S] (`https://openfreemap.org/privacy`) : « We do
  not store IP addresses in our access logs » ; journaux supprimés après
  7 jours (30 jours au plus après un incident de sécurité) ; pas de cookie.
  Responsable : Hyperknot Software Kft., Hongrie.

### 2.7 Fond de carte de repli — tuiles OpenStreetMap

- **Hôte** : `https://tile.openstreetmap.org/{z}/{x}/{y}.png` [V]
  `lib/config.dart`, `osmStandardTileTemplate` (l. 64-77). Servi par le réseau
  Fastly [O].
- **Quand** [V] `map_screen.dart`, `_vectorRendererActive` (l. 241-245) et
  construction du fond (l. 1594-1625) : sur le web et sur Android (toujours,
  Android depuis la 1.8.0), et sur iPhone tant que le fond vectoriel n'est
  pas prêt (premier affichage,
  démarrage hors ligne, descriptif indisponible) ou avec `MAP_RENDERER=raster`.
- **Envoyé** : tuiles `z/x/y` des zones affichées, zoom 19 au plus (l. 1612).
  Une tuile de zoom 19 couvre environ 50 m à Paris [C] : la zone regardée est
  donc connue finement.
- **Stockage local** : cache disque intégré à `flutter_map`, actif par défaut
  hors web [V] (documentation de `BuiltInMapCachingProvider` dans le paquet).

### 2.8 Communauté, lecture — Supabase

- **Hôte** : `https://xkhsvwqzuzmrvdrghshv.supabase.co/rest/v1/rpc/recent_parking_events`
  [V] `lib/config.dart` (l. 20-27), `lib/services/community_service.dart`,
  `_rpc` et `recentEventsNearOrThrow` (l. 236). L'adresse et la clé publique
  sont **présentes par défaut** : la couche communautaire est interrogée dans
  un build standard (`isRemote`, l. 97-98).
- **Envoyé** [V] `recentEventsNearOrThrow` : `p_min_lat`, `p_max_lat`,
  `p_min_lon`, `p_max_lon` ; `p_max_age_seconds` ; `p_limit=200`. Le centre
  est **d'abord calé sur la grille de 0,001°** (`_quantize`), puis le
  rectangle est construit autour de ce centre arrondi (600 m + une
  demi-cellule, bords ramenés à la grille).
- **Ce que le rectangle laisse deviner** : uniquement la cellule d'environ
  111 m × 73 m qui contient la destination. Deux destinations de la même
  cellule envoient exactement la même requête
  (`test/data_minimization_test.dart`). Correction apportée après le relevé
  de 16 h 34, qui mesurait encore 25 à 87 m en latitude et 27 à 46 m en
  longitude avec l'ancien calcul.
- **En-têtes** [V] l. 100-104 : `apikey` et `Authorization: Bearer` (clé
  publique de l'app), `Content-Type`.
- **Quand** [V] contrôleur : au choix d'une destination (l. 458), puis
  **toutes les 20 secondes** (`_startCommunityPolling`, l. 1076 ;
  `lib/config.dart`, l. 163-166), **que l'utilisateur ait partagé quelque
  chose ou non**. L'interrogation s'arrête après **trois échecs consécutifs**
  pour la destination en cours (`communityFailureLimit`, l. 707 ;
  `_applyCommunityLayer`, l. 606-626 ; `refreshCommunity`, l. 710-745). Avec
  un service absent, trois requêtes partent donc par destination choisie.

### 2.9 Communauté, écriture — Supabase (facultative)

- **Hôte** : `…/functions/v1/report-parking-event` [V]
  `community_service.dart`, `_reportEndpoint` (l. 117-124).
- **Envoyé** [V] `reportOrThrow` (l. 140-176) : `event_type` (`parked` ou
  `freed`), `lat` et `lon` **arrondis à 3 décimales avant l'envoi** (l. 80,
  152-153, 405-406 ; cellule d'environ 111 m × 73 m à Paris [C]),
  `client_token`.
- **Jeton** [V] `_clientToken` (l. 408-421) : 24 octets aléatoires
  (`Random.secure`), créés au premier partage, conservés sous la clé
  `community_client_token_v1` sans date d'expiration. Il ne dérive d'aucun
  identifiant du téléphone. « Effacer mes données locales » le supprime (§ 4).
- **Quand** [V] `map_screen.dart` :
  - le choix n'est **proposé que si la couche communautaire répond**
    (`_chooseParkingSaveMode`, l. 1137-1144 : sans réponse « fraîche », le
    stationnement est mémorisé sur l'appareil, sans dialogue) ;
  - sinon, une boîte de dialogue propose « Annuler », « Sur cet appareil » ou
    « Partager la zone » (l. 1145-1172) ; seul ce dernier choix envoie ;
  - jamais en guidage direct vers un parking (`_reportParked`, l. 988-990) ni
    en démonstration (l. 972-982) ;
  - un événement `freed` part quand l'utilisateur libère sa place, ou repart
    en guidage (`_releaseForNewTrip`, l. 630), uniquement si `parked` avait été
    partagé et confirmé (`_reportFreed`, l. 1041-1060).
- **Ancien chemin** [V] `lib/config.dart`, l. 167-172 : l'écriture directe
  dans la table est désactivée par défaut (`COMMUNITY_LEGACY_FALLBACK=false`).

### 2.10 En-têtes d'identification

| Appels | `User-Agent` | Référence |
|---|---|---|
| IGN, Overpass, Paris Data, OSRM | `ParkRadar/<version> (https://zakariatabout.github.io/parking)` | `lib/config.dart`, `kUserAgent` (l. 204-206) |
| OpenFreeMap | `ParkRadar/<version> (fr.zakariatabout.parkingApp)` (aligné sur `AppConfig.appVersion` après le relevé) | `lib/map/vector_base_map_gpu.dart`, `_userAgent` |
| Tuiles OpenStreetMap | `flutter_map (fr.zakariatabout.parkingApp)` | `map_screen.dart`, `userAgentPackageName` (l. 1611) ; `flutter_map 8.3.1`, `tile_layer.dart:284` |
| Supabase | celui de la bibliothèque HTTP | `community_service.dart`, l. 100-104 |

Aucun de ces en-têtes n'identifie l'utilisateur. Ils identifient l'app et son
éditeur (l'adresse de contact répond bien, code 200 [O]). L'en-tête
d'OpenFreeMap n'a pas suivi : il porte encore « 1.2 » et l'identifiant
Android. Sur le web, l'app n'ajoute pas
cet en-tête (`kIdentity`, 23/12/2026) : le navigateur s'annonce lui-même, et
Safari comme Firefox l'enverraient à part, ce que Paris Data, OSRM, Los Angeles
et Nantes refusent.

### 2.11 Ce qui s'ouvre à la demande

| Geste | Destination | Ce qui est transmis | Référence |
|---|---|---|---|
| « En transports » (voiture à plus de 5 km) | `maps.apple.com` sur iOS, `www.google.com/maps/dir/` ailleurs | **la position de la voiture, à 6 décimales**, comme destination d'un trajet en transports | `map_screen.dart`, `_showFarAway` |
| « Payer », « Tarifs officiels » | `https://www.paris.fr/pages/payer-son-stationnement-2129` | rien | `_openPayment` (l. 1276) ; `lib/services/paris_parking_rules.dart`, `sourceUrl` (l. 19-20) |
| « Règles officielles » (titulaires de la carte mobilité inclusion) | `https://www.paris.fr/pages/le-stationnement-pour-les-personnes-en-situation-de-handicap-7844` | rien | `lib/widgets/park_insights.dart`, l. 484-497 ; `paris_parking_rules.dart`, `disabledPermitSourceUrl` (l. 27-28) |
| Sites d'exploitants de parkings, documents officiels | adresse fournie par Paris Data | rien | `lib/models/city_insights.dart`, l. 167, 786, 820 |
| Liens de la feuille « À propos » | pages de licence et de référence | rien | `lib/widgets/park_about_sheet.dart`, `sources` |

Tous passent par `_openExternalLink` (l. 2437-2444) ou `launchUrl` en mode
application externe. L'app n'ajoute aucun paramètre aux adresses, hormis la
position de la voiture pour le trajet en transports.

---

## 3. Ce que garde le serveur communautaire

### 3.1 Ce que prévoit le code du dépôt

Fichiers `parking-app/supabase/schema.sql` et
`parking-app/supabase/functions/report-parking-event/index.ts`, inchangés
depuis `bef2f85` [V].

| Donnée | Traitement prévu | Référence |
|---|---|---|
| Coordonnées | arrondies de nouveau à 3 décimales côté serveur | `schema.sql:123-124` |
| Jeton d'installation | jamais stocké en clair : empreinte SHA-256 (`reporter_hash`) | `schema.sql:118-121` |
| Adresse IP | lue dans `X-Forwarded-For`, transformée en HMAC-SHA-256 avec un secret serveur, seule l'empreinte est stockée (`reporter_ip_hash`) | `index.ts:62-91, 283` ; `schema.sql:122` |
| Horodatage | exact dans la table privée ; **tronqué à la minute** dans la lecture publique | `schema.sql:17, 283` |
| Lecture publique | cellules agrégées seulement, 15 minutes et 200 groupes au plus, rectangle de 0,1° au plus | `schema.sql:221-314` |
| Table brute | aucun accès pour les rôles `anon` et `authenticated` | `schema.sql:38-45` |
| Limites | 1 événement par 20 s et 30 par heure par installation ; 1 par 2 s et 120 par heure par IP ; 12 par minute et par cellule | `schema.sql:146-190` |
| Conservation | suppression des lignes de plus de **24 heures**, tâche planifiée chaque minute | `schema.sql:316-330, 356-360` |

Le fichier `functions/report-parking-event/README.md` précise que
l'infrastructure Supabase « peut néanmoins traiter des métadonnées réseau
selon sa politique de logs » : cette conservation-là n'est pas maîtrisée par
le code.

### 3.2 Ce qui est réellement déployé [O]

Requêtes en lecture seule, avec la clé publique de l'app, refaites à 16 h 23 :

| Appel | Réponse |
|---|---|
| `POST /rest/v1/rpc/community_backend_health` | **404** (fonction absente) |
| `POST /rest/v1/rpc/recent_parking_events` | **404** (fonction absente) |
| `OPTIONS /functions/v1/report-parking-event` | **404** (fonction absente) |
| `GET /rest/v1/parking_events?select=id&limit=0` | **200**, `[]` |

Lecture : **le schéma du dépôt n'est pas déployé**, et l'ancienne table
`parking_events` répond encore en lecture au rôle anonyme. Le contenu de cette
table n'a pas été lu (limite fixée à 0) et aucune écriture n'a été tentée.

Comportement de l'app 1.3.0 face à cet état [V] :

- la lecture échoue ; l'app l'ignore et cesse d'interroger après trois échecs
  (§ 2.8) ;
- **aucun partage n'est proposé** : le stationnement est mémorisé sur
  l'appareil, sans dialogue (§ 2.9). Rien n'est donc envoyé à la fonction
  d'écriture ;
- aucune des garanties du § 3.1 n'est en service : elles ne vaudront qu'une
  fois le serveur déployé et contrôlé par `verify_backend.sh`.

---

## 4. Ce qui reste sur l'appareil

Stockage `SharedPreferences` (préférences de l'app) :

| Clé | Contenu | Durée | Référence |
|---|---|---|---|
| `active_parking_session_v1` | latitude et longitude de la voiture **à 6 décimales**, heure, indicateur « partagé » | 7 jours, puis effacée à la lecture ; effacée quand la place est libérée | `lib/services/parking_session_store.dart`, l. 41-46 |
| `parking_timer_v1` | heure de fin du ticket, repère libre (120 caractères au plus), grille tarifaire de la zone ou règles de la rue relevées en se garant | jusqu'à la libération de la place | `lib/services/parking_timer_store.dart`, l. 51-63, 103, 114 |
| `ongoing_trip_v1` | arrivée du trajet en cours (coordonnées, nom, et prix si c'est un parking) et heure de départ, pour le reprendre si le téléphone ferme l'app | effacé à la fin du trajet ; 2 h au plus | `lib/services/trip_store.dart` |
| `app_settings_v1` | type de véhicule, **carte mobilité inclusion**, voix coupée, voix choisie et débit, écran de bienvenue déjà vu | sans limite | `lib/services/app_settings_store.dart`, l. 66-70, 103 |
| `saved_places_v1` | domicile, travail, 20 favoris et 8 destinations récentes au plus : libellé, adresse, coordonnées, date du dernier usage | sans limite | `lib/services/saved_places_store.dart`, l. 28 ; `lib/models/saved_place.dart`, l. 131-139, 277-278 |
| `search_outcomes_v1` | par guidage : heure de début, probabilité affichée, heure prévue, issue (trouvé ou abandonné), durée. **Aucune position.** | 500 entrées au plus, sans limite de temps | `lib/services/search_outcome_store.dart`, l. 39-40, 58-65, 91-103 |
| `community_client_token_v1` | jeton aléatoire d'installation | sans limite, créé au premier partage | `lib/services/community_service.dart`, l. 78, 408-421 |
| `probability_calibration_v1` | paramètres de calibration | lue au démarrage ; jamais écrite par l'app | `lib/services/calibration_store.dart`, l. 15 ; `lib/main.dart`, l. 23 |
| `local_parking_events` | signalements locaux, **position non arrondie** | 24 h, 300 au plus ; utilisée seulement si aucune adresse Supabase n'est configurée | `lib/services/local_community_store.dart`, l. 22-23, 63-69 |

Précisions [V] :

- **Destinations récentes** : chaque destination choisie est ajoutée
  automatiquement aux « récents » (`map_screen.dart`, `_rememberRecent`,
  l. 3109). L'utilisateur peut les vider (« Effacer les récents ») ou retirer
  un lieu.
- **Choisir un lieu enregistré** en fait la destination : ses coordonnées
  suivent alors les flux des § 2.2 à 2.5 et 2.8, avec les mêmes arrondis
  (`_goToSavedPlace`, l. 3118). La liste elle-même n'est jamais envoyée.
- **Carte mobilité inclusion** : le réglage ne sert qu'au calcul local des
  emplacements compatibles (`ParkingMapController.setProfile`, l. 644 ;
  `lib/services/parking_eligibility_service.dart`, l. 229) et à l'affichage
  (gratuité, Ticket HANDI). Aucun service réseau ne le lit.
- **Effacement** : Réglages → « Effacer mes données locales »
  (`lib/widgets/park_settings_sheet.dart`, l. 168 ; `map_screen.dart`,
  `_eraseLocalData`, l. 1331-1389) vide la voiture garée, le minuteur et ses
  rappels, les réglages, les lieux, puis **toutes** les préférences de l'app
  (`preferences.clear()`), donc aussi l'historique, le jeton et la
  calibration. Aucun signal « place libérée » n'est envoyé à cette occasion.
  **Le cache des cartes n'est pas vidé** par ce bouton.
- `search_outcomes_v1` n'est lu par aucun écran et n'est jamais envoyé : la
  fonction d'export (`exportJson`, l. 114) n'a aucun appelant.

Autres traces locales : cache des tuiles (§ 2.6, § 2.7), caches en mémoire des
réponses (§ 2.2 à 2.4), perdus à la fermeture.

Synthèse vocale [V] `lib/services/voice_guidance_service.dart` : les phrases
(dont les noms de rue) sont passées au moteur vocal du système par
`flutter_tts`. L'app ne propose ni ne choisit une voix que le système déclare
calculée en ligne (`lib/services/speech_voice.dart`) ; sur Android, sans choix
de l'utilisateur, elle garde la voix réglée dans le téléphone, qui peut l'être
[H].

---

## 5. Autorisations

| Plateforme | Autorisation | Référence |
|---|---|---|
| iOS | position « pendant l'utilisation » uniquement. Ni position permanente, ni mode d'arrière-plan. | `ios/Runner/Info.plist`, l. 35-36 |
| iOS | notifications (alerte et son), demandées au premier réglage d'une fin de ticket. **Notifications locales** : programmées sur l'appareil, aucun enregistrement aux notifications distantes, aucun fichier de droits. | `ios/Runner/AppDelegate.swift`, `ParkingReminders` (l. 44, 62) ; `lib/services/parking_reminder_service.dart`, l. 37-39 |
| Android | `INTERNET`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`. Pas de position en arrière-plan. Les rappels n'y existent pas : seul le compte à rebours dans l'app. | `android/app/src/main/AndroidManifest.xml`, l. 2-4 |

> Changé en 1.5.0 : le texte affiché par iOS cite aussi la recherche, et la
> dernière position connue est relue à l'ouverture si elle est déjà autorisée.
> Voir § 0.2 et `ios/Runner/Info.plist`.
>
> Changé en 1.7.0 : modes d'arrière-plan `location` et `audio`, pour guider
> écran verrouillé. Voir § 0 ter.

Texte affiché par iOS pour la position en 1.3.0 [V] : « ParkRadar utilise votre
position pour calculer votre itinéraire et vous guider : elle est transmise,
arrondie au mètre, au service d'itinéraire. Elle n'est partagée avec la
communauté, sous forme de zone approximative, que si vous le choisissez. » Il
correspond au code (§ 2.5, § 2.9).

La position est demandée [V] `map_screen.dart`, `_requestCurrentLocation`
(l. 572) : bouton « Afficher ma position » (l. 2538-2540), départ d'un guidage
(l. 616, 677), bouton « Place trouvée » ou « Je suis garé » (l. 984, 3289). Le
flux continu n'existe que pendant un guidage (`_startPositionTracking`,
l. 742-756), avec une précision élevée et un pas de 8 m
(`lib/services/location_service.dart`, l. 110-115, 134-138). Rien n'est
demandé au lancement de l'app.

> Changé en 1.5.0 : une fois l'autorisation donnée, un second flux, plus
> économe, fait avancer le point bleu hors guidage. Voir § 0.2.

Le repère saisi par l'utilisateur figure dans le texte des rappels
(`parking_reminder_service.dart`, l. 59) : il peut donc apparaître sur l'écran
verrouillé.

Pas de fichier `PrivacyInfo.xcprivacy` propre à l'app dans `ios/Runner` [V] ;
les extensions `shared_preferences`, `geolocator`, `url_launcher` et
`wakelock_plus` embarquent le leur [V]. Le besoin d'un fichier au niveau de
l'app n'a pas été vérifié [H].

---

## 6. Absences vérifiées

| Point | Constat | Preuve |
|---|---|---|
| Compte utilisateur | aucun : ni inscription, ni connexion, ni e-mail | aucune dépendance d'authentification dans `pubspec.yaml`, l. 30-47 |
| Mesure d'audience, rapports de plantage | aucun kit | les douze dépendances directes sont `cupertino_icons`, `flutter_map`, `latlong2`, `http`, `geolocator`, `shared_preferences`, `url_launcher`, `timezone`, `flutter_tts`, `wakelock_plus`, `vector_map_tiles`, `vector_tile_renderer` — inchangées en 1.3.0 |
| Publicité, identifiant publicitaire | aucun | recherche de `firebase`, `analytics`, `crashlytics`, `sentry`, `admob`, `facebook`, `appsflyer`, `amplitude`, `mixpanel`, `IDFA`, `AppTrackingTransparency`, `NSUserTrackingUsageDescription` dans `pubspec.yaml`, `pubspec.lock`, `lib/`, `ios/Runner`, `ios/Podfile`, le manifeste Android et `web/index.html` : aucune occurrence |
| Notifications distantes | aucune | pas de `registerForRemoteNotifications`, pas de droit `aps-environment` |
| Hôtes contactés | uniquement ceux du § 1 | seules adresses présentes dans `lib/` : celles de `lib/config.dart`, les deux pages de paris.fr, `maps.apple.com`, `www.google.com/maps` et les liens de la feuille « À propos » |

---

## 7. Licences et attributions vérifiées à la source

### 7.1 Ce que demandent les sources

| Source | Licence | Mention demandée | Adresse lue |
|---|---|---|---|
| OpenStreetMap (données) | ODbL : « OpenStreetMap is open data, licensed under the Open Data Commons Open Database License (ODbL) » | « Attribution must be to “OpenStreetMap”. » Les formes « © OpenStreetMap contributors » et « © OpenStreetMap » sont admises. « Attribution must also make it clear that the data is available under the Open Database License ». Sur une carte interactive, dans un coin de la carte ; le lien peut se trouver « in an easily locatable part of the […] application ». | `https://www.openstreetmap.org/copyright` ; `https://osmfoundation.org/wiki/Licence/Attribution_Guidelines` |
| OpenFreeMap (tuiles vectorielles) | projet sous licence MIT ; usage commercial admis | « Attribution is required. […] you must add the following attribution: OpenFreeMap © OpenMapTiles Data from OpenStreetMap ». « You do not need to display the OpenFreeMap part, but it is nice if you do. » | `https://openfreemap.org/` (le descriptif `https://tiles.openfreemap.org/planet` porte la même mention) |
| OpenMapTiles (schéma) | code BSD, schéma et cartographie CC-BY | « Products or services using maps derived from OpenMapTiles schema need to visibly credit “OpenMapTiles.org” or reference “OpenMapTiles” with a link to https://openmaptiles.org/. » Sur une carte électronique, dans un coin de la carte. | `https://github.com/openmaptiles/openmaptiles` |
| Tuiles `tile.openstreetmap.org` | règles d'usage de la fondation | « Show OpenStreetMap licence attribution clearly on the map », typiquement « © OpenStreetMap contributors » ; ne pas la cacher. « Send a clear, unique User-Agent string that names your app » ; « Do not use a library default User-Agent ». « Offline use is not permitted ». « Availability is best-effort: there is no SLA » ; blocage possible sans préavis. | `https://operations.osmfoundation.org/policies/tiles/` |
| Paris Data, neuf jeux (tableau 7.2) | ODbL | « La source devra être mentionnée de la façon suivante : “[Nom de la base de donnée], [Producteur de la base de donnée], [date], sous licence ODbL.” (par exemple, “Eclairage public - Mairie de Paris, 23/02/2018, sous license ODbL”) » | `https://opendata.paris.fr/pages/lalicence/` |
| Paris Data, jeu `ztl` | Licence Ouverte (Etalab) | « mentionner la paternité de l'« Information » : sa source (a minima le nom du « Concédant ») et la date de la dernière mise à jour ». Possible « en indiquant l'adresse (URL) renvoyant vers « l'Information » ». La mention ne doit pas « conférer un caractère officiel à la « Réutilisation » ». | texte de la licence : `https://github.com/etalab/licence-ouverte/blob/master/LO.md` |
| IGN Géoplateforme (géocodage) | « Les données contenues dans les API sont soumises à la licence choisie et renseignée par le Fournisseur de données » ; à défaut, Licence Ouverte Etalab. Le service « s'appuie sur des données BAN, BD TOPO® et Parcellaire Express (PCI) ». | **Aucune formule de mention propre au géocodage : non trouvé à la source.** | `https://cartes.gouv.fr/cgu/` ; `https://cartes.gouv.fr/aide/fr/guides-utilisateur/utiliser-les-services-de-la-geoplateforme/geocodage/` |
| OSRM (logiciel) | BSD à deux clauses | aucune pour le logiciel | `https://project-osrm.org/` |
| Serveur d'itinéraire public | règles de FOSSGIS (extrait en anglais) | « Display the required attribution and display a link to “fix the map”. » « Use a valid user agent ». « One request per second max. » « No scraping, no heavy usage. » | `https://routing.openstreetmap.de/about.html` |
| Ancienne politique du serveur de démonstration OSRM (« still good practice ») | — | « Clearly display appropriate data license attribution (ODbL) and the source of your routes (OSRM). » Accès retirable à tout moment, sans garantie. | `https://github.com/Project-OSRM/osrm-backend/wiki/Api-usage-policy` |
| API Overpass (`overpass-api.de`) | données OpenStreetMap, donc ODbL | environ 10 000 requêtes et 1 Go par jour ; pour une app qui s'en sert de serveur : « only running your own instance sustainably serves your mission ». | `https://dev.overpass-api.de/overpass-doc/en/preface/commons.html` |
| Ville de Paris, pages d'information | — | reprises pour les horaires payants et les règles des titulaires de la carte mobilité inclusion ; la seconde page a été relue le 13/11/2026 et confirme la gratuité en surface, le Ticket HANDI et Handi'Stat | `https://www.paris.fr/pages/payer-son-stationnement-2129` ; `https://www.paris.fr/pages/le-stationnement-pour-les-personnes-en-situation-de-handicap-7844` |

**Non lu à la source** : les conditions d'usage complètes de FOSSGIS
(`https://www.fossgis.de/arbeitsgruppen/osm-server/nutzungsbedingungen/`,
vers lesquelles renvoient Overpass et le serveur d'itinéraire) et sa
déclaration de confidentialité. Les deux pages sont protégées par un contrôle
anti-robot, qui n'a pas été contourné : à lire à la main.

### 7.2 Licence de chaque jeu Paris Data [O]

Champ `metas.default.license` de
`https://opendata.paris.fr/api/explore/v2.1/catalog/datasets/<identifiant>` :

| Identifiant | Titre | Licence | Producteur | Dernière modification |
|---|---|---|---|---|
| `stationnement-voie-publique-emplacements` | Stationnement sur voie publique - emplacements | Open Database License (ODbL) | Direction de la Voirie et des Déplacements - Ville de Paris | 13/11/2026 |
| `stationnement-en-ouvrage` | Stationnement en ouvrage | ODbL | idem | 13/11/2026 |
| `belib-points-de-recharge-pour-vehicules-electriques-disponibilite-temps-reel` | Belib' - Points de recharge pour véhicules électriques - Disponibilité temps réel | ODbL | idem | 13/11/2026 |
| `chantiers-perturbants` | Travaux perturbants la circulation | ODbL | idem | 13/11/2026 |
| `stationnement-sur-voie-publique-zones-tarifaires` | Stationnement sur voie publique - zones tarifaires | ODbL | idem | 24/10/2022 |
| `marches-decouverts` | Marchés découverts | ODbL | Direction de l'Attractivité et de l'Emploi - Ville de Paris | 17/04/2024 |
| `ztl` | Zone à Trafic Limité (ZTL) | **Licence Ouverte (Etalab)** | Direction de la Voirie et des Déplacements - Ville de Paris | 01/04/2025 |
| `secteurs-paris-respire` | Paris Respire - Secteurs | ODbL | idem | 11/11/2026 |
| `stationnement-sur-voie-publique-secteurs-residentiels` | Stationnement sur voie publique - Zones de stationnement résidentiel | ODbL | idem | 02/11/2026 |
| `horodateurs-mobiliers` | Horodateurs - Mobiliers | ODbL | idem | 24/10/2023 |

### 7.3 Ce que l'app affiche, et ce qui reste

Sur la carte [V] `map_screen.dart`, `_attributionLabel` (l. 1811-1813) et
`lib/config.dart` (l. 87-90, 123-128) :

- fond vectoriel : « © OpenMapTiles · © OpenStreetMap · Ville de Paris » ;
- fond de repli : « © contributeurs OpenStreetMap · Ville de Paris ».

La pastille d'attribution ouvre la feuille « À propos » (`_openMapAttribution`
→ `_openAbout`, l. 1417-1429), également accessible depuis Réglages
(`_openSettings`, l. 1316-1319). La feuille
(`lib/widgets/park_about_sheet.dart`) porte une ligne par source, avec lien :
OpenStreetMap et la licence ODbL, OpenMapTiles, OpenFreeMap, les jeux de la
Ville de Paris et leurs licences, les deux pages de paris.fr, l'IGN, OSRM et
FOSSGIS, Overpass, et le lien « fix the map ».

| Exigence | État |
|---|---|
| « © OpenMapTiles » et OpenStreetMap sur la carte | **tenu** |
| Lien vers `openstreetmap.org/copyright` et mention de l'ODbL | **tenu** : dans la feuille, à un appui de la carte |
| Lien vers `openmaptiles.org` | **tenu** : dans la feuille |
| Paris Data : nom du jeu, producteur, date, licence | **tenu sauf la date** : la feuille écrit « données lues en direct ». Lecture stricte : afficher la date de mise à jour de la source. |
| `ztl` : source et adresse du jeu | **tenu** |
| Serveur d'itinéraire : attribution et lien « fix the map » ; OSRM cité | **tenu** |
| IGN cité | **tenu** (aucune formule n'est imposée) |
| En-tête des tuiles OpenStreetMap | **tenu pour l'essentiel** : l'en-tête nomme l'app par son identifiant. Il garde la forme par défaut de `flutter_map` ; un en-tête « ParkRadar/1.3.0 (+adresse de contact) » serait plus net. |

---

## 8. Ce qui reste à faire

### 8.1 Par l'éditeur, hors du code

1. **Serveur communautaire** : soit déployer `supabase/schema.sql` et la
   fonction d'écriture puis obtenir un `verify_backend.sh` vert, soit publier
   sans la communauté (§ 8.2, point 2). Dans les deux cas, **fermer l'ancienne
   table `parking_events`**, qui répond encore en lecture anonyme (§ 3.2).
2. **Journaux des tiers** : durée de conservation non documentée pour l'IGN,
   Opendatasoft, la fondation OpenStreetMap, Supabase et, depuis la 1.5.0,
   Komoot (Photon), Geofabrik (Postpass) et les villes en direct ; déclaration
   de FOSSGIS à lire à la main (§ 7.1).
3. **Services publics sans contrat** : serveur d'itinéraire (« One request per
   second max », « no heavy usage », requêtes journalisées), tuiles de repli
   (blocage possible sans préavis), Photon et Postpass (usage occasionnel ou
   essais seulement : § 0.4). Prévoir un fournisseur sous contrat ou des
   instances propres avant une diffusion large.
4. **Nom** : une app « Park Radar - … » existe déjà sur l'App Store coréen
   (identifiant 6744231809, trouvée par recherche web) ; vérifier la
   disponibilité de « ParkRadar » dans App Store Connect.
5. **Questionnaire d'Apple** : 3 décimales comme 5 décimales valent « position
   précise » (`FICHE_APP_STORE_BROUILLON.md`).
6. **Politique de confidentialité** : compléter et publier
   (`CONFIDENTIALITE_BROUILLON.md`).

### 8.2 Dans le code, si l'éditeur le souhaite

Trois points relevés à 16 h 34 ont été corrigés dans la foulée :

- **Rectangle communautaire** (§ 2.8) : le centre est calé sur la grille
  avant de construire le rectangle ; le serveur ne voit plus que la cellule.
- **Publier sans communauté** : sans service distant configuré
  (`CommunityService.isRemote` faux), le dialogue « Partager la zone » n'est
  plus proposé (`_chooseParkingSaveMode` dans `map_screen.dart`) ; la place
  est mémorisée sur l'appareil seulement.
- **En-tête d'OpenFreeMap** : aligné sur `AppConfig.appVersion` et sur
  l'identifiant réel de l'app.

Restent ouverts :

4. **Date des données de Paris** dans la feuille « À propos » (§ 7.3).
5. **Jeton d'installation** sans expiration : un renouvellement périodique
   limiterait la traçabilité entre signalements (aujourd'hui, seul
   l'effacement manuel le renouvelle).
6. **Cache des cartes** non vidé par « Effacer mes données locales » : à
   ajouter, ou à dire dans le dialogue.

---

## 9. Ce qui n'a pas été vérifié

- Le trafic réel d'un appareil (aucune capture réseau).
- La durée de conservation des journaux chez l'IGN, Opendatasoft, FOSSGIS, la
  fondation OpenStreetMap et Supabase.
- Les conditions complètes et la déclaration de confidentialité de FOSSGIS.
- Le contenu et les droits d'écriture de l'ancienne table `parking_events`.
- Le fonctionnement hors ligne de la synthèse vocale selon le système.
- La région d'hébergement du projet Supabase.
- Le comportement sur appareil des notifications et de la boussole.

---

## 10. Empreintes des fichiers relus

Empreintes `git hash-object` (dix premiers caractères) à 16 h 27. Si un
fichier a changé depuis, ses numéros de ligne sont à revoir.

| Fichier | Empreinte |
|---|---|
| `lib/config.dart` | `76801055ee` |
| `lib/controllers/parking_map_controller.dart` | `076bfd2763` |
| `lib/screens/map_screen.dart` | `207436c07e` |
| `lib/services/community_service.dart` | `66fa22db1c` |
| `lib/services/geocoding_service.dart` | `04b4d75a33` |
| `lib/services/overpass_service.dart` | `8e07acfd9b` |
| `lib/services/paris_parking_service.dart` | `d444736288` |
| `lib/services/paris_city_data_service.dart` | `c7d79ec7b1` |
| `lib/services/routing_service.dart` | `5bd4a2be98` |
| `lib/services/parking_session_store.dart` | `a8ccc8ac63` |
| `lib/services/parking_timer_store.dart` | `d80acb90ea` |
| `lib/services/app_settings_store.dart` | `02baa0a60d` |
| `lib/services/saved_places_store.dart` | `2c3b49237a` |
| `lib/services/search_outcome_store.dart` | `bccc84c76e` |
| `lib/services/parking_reminder_service.dart` | `cc0b53b198` |
| `lib/map/vector_base_map_gpu.dart` | `12026d529c` |
| `lib/widgets/park_insights.dart` | `4ee6df4743` |
| `ios/Runner/Info.plist` | `69fa9f01b6` |
| `ios/Runner/AppDelegate.swift` | `93bc29855c` |
| `pubspec.yaml` | `a0e9199c99` |
