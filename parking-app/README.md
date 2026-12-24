# ParkRadar

ParkRadar est une application Flutter d'aide au stationnement dans les grandes
villes du monde. L'utilisateur saisit une destination, voit les rues où l'on
peut se garer et à quelles conditions, les parkings et les bornes alentour, et
peut lancer un tour de recherche guidé.

Ce que l'app sait dépend de la ville :

| Ville | Règles de rue | Places libres en direct | Difficulté et durée de recherche |
|---|---|---|---|
| Paris | inventaire officiel de la Ville, place par place | bornes Belib' | estimation, non calibrée |
| Los Angeles | parcmètres officiels du LADOT, place par place | capteurs de rue | — |
| San Francisco, New York, Washington, Seattle, Vancouver, Calgary, Londres (Camden et axes rouges), Barcelone, Prague, Toulouse, Hong Kong, Brisbane, Perth | publiées par la ville ; OpenStreetMap là où elle se tait | Hong Kong : capteurs de rue et parkings. Toulouse : tarifs des parkings, sans places libres | — |
| Bordeaux, Nantes, Orléans, Lille, Lyon, Grenoble, Montpellier, Strasbourg, Gand, Bâle, Luxembourg, Bologne, Florence, Valence, Brno, Dortmund, Edmonton, Singapour, Pays-Bas, zone MobiData BW (Bade-Wurtemberg) | OpenStreetMap | parkings | — |
| Partout ailleurs | OpenStreetMap, quand les contributeurs les ont relevées | — | — |

La couverture d'OpenStreetMap varie beaucoup. Part des bordures de trottoir dont
la règle est renseignée, à 450 m autour d'**un seul** point central par ville,
relevé du 22/12/2026 : Berlin 100 %, Mexico 40 %, São Paulo 26 %, New York 17 %,
Los Angeles 10 %, Sydney 10 %, Londres 3 %, Tokyo 1 %, Casablanca, Dubaï et
Mumbai 0 %. Un autre quartier peut donner un autre chiffre. Un tour de rues
n'est proposé qu'à partir de 35 % (ou avec un inventaire officiel) ; en
dessous, l'app dit ce qui manque et montre d'abord les parkings.

L'interface, la voix, les rappels, Siri et la page web existent en français,
anglais (américain et britannique), espagnol (d'Espagne et d'Amérique latine),
allemand, italien et portugais du Brésil. Distances, devises, heures et jours
s'écrivent à la manière du lieu et de la langue. Les traductions n'ont pas
encore été relues par des personnes dont c'est la langue.

Le produit manipule des **estimations**, pas des places garanties : à Paris, le
moteur est un prior heuristique non calibré sur une vérité terrain
représentative ; hors de Paris, aucune difficulté ni durée n'est affichée. Il expose l'incertitude, la fraîcheur et les versions du modèle,
mais sa valeur ne doit pas être présentée comme un pourcentage fiable tant
qu'une calibration supervisée locale n'a pas été validée.

L'étude de faisabilité initiale est dans [ETUDE.md](ETUDE.md). L'audit
stratégique et technique 2026 est dans
[ETUDE_FIABILITE_PRODUIT_2026.md](ETUDE_FIABILITE_PRODUIT_2026.md).

> **État du backend public au 15 juillet 2026 : non conforme au nouveau
> contrat.** Le contrôle `verify_backend.sh` échoue tant que le schéma, le cron,
> les secrets et l'Edge Function décrits ci-dessous ne sont pas déployés. Le
> client conserve toutes ses fonctions locales mais la communauté distante ne
> doit pas être présentée comme opérationnelle avant un contrôle vert.

## Comportement actuellement implémenté

- **Destinations** : le monde entier. Un annuaire embarqué de 7 239 villes
  répond sans réseau dès la frappe ; l'IGN Géoplateforme trouve les adresses et
  les lieux de France, Photon ceux du reste du monde. Si Photon ne répond pas,
  les rues et lieux d'une ville citée sont cherchés dans OpenStreetMap. Un
  appui long sur la carte choisit un point sans rien taper.
- **Noms lisibles partout** : nom français ou anglais, sinon transcription,
  suivi du nom local quand il aide à lire les panneaux. La voix ne prononce
  jamais une écriture étrangère.
- **Une seule lecture d'OpenStreetMap par destination** (Postpass, en SQL) :
  rues et leurs règles, places dessinées, parkings et entrées, bornes.
- **Villes qui publient leurs trottoirs** (`services/cities/`) : chaque source
  est ramenée à la même forme, rattachée à la rue et au côté qu'OpenStreetMap
  dessine, puis lue par le même moteur de règles. Quand deux lignes se
  contredisent, la plus stricte l'emporte ; ce qui ne se lit pas est montré tel
  quel. La fiche nomme l'éditeur et ce qu'il ne publie pas.
- **Rue ou parking** (`services/stay_price.dart`) : pour 1, 2, 4 ou 8 heures,
  le prix de la rue et celui du parking public le moins cher, paliers, plafond
  et minutes gratuites compris. Un tarif ou une durée qui ne se lit pas
  entièrement ne donne aucun total.
- **Règles relevées par OpenStreetMap** (`services/osm_curb_parser.dart`) : gratuit,
  payant, résident, interdit, limité dans le temps, par côté de rue, avec
  horaires et tarif quand ils sont écrits. Les conditions que l'app ne sait pas
  interpréter sont montrées telles quelles, « à vérifier sur place ». Une règle
  absente reste inconnue ; elle n'est jamais lue comme une autorisation.
- **Tour à explorer** : là où ces règles manquent (Casablanca, Tokyo, une bonne
  part de New York), un tour des rues voisines où aller lire les panneaux. Il
  écarte les rues interdites, les grands axes, les ponts et les tunnels, fait
  passer d'abord les rares rues dont la règle est connue, et n'annonce jamais
  une place : numéros gris, « Règle à lire sur place ». Les rues privées ne
  sont chargées nulle part.
- **Heure locale** : toutes les règles sont évaluées à l'heure de la ville
  visée, changements d'heure compris. Chaque rue dit jusqu'à quand elle est
  gratuite ou payante quand la règle le permet. L'heure d'arrivée se choisit
  dans une feuille dédiée ; « demain » se compte alors du jour où on lit, pas
  du jour où on arrive.
- **Réglementation à Paris** : les décisions utilisent des unités dérivées de
  Paris Data ; un way OSM contextuel ne peut pas étendre une autorisation à
  toute une rue. Inventaire paginé, régime interprété comme
  garde-fou conservateur et capacité déclarée utilisée lorsqu'elle existe. Un
  point est converti en court segment technique : ce n'est ni une emprise de
  bordure officielle ni un moteur complet de règles temporelles ou d'arrêtés.
  Une donnée absente ou ambiguë devient `unknown`, jamais une autorisation.
- **Carte « Places », emplacement par emplacement** (bouton « P » de la
  carte, ou « Voir les places autour de moi » sans destination) : chaque
  emplacement de l'inventaire de la Ville devient une pastille — « € »
  payant, « 0 € » gratuit à cet instant, « ×N » nombre de places, icônes PMR,
  livraison, recharge, deux-roues. Filtres Toutes / Gratuites / Payantes /
  PMR / Livraison / Recharge (et Motos en deux-roues), avec le nombre de
  places de chacun. La fiche d'un emplacement donne : payant ou gratuit
  maintenant et jusqu'à quand, prix de la zone tarifaire de la place (zone 1
  du 1er au 11e, zone 2 du 12e au 20e) pour le véhicule réglé, voie mixte ou
  rotative, numéro de voie, disposition, date du relevé, rattachement à un
  marché, puis « Y aller » et « Payer ». Les zones de livraison partagées
  sont montrées ouvertes de 20 h à 7 h, le dimanche et les jours fériés
  (FAQ stationnement de la Ville). C'est un inventaire daté : il dit que la
  place existe, jamais qu'elle est libre, et l'écran le rappelle.
- **Alerte marché** : au moment de se garer, la distance de la voiture à
  l'emprise publiée des marchés proches est mesurée sur l'appareil. La fiche
  « voiture garée » signale le prochain marché à moins de 100 m (« fiez-vous
  aux panneaux », jamais « interdit ») et propose, sur iOS, un rappel la
  veille à 19 h.
  La couche carte distingue payant, gratuit, résident, réservé et interdit par
  couleur et motif ; toucher une ligne ouvre régime, voie, capacité, provenance
  de capacité et date métier de la source.
- **Prédiction** : prior horaire conservateur, intervalle d'incertitude,
  confiance, fraîcheur et versions. Le calibrateur par défaut est l'identité et
  déclare zéro observation supervisée. Les heures sont évaluées dans le fuseau
  IANA `Europe/Paris`, changements été/hiver compris.
- **Tour de recherche** : sélection plafonnée de rues proches, choisies et
  ordonnées avec les vrais temps de conduite entre elles (service `table`
  d'OSRM). Sans réponse de ce service en 3 secondes, le tour s'affiche sans
  durée. À Paris, son score cumulé reste une estimation non calibrée, pas une
  certitude d'obtenir une place ; ailleurs, le tour enchaîne les rues où la
  règle connue permet de se garer : d'abord celles où un capteur voit une place
  libre, puis les rangées les plus fournies à courte distance de marche.
- **Rues, parkings, bornes** : un seul de ces trois points de vue à la fois
  sur la carte et dans la liste, avec les mêmes couleurs partout (vert
  gratuit, bleu payant, violet prix inconnu).
- **Voir l'endroit avant d'y aller** (iPhone, iOS 16 et plus ;
  `ios/Runner/StreetPhotos.swift`) : la fiche d'un parking ou d'une borne montre
  la photo de Plans d'Apple prise devant, souvent son entrée ; celle d'une rue
  s'ouvre pour en lire les panneaux. Rien ne s'affiche là où Apple n'a pas de
  photo. C'est une photo d'archive, et l'app l'écrit : elle ne dit rien des
  places libres.
- **Ville en 3D** (`lib/scene3d/`) : moteur écrit pour ParkRadar, en Dart et
  Canvas, le même sur iPhone, Android et web. Immeubles à leur hauteur, rues,
  eau, parcs et arbres viennent des tuiles OpenFreeMap (OpenStreetMap) ; l'ombre
  et la lumière suivent le soleil de l'endroit pendant le guidage. Une seule
  ville sert partout : accueil, destination, aperçu du trajet, guidage, voiture
  garée. Les arbres sont décoratifs : leur place exacte n'est pas connue. Aucun
  véhicule n'est dessiné le long des trottoirs, pour qu'on n'y lise jamais une
  place libre ou prise. De loin, ou si les tuiles manquent, la carte à plat
  prend le relais ; ce qui a manqué est redemandé toutes les 15 secondes, une
  tuile à la fois tant que le serveur ne répond pas. La ville se coupe dans les
  réglages (« Ville en 3D »).
- **Fiche du bas** : elle suit le doigt entre trois crans, le titre et les
  actions, la moitié de l'écran, ou une longue liste. Faire défiler la liste
  agrandit d'abord la fiche ; toucher la carte la baisse. Les messages se
  posent au-dessus d'elle et ne cachent aucun bouton.
- **Repères** : quand leurs zones sensibles se chevauchent, celui qu'on vise
  répond, pas celui du dessus. Un lecteur d'écran les trouve là où ils se
  voient. Menus, dialogues et libellés du système suivent la langue de l'app.
- **Animations** : courtes, finies, et supprimées si le système demande de
  réduire les animations. À l'arrêt, plus rien ne se redessine.
- **Itinéraire** : route OSRM, étapes de manœuvre structurées. Le suivi retient
  à quel passage du tour on en est, ce qui compte quand le tour repasse par la
  même rue. Un nouvel itinéraire se prépare dès le premier doute et remplace
  l'ancien quand l'écart se confirme ; en roulant, il part dans le sens de la
  marche, trois secondes devant la voiture.
- **Départ sans GPS précis** : si la première position est vague, l'app attend
  au plus cinq secondes une mesure à 45 m près, puis part de la meilleure
  qu'elle ait, jusqu'à 1 km près, et l'écrit (« GPS imprécis, le trajet
  s’ajuste »). Au-delà, elle ne part pas et dit pourquoi.
- **Guidage façon GPS de voiture** : bandeau bleu (flèche de manœuvre
  dessinée, distance, voie, onglet « Puis »), voiture suivie par la caméra dans
  la ville en 3D, flèche peinte sur la chaussée avant chaque virage (en deux
  temps sur un grand rond-point), clignotant, trait d'itinéraire qui s'efface
  derrière soi, compteur de vitesse, heure d'arrivée / durée / distance
  restantes, vue d'ensemble et recentrage. Le parking visé flotte au-dessus de
  la voiture à l'arrivée. L'heure d'arrivée suit la durée de chaque rue, pas la
  distance qui reste.
  Ronds-points avec rang de sortie, virages légers ou serrés, fourches et
  bretelles sont distingués à l'écran et à la voix. À l'approche d'un
  carrefour, le bandeau montre ses voies, celles à prendre en blanc, et la voix
  dit la file à tenir ; sur une bretelle, il donne le numéro de sortie, la
  route et les directions du panneau. Des voies qui contredisent la manœuvre ne
  sont pas montrées. La voix enchaîne deux manœuvres rapprochées (« …, puis
  tournez à gauche »), annonce l'entrée dans chaque rue de la boucle et la fin
  d'itinéraire ; toucher le bandeau la fait répéter.
- **Limitation de vitesse** : le panneau de la rue, là où OpenStreetMap la
  connaît (serveur Valhalla), avec le compteur qui rougit au-dessus. Rien ne
  s'affiche là où elle n'est pas relevée ; seul le panneau de la rue compte.
- **Suite du trajet et partage** : la barre du bas se déplie sur les prochaines
  étapes, l'heure d'arrivée à partager et la voix. Le lien reçu ouvre l'endroit
  dans ParkRadar, sur le web, sans rien installer. La fiche « voiture garée » se
  partage de la même façon.
- **Autres itinéraires** : la vue d'ensemble les montre en gris, avec le temps
  en plus et la présence d'un péage. Toucher le trait ou son étiquette suffit
  pour en changer ; la carte revient aussitôt sur la voiture. Valhalla propose
  les chemins, OSRM les recalcule : le trait gris est exactement ce que l'on
  suivra, et les durées se comparent. En roulant, la carte revient seule sur la
  voiture après quinze secondes, six si un virage approche.
- **Guidage direct** : « Y aller » vers un parking couvert (ou toute cible
  choisie), sans boucle de recherche. En fin de boucle infructueuse, l'app
  propose de refaire un tour ou de rejoindre le parking couvert le plus proche.
- **Mode démonstration** : rejoue un trajet au simulateur pour voir le guidage
  sans rouler. Rien n'est mémorisé ni partagé pendant une démo.
- **Données de quartier à Paris** (Paris Data, chargées en parallèle, jamais
  bloquantes) : tarif visiteur de la zone et coût estimé d'un séjour, parkings
  couverts (exploitant — Indigo, Saemes, SAGS, Q-Park… —, grille de 15 min à
  24 h, tarif moto, places PMR, hauteur, horaires, page de l'exploitant ;
  prix de la première heure affiché sur la carte ; parkings privés
  d'OpenStreetMap ajoutés sans tarif quand il n'est pas publié ; parcs
  réservés aux abonnés signalés et jamais proposés), bornes Belib' en temps
  réel, travaux perturbants, marchés découverts, zone à trafic limité et
  secteurs Paris Respire, secteur résidentiel, horodateurs. Chaque rubrique
  s'ouvre depuis une pastille de la fiche de destination ou un marqueur de la
  carte.
- **Places libres en direct** : seulement là où une source officielle, ouverte
  et datée les publie (voir le tableau d'introduction). Un relevé de plus de
  15 minutes n'est plus montré comme actuel ; l'écran relit la source toutes
  les 2 minutes, pendant une heure au plus.
- **Communauté** (Paris seulement) : signalements `parked` / `freed` récupérés par polling,
  agrégés par cellule de 70–110 m, effet maximal de 12 points et TTL. Le flux
  public tronque l'horodatage à la minute ; la ligne privée garde son heure
  technique jusqu'à sa purge après environ 24 h (moins d'une minute de
  dépassement planifié). Le partage explicite passe par une
  Edge Function limitée par IP ; le mode local reste disponible. Ce n'est ni
  un WebSocket ni une disponibilité « en vrai temps réel ».
- **Session garée** : mémorisation locale indépendante du réseau, à la
  précision du GPS (c'est ce qui permet de retrouver sa voiture) et pendant
  7 jours. Sans signal, en sous-sol surtout, la voiture est notée au dernier
  point connu du trajet s'il a moins de dix minutes, et l'app le dit.
  ParkRadar n'envoie cette position nulle part de lui-même : elle
  ne quitte l'appareil que sur une action explicite (« Retrouver ma voiture »
  l'envoie, au mètre près, au service qui rend le chemin à pied ; « Dire à un
  proche où est garée la voiture » la met dans le lien partagé ; le partage
  communautaire en envoie une version bien plus arrondie). La grille tarifaire de la zone est mémorisée au
  moment de se garer, pour ne pas avoir à la redemander. Repartir en guidage
  libère la place.
- **« Je suis garé »** : un geste depuis l'accueil note la voiture sans avoir
  suivi de trajet ; un appui long sur la carte corrige l'endroit. Les mêmes
  gestes se demandent d'un appui long sur l'icône de l'app, à Siri ou dans la
  recherche de l'iPhone (`lib/services/launch_requests.dart`,
  `ios/Runner/LaunchRequests.swift`, `MainActivity.kt`), et le site les accepte
  dans son adresse (`?demande=park`, `car`, `home`, `work`, `around`).
- **Écran verrouillé** (iPhone, iOS 16.2 et plus) : la prochaine manœuvre, la
  rue et l'heure d'arrivée pendant un trajet, puis « Garé ? » quand la voiture
  est restée derrière ; une fois garé, le compte à rebours du ticket et un
  bouton « Retrouver ». Les mêmes dans la Dynamic Island. « Je suis garé » et
  « Ma voiture » s'ajoutent au Centre de contrôle (iOS 18). L'app décide de ce
  qui s'affiche dans `lib/services/live_status.dart` ; `ios/Runner/LiveStatus.swift`
  le transmet à iOS, `ios/ParkRadarLive` le dessine.
- **Trajet interrompu** : si le téléphone ferme l'app en route, l'accueil
  propose de le reprendre (`lib/services/trip_store.dart`).
- **Fiche « voiture garée »** : depuis quand, à quelle distance, si le
  stationnement est payant en ce moment (et à quel tarif), fin du ticket
  avec compte à rebours et rappels (10 minutes avant, puis à la fin), repère
  libre (« niveau -2, place 214 »), lien vers la page officielle de paiement de
  la Ville de Paris.
  « Me prévenir » règle le rappel avant que la rue redevienne payante ou
  interdite : à Paris, et ailleurs quand la règle de la rue est connue et la
  même des deux côtés (`lib/services/parked_curb.dart`). Dans un parking, la fiche garde son nom et son
  prix au lieu des règles de la rue.
  Les rappels sont des notifications locales : natives sur iOS
  (`ios/Runner/AppDelegate.swift`, canal `parkradar/reminders`) ; sur Android
  et le web, seul le compte à rebours dans l'app existe pour l'instant, et
  l'écran le dit.
- **Bienvenue** : au premier lancement, une feuille en quatre points (ce que
  fait l'app, le guidage, « des estimations, pas des garanties », l'usage des
  données), affichée une seule fois.
- **Retrouver ma voiture** : une grande flèche qui tourne avec le téléphone
  (boussole de l'iPhone, d'Android ou du navigateur), la distance, la prochaine
  rue et des vibrations quand on fait face au bon chemin. La carte tourne avec
  le marcheur ; le chemin suit les rues, les passages et les escaliers (serveur
  Valhalla de FOSSGIS). Sans boussole, l'app attend quelques pas avant de montrer
  une direction. À plus de 5 km, elle montre la voiture et propose les
  transports. La même marche mène du stationnement à la destination.
- **Lieux enregistrés** : Domicile, Travail, favoris (étoile de la fiche de
  destination) et destinations récentes, sur l'appareil uniquement. Un geste
  suffit pour partir vers l'un d'eux (flèche à droite de la ligne) ; glisser
  la ligne vers la gauche le retire, avec « Annuler ».
- **Minimisation des données** : les positions envoyées aux services tiers
  sont arrondies à ce dont ils ont besoin (itinéraire : ~1 m ; rues, règles et
  données des villes : ~11 m ; voisinage d'une recherche : ~11 km ; lecture
  communautaire : rectangle calé sur une
  grille de ~100 m, et arrêt des relances après trois échecs). Le partage
  communautaire n'est proposé que si le service répond. « Effacer mes
  données locales » (Réglages) supprime tout ce que l'app garde sur
  l'appareil. Le détail service par service est dans
  [docs/FLUX_DE_DONNEES.md](docs/FLUX_DE_DONNEES.md).
- **Réglages** : type de véhicule (voiture, deux-roues motorisé, véhicule
  lourd — il détermine le tarif affiché et les emplacements compatibles),
  carte mobilité inclusion, guidage vocal, voix et débit. La voix est celle du
  téléphone, la plus naturelle qui y soit installée ; une voix calculée en
  ligne n'est jamais proposée, elle recevrait le nom des rues où l'on passe.
  Sur iOS, elle passe en mode silencieux et baisse la musique le temps d'une
  annonce. Sur iPhone, l'app peut aussi apporter la sienne, à choisir dans la
  même liste : 128 phrases enregistrées, mises bout à bout. Elle ne dit pas les
  noms de rue, qui restent à l'écran ; une phrase qu'elle n'a pas revient
  entière à la voix du téléphone. Une construction faite sans les
  enregistrements (§ Voix enregistrée) ne la propose pas.
- **Carte** : fournisseur de tuiles et attribution configurables. L'attribution
  doit rester visible et conforme à la licence du fournisseur choisi.

Un inventaire chargé mais ancien ou partiellement non daté reste visible comme
inventaire, avec avertissement explicite et sans devenir « frais ». Seule une
absence de couverture bloque le guidage ; dans tous les cas la signalisation
sur place prévaut.

Le garde-fou Paris Data est **fail-closed** : si l'inventaire est indisponible,
vide ou ambigu, les unités concernées ne peuvent pas être recommandées et le
guidage reste désactivé. Ce choix réduit les faux positifs mais ne certifie pas
la légalité ; la signalisation et les arrêtés sur place prévalent toujours.

## Structure

```text
parking-app/
  ETUDE.md
  ETUDE_FIABILITE_PRODUIT_2026.md
  build_web.sh                    validation + build GitHub Pages
  supabase/schema.sql             RPC, RLS, agrégation, TTL et limites
  supabase/functions/             porte d'écriture Edge sans secret client
  app/
    lib/
      config.dart                 dart-define et valeurs par défaut
      controllers/                état et orchestration de la carte
      models/                     tronçons et estimations auditables
      map/                        repères et calques, à plat et dans la ville
      navigation/                 manœuvres, vitesse, avancée du tour, démo
      scene3d/                    ville en 3D : tuiles, caméra, dessin, conduite
      services/                   données, prédiction, routage, communauté
      screens/                    écrans Flutter
      widgets/                    composants UI accessibles
    test/                         tests unitaires et widgets
```

## Sources et limites

| Source | Usage | Limite à conserver dans le produit |
|---|---|---|
| IGN Géoplateforme | Adresses et lieux de France | Service distant soumis à quota ; l'UI doit conserver son debounce |
| Photon (komoot) | Adresses et lieux du reste du monde | Serveur public pour des recherches occasionnelles ; instance propre exigée au-delà |
| GeoNames, Wikidata | Annuaire embarqué des villes, noms français, fuseaux | Relevé figé dans l'app ; 15 villes de plus de 200 000 habitants sans heure locale sûre |
| OpenStreetMap / Postpass | Rues, sens uniques, règles, places dessinées, parkings, bornes | Données contributives et non exhaustives ; serveur public réservé aux essais et au faible volume |
| LADOT (Los Angeles) | Parcmètres, tarifs, durée maximale, capteurs de rue | Un capteur peut être muet : état daté, écarté s'il est trop vieux |
| SFMTA, NYC DOT, DDOT, SDOT, City of Vancouver, City of Calgary, London Borough of Camden, Transport for London, Ajuntament de Barcelona, IPR Praha, Toulouse Métropole, Transport Department (Hong Kong), Brisbane City Council, City of Perth | Règles et tarifs des rues | Chaque jeu a ses oublis, nommés dans la fiche ; certains sont mis à jour une fois par an ; le panneau fait foi |
| Vingt et une sources en direct (`services/live/live_feeds.dart`) | Places libres des parkings | Relevés datés ; au-delà de 15 minutes, l'état n'est plus montré ; Luxembourg et les Pays-Bas ne répondent pas aux pages web |
| Paris Data — inventaire | Inventaire de régimes et capacités déclarées | Garde-fou incomplet et évolutif ; absence de donnée ≠ stationnement autorisé |
| Paris Data — dénominations des voies | Orthographe officielle des rues de Paris | Confort de lecture : une panne laisse le nom de l'inventaire |
| OSRM | Itinéraire, manœuvres, temps de conduite entre rues | Le serveur public n'est pas un SLA de production ; il ne fournit pas les limitations de vitesse |
| Valhalla (FOSSGIS) | Limitations de vitesse, tunnels, chemin à pied, autres itinéraires | Serveur public à usage raisonnable, une demande par seconde ; l'exploitant demande qu'une application publiée s'annonce sur son forum |
| Apple Plans (iPhone) | Photo d'un parking, d'une borne, d'une rue | Photos d'archive, absentes de nombreuses villes ; jamais un état des places |
| Paris Data — zones tarifaires | Prix marginal de chaque heure visiteur (voiture, deux-roues, véhicule lourd) | Les horaires payants (lundi–samedi 9 h–20 h, hors dimanches et fériés) viennent de paris.fr ; le prix affiché sur place fait foi |
| Paris Data — stationnement en ouvrage | Parkings concédés : exploitant, places, grille tarifaire, horaires, hauteur, page de l'exploitant | Tarifs déclarés par les exploitants, datés ; le nombre de places libres n'est pas publié ; 41 parcs sur 125 sont réservés aux abonnés |
| OpenStreetMap — parkings | Nom, exploitant, capacité, accès, entrées ; à Paris, ceux qui sont hors concession | Données de contributeurs ; presque jamais de tarif (affiché « non publié ») ; une panne n'empêche pas les parkings de la Ville |
| Paris Data — Belib' temps réel | Bornes de recharge libres / occupées | Une borne libre peut être prise avant l'arrivée |
| Paris Data — chantiers perturbants, marchés, ZTL, Paris Respire, secteurs résidentiels, horodateurs | Alertes et repères autour de la destination | Jeux parfois datés (horodateurs : 2024) ; l'itinéraire ne contourne pas les chantiers |
| OpenFreeMap | Ville en 3D (toutes plateformes), fond de carte vectoriel (iPhone) | Les hauteurs viennent d'OpenStreetMap : là où elles manquent, elles sont supposées. L'URL des tuiles est versionnée : elle est lue dans le TileJSON |
| Supabase | Signalements communautaires | Signal indirect et temporaire, jamais preuve qu'une place attend l'utilisateur |

## Configuration de compilation

Toutes les valeurs sont remplaçables sans modifier le code. Les valeurs
ci-dessous sont celles de `app/lib/config.dart`.

| `dart-define` | Valeur par défaut | Rôle |
|---|---|---|
| `GEOCODING_SEARCH_URL` | `https://data.geopf.fr/geocodage/search` | Recherche IGN adresse + lieu, en France |
| `PHOTON_SEARCH_URL` | `https://photon.komoot.io/api/` | Recherche dans le reste du monde |
| `POSTPASS_URL` | `https://postpass.geofabrik.de/api/interpreter` | OpenStreetMap : rues, règles, parkings, bornes, recherche de secours |
| `PARIS_DATA_BASE_URL` | `https://opendata.paris.fr/api/explore/v2.1/catalog/datasets` | Réglementation Paris |
| `OVERPASS_URL` | vide | Une instance Overpass contractuelle ou autohébergée, à la place de Postpass pour les rues, parkings et bornes |
| `OSRM_DRIVING_BASE_URL` | `https://router.project-osrm.org/route/v1/driving` | Routage voiture |
| `ROUTE_OPTIONS_URL` | `https://valhalla1.openstreetmap.de/route` | Autres itinéraires de la vue d'ensemble ; vide = aucun |
| `MAP_RENDERER` | `vector` | Carte à plat : `vector` = fond vectoriel GPU (iPhone) ; `raster` = tuiles image. Le web et Android utilisent toujours le raster |
| `VECTOR_TILEJSON_URL` | `https://tiles.openfreemap.org/planet` | TileJSON lu pour obtenir le gabarit versionné des tuiles (ville en 3D et fond vectoriel) |
| `VECTOR_TILE_URL_TEMPLATE` | vide | Gabarit explicite (fournisseur contractuel) ; vide = résolu depuis le TileJSON |
| `MAP_TILE_URL_TEMPLATE` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | Fond raster (web, repli) |
| `MAP_TILE_URL_TEMPLATE_DARK` | vide | Fond raster sombre dédié ; vide = fond clair assombri par filtre |
| `MAP_TILE_ATTRIBUTION` | `© contributeurs OpenStreetMap` | Attribution visible |
| `ENABLE_SIMULATION` | web et debug : oui ; natif release : non | Affiche « Voir une démo du guidage » |
| `DEBUG_SHORT_TIMER` | `false` | Recette uniquement : ajoute « 1 min » aux durées de ticket pour vérifier un rappel |
| `SUPABASE_URL` | `https://xkhsvwqzuzmrvdrghshv.supabase.co` | API communautaire |
| `SUPABASE_ANON_KEY` | clé publishable ParkRadar | Authentification PostgREST publique |
| `COMMUNITY_LEGACY_FALLBACK` | `false` | Repli temporaire vers l'ancienne table brute ; interdit en fonctionnement normal |
| `COMMUNITY_REPORT_URL` | dérivé de `SUPABASE_URL` | Edge Function d'écriture communautaire |
| `NETWORK_TIMEOUT_SECONDS` | `30` | Timeout des données publiques |
| `OVERPASS_TIMEOUT_SECONDS` | `18` | Timeout d'une lecture d'OpenStreetMap (Postpass ou Overpass) ; à Paris, l'orchestrateur bascule sur Paris Data après son propre budget court |
| `COMMUNITY_TIMEOUT_SECONDS` | `12` | Timeout Supabase |
| `COMMUNITY_EVENT_TTL_MINUTES` | `15` | Âge maximal lu par l'app |
| `COMMUNITY_RETENTION_HOURS` | `24` | Rétention locale ; le serveur purge après 24 h avec un cron chaque minute |
| `COMMUNITY_POLL_INTERVAL_SECONDS` | `20` | Intervalle de polling |
| `PARIS_DATA_MAX_PAGES` | `100` | Garde-fou de pagination |

`NOMINATIM_SEARCH_URL` n'est conservé que pour une migration contrôlée d'un
ancien build. Il ne doit pas être défini pour le build normal : l'API publique
Nominatim n'autorise pas l'autocomplétion intensive.

Deux pièges de fournisseurs, constatés en novembre 2026 et corrigés dans le
code : les fonds CARTO sans clé renvoient désormais une tuile filigranée
« API KEY REQUIRED », et l'URL OpenFreeMap non versionnée
(`…/planet/{z}/{x}/{y}.pbf`) répond 200 avec un corps vide. Le premier n'est
plus un défaut ; le second est évité en lisant le TileJSON.

Le moteur de la carte à plat (`vector_map_tiles` 10, via `flutter_gpu` et
`dart:ffi`) n'existe pas sur le web : il est isolé derrière
`lib/map/vector_base_map.dart` (import conditionnel) pour que `flutter build
web` compile. Android ne s'en sert pas non plus : sans Vulkan, il ferme l'app
(`vectorRendererAvailable`). La ville en 3D n'en dépend pas.

Sous `flutter test`, la ville en 3D n'existe que si le test en donne une
(`MapScreen(scene: …)`) ; `test/support/city.dart` fabrique une ville et son
serveur de tuiles.

Le template de tuiles OSM par défaut convient au développement et aux faibles
volumes, pas à une montée en charge sans accord. En production, fournir un
endpoint contractuel ou autohébergé via `MAP_TILE_URL_TEMPLATE`, avec
`MAP_TILE_ATTRIBUTION` correspondant exactement à sa licence.

## Développement et validation

```bash
cd parking-app/app
flutter pub get
flutter analyze --fatal-infos
flutter test
flutter run -d chrome
```

Le build de livraison requiert aussi Deno pour tester l'Edge Function et
parser la migration PostgreSQL.

Les erreurs, avertissements et remarques d'analyse sont bloquants.
Le nombre de tests n'est volontairement pas figé dans ce document.

Pour vérifier un build identique au site publié :

```bash
cd parking-app
./build_web.sh
```

Le script exécute `flutter pub get`, l'analyse et toute la suite de tests avant
de compiler. Il remplace ensuite le dossier `/parking` à la racine du dépôt par
`app/build/web`. Il ne commit, ne fusionne et ne pousse rien.

## Couche communautaire Supabase

Le schéma sécurisé est un **prérequis**, même si une URL et une clé publishable
sont déjà fournies par défaut :

1. Activer Supabase Cron puis ouvrir le SQL Editor du projet ciblé.
2. Exécuter intégralement [supabase/schema.sql](supabase/schema.sql).
3. Déployer l'Edge Function `report-parking-event` avec son sel HMAC serveur.
4. Vérifier que RLS est active et que `anon` / `authenticated` ne peuvent ni
   lire ni écrire directement `parking_events`.
5. Vérifier que `report_parking_event` est réservée à `service_role`, détenue
   uniquement par l'Edge Function, et que `recent_parking_events` reste lisible
   avec la clé publishable.
6. Conserver `COMMUNITY_LEGACY_FALLBACK=false` pour tous les builds normaux.
7. Exécuter `PARKRADAR_HEALTHCHECK_TOKEN='<secret-monitoring>' \
   ./parking-app/verify_backend.sh` et exiger un résultat vert avant la
   publication. Ce secret de santé n'est jamais compilé dans l'application.
   L'ordre détaillé est documenté dans
   [supabase/ROLLOUT.md](supabase/ROLLOUT.md).

Le SQL quantifie les coordonnées, hache le jeton d'installation, limite les
rafales par installation/IP/cellule, déduplique les auteurs, expose uniquement
des cellules agrégées récentes et planifie chaque minute la purge des lignes de
plus de 24 heures. Le polling applicatif est non chevauchant et ses requêtes
sont annulables. La clé publishable identifie le client mais n'est pas un
secret : limitation au gateway, détection d'anomalies, reçus de session et
attestation d'application restent nécessaires contre les attaques Sybil à
grande échelle.

La CI parse `schema.sql` avec le parseur PostgreSQL et teste l'Edge Function,
mais elle ne remplace pas une exécution Supabase réelle avec `pg_cron`, RLS et
PostgREST. `verify_backend.sh` reste donc une porte de publication obligatoire.

Si l'Edge Function, les RPC, le cron ou les politiques RLS ne sont pas
déployés, la couche communautaire doit échouer proprement ; elle ne doit pas
revenir à la lecture publique de la table brute. Les boutons ne dépendent pas
de la présence de variables de build, car des valeurs publishables sont déjà
configurées par défaut.

## Déploiement GitHub Pages

GitHub Pages sert le dossier racine `/parking` sur
[zakariatabout.github.io/parking](https://zakariatabout.github.io/parking/).
Le workflow attendu est :

1. Créer ou utiliser une branche de travail ; ne pas développer directement
   sur `main`.
2. Implémenter et vérifier localement `flutter analyze --fatal-infos`,
   `flutter test`, puis `./parking-app/build_web.sh` depuis la racine.
3. Tester le dossier généré `/parking` sur la branche de travail, y compris la
   recherche en France et à l'étranger, le fail-closed légal, l'attribution de carte et les RPC
   Supabase.
4. Pour une publication, relancer le build avec
   `PARKRADAR_HEALTHCHECK_TOKEN='<secret-monitoring>' \
   VERIFY_REMOTE_BACKEND=true ./parking-app/build_web.sh` afin de bloquer si
   Supabase n'est pas conforme.
5. Committer la branche seulement lorsque ces validations sont vertes.
6. Fusionner dans `main` après validation fonctionnelle ; `main` est la branche
   publiée. Pousser ensuite `main`.

Ne pas créer de pull request sauf demande explicite et ne jamais pousser un
build cassé sur `main`.

## Mobile

Le projet contient les cibles iOS et Android. Les mêmes limites de vérité
produit, de réglementation et de confidentialité s'appliquent aux builds
mobiles. Une clé publishable Supabase peut être distribuée dans l'app ; une clé
`service_role` ou tout autre secret serveur ne le peut jamais.

La cible minimale iOS est **15.0** (Xcode 27 refuse les cibles inférieures).
Avec Flutter 3.44 et Xcode 27.2, `flutter build ios --simulator` échoue sur la
vérification d'architectures (`lipo -verify_arch arm64 x86_64`) : lancer
plutôt `flutter run -d <udid du simulateur>`, qui ne compile que `arm64`. Les
builds pour appareil réel et `flutter build ipa` ne sont pas concernés.

Le build Android `release` n'utilise jamais la signature de debug : il est non
signé en CI et ne devient distribuable qu'avec un `android/key.properties` et
un keystore de production conservés hors dépôt. Le job iOS valide un build
`--no-codesign`; l'archive App Store exige les certificats et profils réels.

## Voix enregistrée

`app/tool/voix/phrases.txt` liste les phrases, une par ligne, avec leur code.
Pour en changer la voix : un fichier `code.wav` par phrase (24 kHz, mono,
16 bits), puis

```bash
python3 tool/voix/assemble.py <dossier des .wav> assets/voix/femme
```

depuis `app/`. L'outil coupe les silences, égalise le volume et vérifie qu'il
ne manque rien. Il écrit `femme.json`, l'index, qui est dans le dépôt, et
`femme.wav`, le son, qui n'y est pas : git l'ignore, et `pubspec.yaml` ne
l'embarque que sur iPhone, s'il est là. Les enregistrements actuels sont une
voix de synthèse, fabriquée le 23 décembre 2026 avec Muse (Meta) ; le droit de
la diffuser dans une app publique reste à confirmer (voir ci-dessous).

## Portes externes avant publication publique

- déployer le schéma Supabase v4, le cron, l'Edge Function et ses secrets, puis
  obtenir un `verify_backend.sh` vert avec le secret de monitoring ;
- choisir des fournisseurs contractuels ou autohébergés pour la carte, le
  routage (OSRM), OpenStreetMap (Postpass ou Overpass) et la recherche (Photon).
  Les adresses publiques par défaut conviennent aux essais et à un usage
  personnel ; leurs exploitants excluent ou déconseillent une app très
  diffusée (`docs/FLUX_DE_DONNEES.md`, § 0.4) ;
- confirmer par écrit le droit de diffuser la voix enregistrée, ou refaire les
  mêmes phrases avec un comédien ou un outil dont la licence le permet ;
- faire relire les cinq traductions par des personnes dont c'est la langue ;
- publier une politique de confidentialité et des mentions légales avec le
  responsable, les finalités, destinataires, durées, droits et un contact réel,
  puis les rendre accessibles avant le partage et depuis l'application ;
- installer les identités de signature stores et l'attestation d'application ;
- collecter une vérité terrain représentative et franchir les métriques de
  calibration/temps de recherche de l'étude avant toute promesse de précision.
