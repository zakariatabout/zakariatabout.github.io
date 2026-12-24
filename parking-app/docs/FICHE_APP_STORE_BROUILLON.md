# Fiche App Store de ParkRadar — BROUILLON

> Brouillon rédigé pour la **1.3.0**, textes remis à jour pour la **1.8.0**
> (24 décembre 2026) à partir de `FLUX_DE_DONNEES.md`. Rien n'a été saisi
> dans App Store Connect. Les numéros de ligne cités sont ceux de la 1.3.0 ;
> le nom du symbole prime.

Règles suivies pour les textes de fiche :

- aucune promesse de place garantie ; les estimations sont dites telles ;
- aucun chiffre de précision ou de réussite : l'app n'en mesure aucun
  (calibrateur « identité », zéro observation supervisée) ;
- aucun nom de marque ou d'app tierce ;
- chaque fonction citée existe dans le code de la 1.8.0 (tableau en fin de
  section 1) ;
- ce qui ne vaut que pour certaines villes est dit comme tel.

Limites de longueur relevées chez Apple le 13/11/2026 :

| Champ | Limite | Source |
|---|---|---|
| Nom | 2 à 30 caractères | `https://developer.apple.com/help/app-store-connect/reference/app-information/app-information` |
| Sous-titre | 30 caractères | même page |
| Texte promotionnel | 170 caractères | `https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information` |
| Description | 4 000 caractères, texte brut | même page |
| Mots-clés | **100 octets** (et non 100 caractères) ; chaque mot de plus de deux caractères ; ne pas répéter le nom de l'app ; « Names of other apps or companies aren't allowed » | même page |
| Nouveautés | 4 000 caractères ; champ **absent pour la première version** d'une app | même page |

Les décomptes ci-dessous sont en caractères, et en octets UTF-8 pour les
mots-clés.

---

## 1. Textes

### Nom — 9 caractères sur 30

```
ParkRadar
```

À vérifier dans App Store Connect : la disponibilité du nom. Une recherche web
du 13/11/2026 fait apparaître une app coréenne intitulée « Park Radar - … »
(identifiant 6744231809) ; l'unicité exacte du nom « ParkRadar » n'a pas été
testée.

### Sous-titre — 30 caractères sur 30

```
Se garer en ville, rue par rue
```

Variante : « Où se garer, dans le monde » (26).

### Texte promotionnel — 147 caractères sur 170

```
Indiquez où vous allez, à Paris ou ailleurs dans le monde. ParkRadar montre les rues où l’on peut se garer, à quel prix, et vous y guide à la voix.
```

### Description — 3 991 caractères sur 4 000

```
ParkRadar vous aide à vous garer en ville, à Paris comme à l’étranger.

Indiquez votre destination. L’app montre autour d’elle les rues où le stationnement est permis, gratuit ou payant à l’heure où vous arrivez, les parkings et les bornes de recharge, puis vous guide à la voix.

CE QUE FAIT PARKRADAR

• Une recherche mondiale : adresses, lieux, grandes villes, avec des noms lisibles quelle que soit l’écriture.
• Les règles, rue par rue : gratuit, payant, réservé, interdit, durée limitée, à l’heure locale de la ville. Quinze grandes villes les publient elles-mêmes, dont Paris, Londres, New York, San Francisco, Barcelone et Hong Kong ; ailleurs, elles viennent des contributeurs d’OpenStreetMap.
• Rue ou parking : pour le temps que vous restez, le moins cher des prix publiés.
• Un tour de recherche : un parcours par les rues où vous pouvez vous garer, selon les vrais temps de conduite.
• Une ville en 3D : immeubles en relief, lumière du jour ou de la nuit, votre voiture et votre trajet au milieu des rues.
• Un guidage de type GPS : flèche de manœuvre, distance, voies à prendre, flèche peinte sur la chaussée avant chaque virage, voix en six langues, limitation de vitesse là où elle est connue, nouvel itinéraire dès que vous en sortez.
• D’autres itinéraires en vue d’ensemble, avec le temps en plus et les péages : touchez-en un pour le suivre.
• Les parkings : entrée, tarif, hauteur et horaires quand ils sont publiés, et le guidage pour y aller. Dans les villes qu’Apple a photographiées, vous voyez l’endroit avant de partir.
• Les places libres en direct là où la ville les publie : parkings d’une vingtaine de villes et régions, de Bordeaux à Singapour ; capteurs de rue à Los Angeles ; bornes de recharge à Paris.
• Votre voiture en mémoire : un geste, « Je suis garé », et l’app retient où elle est, si la rue est payante et jusqu’à quand ; une flèche vous y ramène à pied. Demandez-le aussi à Siri, ou d’un appui long sur l’icône.
• Le trajet sans ouvrir l’app : la prochaine manœuvre, la distance et l’heure d’arrivée restent sur l’écran verrouillé et dans la Dynamic Island.
• Vos proches : envoyez votre heure d’arrivée ou l’endroit de la voiture ; le lien s’ouvre sans rien installer.
• La fin du ticket : un compte à rebours sur l’écran verrouillé, un rappel dix minutes avant puis à l’échéance, et un repère libre pour l’étage ou le numéro de place.
• Vos lieux : domicile, travail, favoris et destinations récentes.
• Votre véhicule : voiture, deux-roues motorisé ou véhicule lourd, avec la prise en compte de la carte mobilité inclusion.

À PARIS, EN PLUS

• Chaque emplacement recensé par la ville a son repère sur la carte, avec le tarif de sa zone et ses horaires.
• Une estimation de la difficulté à trouver une place, selon l’heure d’arrivée.
• Travaux, marchés et zones à circulation restreinte autour de votre destination.

CE QUE PARKRADAR NE FAIT PAS

• Il ne garantit aucune place. Hors des capteurs cités plus haut, il ne sait pas si une place précise est libre. La difficulté affichée à Paris est une estimation, pas encore vérifiée sur le terrain.
• Il ne connaît pas les règles de toutes les rues : dans certaines villes, elles sont peu renseignées. L’app le dit et propose alors les parkings.
• Il ne connaît pas le trafic en direct et ne contourne pas les travaux : l’heure d’arrivée ne compte pas les bouchons.
• Il ne paie pas le stationnement à votre place. Les tarifs et les horaires sont indicatifs : ce qui est affiché sur place fait foi.

La signalisation sur place prévaut toujours. Ne manipulez pas votre téléphone en conduisant.

VOS DONNÉES

• Pas de compte, pas de publicité, pas de traceur.
• Votre position n’est utilisée que lorsque l’app est à l’écran ou qu’un trajet est en cours, pour vous situer, chercher près de vous, calculer l’itinéraire et vous guider.
• Ce que l’app mémorise reste sur votre téléphone et s’efface depuis les réglages.

Les sources de données et leurs licences sont dans l’app, rubrique « À propos ».
```

Ligne à ajouter sous « VOS DONNÉES » **seulement si le service communautaire
est déployé et vérifié** (164 caractères) :

```
• Si vous le souhaitez, vous pouvez signaler aux autres conducteurs la zone où vous vous garez : seule une zone arrondie est partagée, jamais votre position exacte.
```

### Mots-clés — 95 caractères, 95 octets sur 100

```
stationnement,parking,place,garer,rue,ville,voiture,guidage,gps,tarif,horodateur,borne,recharge
```

Treize mots, sans accent (un caractère accentué compte deux octets), sans le
nom de l'app, sans nom d'app ou de société.

### Nouveautés de la 1.8.0 — 812 caractères sur 4 000

```
• ParkRadar parle français, anglais, espagnol, allemand, italien et portugais, à l’écran comme à la voix. Miles, dollars, livres, heures : tout s’écrit comme là où vous êtes.
• Les règles de rue publiées par quinze grandes villes : Paris, Londres, Barcelone, Prague, Toulouse, New York, Washington, San Francisco, Los Angeles, Seattle, Vancouver, Calgary, Hong Kong, Brisbane et Perth. Chaque fiche dit d’où vient la règle et ce que la ville ne publie pas.
• Rue ou parking ? Pour le temps que vous restez, l’app compare les prix publiés et montre le moins cher.
• Les places libres des parkings en direct dans une vingtaine de villes et régions, de Bordeaux à Singapour.
• Le nettoyage des rues, là où la ville publie ses jours.
• Une rue où il est interdit de se garer n’est plus jamais annoncée « autorisée ».
```

### Nouveautés de la 1.7.0 — 1 244 caractères sur 4 000

```
• Un guidage plus vif : la voiture s’affiche là où elle est vraiment, et le nouvel itinéraire est prêt dès que vous manquez un virage.
• Écran verrouillé et Dynamic Island : la prochaine manœuvre, la distance et l’heure d’arrivée, sans rouvrir l’app. La voix continue aussi.
• Tunnels : la voiture continue d’avancer sans GPS, et l’app vous dit que sa position est estimée.
• Limitation de vitesse là où elle est connue, et compteur qui rougit au-dessus.
• Heure d’arrivée plus juste, calculée rue par rue.
• Autres itinéraires en vue d’ensemble : le temps en plus, les péages, et un geste pour en changer.
• La suite du trajet se déplie sous le pouce, avec toutes les étapes.
• Partagez votre heure d’arrivée ou l’endroit de la voiture. Le lien s’ouvre sans rien installer.
• « Je suis garé » d’un geste, depuis l’accueil, l’icône, Siri ou le Centre de contrôle. Si vous oubliez, l’app remarque que la voiture est restée et vous le demande.
• Retrouvez votre voiture avec une grande flèche qui tourne avec le téléphone, rue par rue.
• Une photo de Plans pour reconnaître l’entrée d’un parking ou lire les panneaux d’une rue avant d’y aller, dans les villes qu’Apple a photographiées.
• Un accueil plus simple : vos lieux, un geste pour partir.
```

Chaque ligne correspond à une fonction présente dans le code de la 1.8.0. Les
gains de vitesse du guidage ont été mesurés au simulateur, pas sur la route.

### Nouveautés de la 1.5.0 — 1 453 caractères sur 4 000

```
• La ville en 3D : immeubles en relief, lumière du jour ou de la nuit, votre voiture et votre trajet au milieu des rues. La même vue pour chercher, partir et arriver.
• ParkRadar sort de Paris : cherchez une adresse, un lieu ou une grande ville partout dans le monde.
• Règles de stationnement rue par rue, à l’heure locale : gratuit, payant, réservé, interdit, durée limitée, et jusqu’à quand.
• Places libres en direct quand la ville les publie : parkings d’une vingtaine de villes et régions, capteurs de rue à Los Angeles.
• Nouvelle fiche de destination : rues, parkings et bornes, un seul sujet à la fois, avec le meilleur choix en premier.
• Tours de recherche ordonnés selon les vrais temps de conduite entre les rues.
• Guidage plus précis : flèche peinte sur la chaussée avant chaque virage, grands ronds-points en deux temps, recalcul plus rapide et dans le sens où vous roulez.
• Partez en un geste vers vos lieux et vos destinations récentes, même quand le GPS est encore approximatif.
• En sous-sol, sans GPS, votre voiture est notée au dernier point connu, et l’app vous le dit.
• Heure d’arrivée : choisissez-la, et toutes les règles s’affichent pour cette heure-là.
• À Paris : noms de rue officiels, tarifs des deux zones et estimation plus régulière d’une heure à l’autre. Garé gratuitement, « Me prévenir » vous rappelle quand la rue redevient payante.
• Grands caractères et mode sombre mieux pris en charge.
```

Chaque ligne correspond à une fonction présente dans le code de la 1.5.0.

### Nouveautés de la 1.4.0 — 698 caractères sur 4 000

```
• Carte « Places » : chaque emplacement de stationnement recensé par la Ville de Paris a son repère — payant ou gratuit à cet instant, nombre de places, PMR, livraison, recharge. Touchez-en un pour le prix de sa zone, les horaires et l’itinéraire.
• Filtres : gratuites, payantes, PMR, livraison, recharge. Le soir, le dimanche et les jours fériés, la carte montre ce qui devient gratuit.
• « Voir les places autour de moi », sans saisir d’adresse.
• Parkings couverts : prix de la première heure sur la carte, exploitant et grille tarifaire dans la fiche.
• Alerte marché : garé sur l’emprise d’un marché, l’app le signale et peut vous prévenir la veille. Les panneaux sur place font toujours foi.
```

Chaque ligne correspond à une fonction présente dans le code de la 1.4.0
(`lib/services/curb_spot_rules.dart`, `lib/widgets/park_curb_spots.dart`,
`lib/widgets/park_parked_card.dart`). La carte « Places » est un inventaire :
elle ne dit pas si une place est libre, et l'écran le rappelle.

### Nouveautés de la 1.3.0 — 700 caractères sur 4 000

```
• Fiche « voiture garée » : où elle est, depuis quand, si le stationnement est payant en ce moment, et une flèche qui vous y ramène à pied.
• Fin du ticket : compte à rebours, rappel dix minutes avant puis à l’échéance, repère libre (étage, numéro de place).
• Lieux enregistrés : domicile, travail, favoris et destinations récentes.
• Réglages : type de véhicule, carte mobilité inclusion, guidage vocal. La voix passe même en mode silencieux et baisse la musique pendant une annonce.
• Vos données : les coordonnées envoyées pour charger les données et calculer l’itinéraire sont arrondies, un bouton efface vos données locales, et la rubrique « À propos » détaille les sources et leurs licences.
```

Ce champ n'existe pas pour la première version publiée d'une app : si la 1.5.0
est la première sur l'App Store, ces textes sont sans objet.

Pour mémoire, nouveautés de la 1.2.0 (755 caractères), tirées du message du
commit `9093861` :

```
• Nouveau guidage : bandeau de manœuvre avec flèche, distance et nom de la voie, carte orientée dans le sens de la marche, vitesse, heure d’arrivée, vue d’ensemble.
• Manœuvres mieux décrites : ronds-points avec numéro de sortie, virages légers ou serrés, fourches, bretelles.
• Voix plus complète : enchaînements « puis… », annonce de chaque rue où chercher, fin d’itinéraire, recalcul.
• Guidage direct vers un parking couvert. En fin de boucle : refaire un tour ou rejoindre le parking couvert le plus proche.
• Infos du quartier : tarif visiteur et coût estimé, parkings couverts, bornes de recharge, travaux, marchés, zones à circulation restreinte.
• Fiche de destination allégée, avec un bouton « Y aller ».
• Correction de l’affichage de la carte.
```

Le mode démonstration n'est cité nulle part : il est masqué dans les builds
iOS de production (`lib/config.dart`, `simulationEnabled`).

### Correspondance entre la description et le code

Chemins sous `parking-app/app/`, code de la 1.8.0 ; les numéros de ligne
viennent du relevé de la 1.3.0.

| Affirmation | Preuve |
|---|---|
| recherche mondiale, noms lisibles | `lib/services/geocoding_service.dart`, `world_city_index.dart`, `readable_name.dart` |
| règles rue par rue, à l'heure locale | `lib/services/osm_curb_parser.dart`, `curb_rules.dart`, `place_context.dart` ; villes : `lib/services/cities/city_feeds.dart` |
| rue ou parking, le moins cher | `lib/services/stay_price.dart` ; `lib/controllers/stay_options.dart` ; `lib/widgets/park_stay_sheet.dart` |
| tour ordonné selon les temps de conduite | `lib/services/search_loop_planner.dart` ; `lib/services/routing_service.dart`, `drivingTimes` ; contrôleur, `_shortenLoop` |
| places libres en direct | `lib/services/live/live_feeds.dart` ; `lib/services/cities/los_angeles.dart` ; Belib' : `paris_city_data_service.dart` |
| règles peu renseignées dans certaines villes | `README.md` (couverture mesurée par ville) ; `StreetRulesCoverage.isUsable`, `osm_curb_parser.dart` |
| emplacements compatibles avec le véhicule, d'après l'inventaire public | `lib/services/parking_eligibility_service.dart` ; contrôleur, `setProfile` (l. 644) |
| ville en 3D | `lib/scene3d/` ; réglage « Ville en 3D », `lib/widgets/park_settings_sheet.dart` |
| flèche peinte sur la chaussée, ronds-points en deux temps | `lib/scene3d/drive_trip.dart`, `DriveTurn` |
| départ en un geste | `map_screen.dart`, `_leaveFor` |
| « Me prévenir » avant la reprise du payant | `lib/widgets/park_parked_card.dart` ; `ParisStreetParkingRules.paidAgainAfter` |
| guidage, voix en six langues, recalcul | `lib/services/voice_guidance_service.dart`, l. 29 ; contrôleur, `_maybeReroute` (l. 938) |
| limitation de vitesse, tunnels | `lib/services/road_rules_service.dart` ; `lib/widgets/park_speedometer.dart` ; `lib/navigation/dead_reckoning.dart` |
| autres itinéraires, péages | `lib/services/route_options_service.dart` ; `lib/services/route_options_finder.dart` ; `lib/widgets/park_route_tag.dart` |
| heure d'arrivée et voiture partagées | `lib/models/shared_place.dart` ; `map_screen.dart`, `_shareArrival`, `_shareCar` ; `lib/services/share_sheet.dart` |
| photo d'un parking, d'une rue (iPhone) | `lib/services/street_photos.dart` ; `ios/Runner/StreetPhotos.swift` |
| écran verrouillé, Dynamic Island, Centre de contrôle | `lib/services/live_status.dart` ; `ios/ParkRadarLive` |
| règles sur la carte | couche réglementaire, `README.md` (« payant, gratuit, résident, réservé et interdit ») |
| infos du quartier | `lib/services/paris_city_data_service.dart`, `fetchInsights` (l. 119) |
| guidage vers un parking couvert | contrôleur, `startDirectGuidance` (l. 814) ; bouton « Y aller », `lib/widgets/park_insights.dart`, l. 807 |
| voiture en mémoire, depuis quand, payant ou non, flèche à pied | `lib/services/parking_session_store.dart` ; `lib/widgets/park_parked_card.dart` ; `lib/widgets/park_walk_panel.dart` ; `lib/screens/map_screen.dart`, `_startWalk` |
| compte à rebours, rappels dix minutes avant puis à l'échéance, repère | `lib/services/parking_timer_store.dart` ; `lib/services/parking_reminder_service.dart`, l. 51-76 ; `ios/Runner/AppDelegate.swift`, `ParkingReminders` |
| domicile, travail, favoris, récents | `lib/models/saved_place.dart` ; `map_screen.dart`, `_chooseSuggestion`, `_toggleFavorite`, `_rememberRecent` |
| type de véhicule, carte mobilité inclusion | `lib/services/app_settings_store.dart` ; `lib/widgets/park_settings_sheet.dart` |
| heure d'arrivée | `map_screen.dart`, `_pickArrivalHour` (l. 1431) |
| estimations non vérifiées sur le terrain | `README.md` (« prior heuristique non calibré ») ; `lib/main.dart`, l. 21-23 |
| estimation de la difficulté à Paris seulement | contrôleur, `_recompute` et `_recomputeFromRules` ; `lib/services/probability_engine.dart` |
| ne paie pas, ne sait pas ce qui a été payé | `parking_timer_store.dart`, l. 8-12 ; `map_screen.dart`, `_openPayment` (l. 1276) |
| pas de compte, de publicité, de traceur | `FLUX_DE_DONNEES.md`, § 6 |
| position lue app à l'écran, et pendant un trajet écran verrouillé | `lib/services/location_service.dart`, `drivingLocationSettings` (aucune autorisation permanente) ; arrêt automatique : `lib/navigation/parking_detector.dart`, `isIdle` |
| effacement depuis les réglages | `map_screen.dart`, `_eraseLocalData` (l. 1331) |
| rubrique « À propos » | `lib/widgets/park_about_sheet.dart` ; `map_screen.dart`, `_openAbout` (l. 1419) |
| voix en mode silencieux, musique baissée | `voice_guidance_service.dart`, `_configureDrivingAudio` (l. 43) |

---

## 2. Catégorie proposée

- **Principale : Navigation.** Définition d'Apple : « Apps that provide
  information to help a user travel to a physical location. »
- **Secondaire : Voyages (Travel)**, facultative : « Apps that assist the user
  with any aspect of travel, such as planning, purchasing, or tracking. »

Source : `https://developer.apple.com/app-store/categories/`.

---

## 3. Questionnaire « Confidentialité de l'app »

### 3.1 Définitions d'Apple utilisées

Source : `https://developer.apple.com/app-store/app-privacy-details/`, lue le
13/11/2026.

- **Collecter** : « transmitting data off the device in a way that allows you
  and/or your third-party partners to access it for a period longer than what
  is necessary to service the transmitted request in real time. »
- **Partenaires tiers** : « analytics tools, advertising networks, third-party
  SDKs, or other external vendors whose code you've added to your app. »
- **Position précise** : « the same or greater resolution as a latitude and
  longitude with three or more decimal places ». **Position approximative** :
  résolution inférieure.
- **Informations sensibles** : la liste d'Apple cite « disability ».
- **Traitement sur l'appareil** : « Data that is processed only on device is
  not “collected” ».
- **Suivi** : relier des données de l'app à des données de tiers à des fins
  publicitaires, ou les partager avec un courtier en données.

Trois conséquences :

1. La « zone arrondie » du partage communautaire garde **trois décimales**, et
   l'origine de l'itinéraire **cinq** : pour Apple, ce sont deux **positions
   précises**. Pour une position approximative, il faudrait deux décimales
   (environ 1 km).
2. Les services publics appelés par l'app (IGN, Photon, Paris Data, Postpass,
   villes en direct, serveur d'itinéraire, cartes) ne sont pas des « partenaires tiers » au sens
   strict : aucun de leurs codes n'est dans l'app, et l'éditeur n'a pas accès
   à leurs journaux. La déclaration ci-dessous va **au-delà du minimum** pour
   la position, parce que le serveur d'itinéraire annonce lui-même enregistrer
   les requêtes.
3. La carte mobilité inclusion relève des « informations sensibles », mais
   elle n'est **pas collectée** : le réglage reste sur l'appareil.

### 3.2 Réponses proposées

« Collectez-vous des données depuis cette app ? » — **Oui.**

| Type de donnée | Collectée ? | Finalité | Liée à l'identité ? | Suivi ? | Justification par le code |
|---|---|---|---|---|---|
| **Position précise** | **Oui** | Fonctionnalité de l'app | Non | Non | Le point de départ GPS part à 5 décimales vers le serveur d'itinéraire (`lib/services/routing_service.dart`, `routeOrThrow`, l. 83-84 ; `lib/screens/map_screen.dart`, `_startGuidance`, l. 613-618), dont l'exploitant indique que les requêtes sont « saved in the server log file ». Si la communauté est active : zone à 3 décimales conservée environ 24 h sur le serveur de l'éditeur (`lib/services/community_service.dart`, `reportOrThrow`, l. 152-163 ; `supabase/schema.sql:123-124, 326`). Aucun compte ni nom n'accompagne ces données. |
| **Position approximative** | **Oui**, par prudence (nouveau en 1.5.0) | Fonctionnalité de l'app | Non | Non | Pour chercher près de l'utilisateur, un point arrondi au dixième de degré (environ 11 km) accompagne le texte envoyé à l'IGN et à Photon : la destination affichée, sinon la dernière position connue (`GeocodingService.coarse`). La conservation des journaux de ces services n'est pas documentée. |
| **Identifiant de l'appareil** | **Oui, seulement si la communauté est active** ; sinon Non | Fonctionnalité de l'app (prévention des abus) | Non | Non | Jeton aléatoire d'installation joint à chaque signalement partagé (`community_service.dart`, `_clientToken`, l. 408-421), conservé sous forme d'empreinte environ 24 h pour limiter le nombre de signalements (`schema.sql:118-121, 146-163`). Ce n'est pas un identifiant matériel ni publicitaire ; « Effacer mes données locales » le renouvelle. |
| Identifiant de l'utilisateur | Non | — | — | — | Aucun compte (`FLUX_DE_DONNEES.md`, § 6). |
| Historique des recherches | Non | — | — | — | Le texte saisi part vers l'IGN ou Photon pour obtenir des suggestions (`lib/services/geocoding_service.dart`, `search`) ; l'éditeur ne le reçoit ni ne le conserve, et aucun code de ces services n'est dans l'app. Voir 3.3. |
| Informations sensibles | Non | — | — | — | Le réglage « carte mobilité inclusion » est écrit dans `app_settings_v1` (`lib/services/app_settings_store.dart`, l. 66-70) et lu seulement par le calcul local et l'affichage (`lib/services/parking_eligibility_service.dart`, l. 229) ; aucun service réseau ne le reçoit. |
| Adresse physique et autres coordonnées (nom, e-mail, téléphone) | Non | — | — | — | L'app n'en demande aucune. Domicile et travail restent dans `saved_places_v1`, sur l'appareil (`lib/services/saved_places_store.dart`). |
| Interactions avec le produit, autres données d'utilisation | Non | — | — | — | L'historique des guidages reste sur l'appareil (`lib/services/search_outcome_store.dart`, l. 87-103) ; aucun appel réseau ne le transmet. |
| Diagnostics (plantages, performances) | Non | — | — | — | Aucun kit de rapport de plantage ou de mesure (`pubspec.yaml`, l. 30-47). |
| Contenu utilisateur | Non | — | — | — | Le repère de place est un texte libre gardé dans `parking_timer_v1` et affiché dans une notification locale et une activité en direct ; il n'est pas envoyé. |
| Santé, contacts, historique de navigation, achats, informations financières, environnement, corps, autres | Non | — | — | — | Aucun accès à ces données ; aucune autorisation correspondante dans `ios/Runner/Info.plist`. |

« Utilisez-vous des données à des fins de suivi ? » — **Non.** Aucun kit
publicitaire, aucun identifiant publicitaire, pas de
`NSUserTrackingUsageDescription`, aucun partage avec un courtier
(`FLUX_DE_DONNEES.md`, § 6).

Résultat attendu sur la fiche : « Données non liées à vous : Position »,
complété par « Identifiants » si la communauté est active.

### 3.3 Points à trancher par l'éditeur

1. **« Non liée à l'identité ».** La position partagée est stockée avec
   l'empreinte d'un jeton d'installation. Ce jeton est aléatoire, n'est relié
   à aucun compte et l'empreinte est purgée avec le signalement : la réponse
   proposée est « Non ». Lecture plus prudente : « Oui », au motif qu'Apple
   vise aussi le lien « via their […] device ».
2. **Historique des recherches.** Réponse proposée « Non » (définition stricte
   de « collecter »). La durée de conservation des requêtes par l'IGN et par
   Photon n'a pas été trouvée à la source ; qui préfère sur-déclarer répondra « Oui,
   Fonctionnalité de l'app, non liée, sans suivi ».
3. **Domicile et travail.** La liste reste sur l'appareil. Quand
   l'utilisateur choisit l'un d'eux comme destination, ses coordonnées partent
   comme celles de toute destination, sans leur libellé. Réponse proposée :
   pas d'« adresse physique » collectée.
4. **Déclaration facultative.** Le partage communautaire ne remplit pas
   toutes les conditions d'Apple pour être omis (notamment : nom de
   l'utilisateur affiché dans le formulaire d'envoi). Il doit donc être
   déclaré dès qu'il est actif.
5. **Si le service communautaire n'est pas livré**, « Identifiant de
   l'appareil » passe à « Non » ; « Position précise » reste « Oui » à cause du
   service d'itinéraire.
6. **« Retrouver ma voiture »** envoie la position et celle de la voiture,
   arrondies au mètre, au service qui rend le chemin à pied (même association
   que l'itinéraire). « En transports », proposé au-delà de 5 km, ouvre l'app de
   cartes du téléphone avec la position de la voiture : une transmission voulue
   par l'utilisateur vers une autre app, pas une collecte par l'éditeur. Les
   deux sont décrits dans la politique de confidentialité.

---

## 4. À compléter ou à vérifier avant soumission

| # | Point | État |
|---|---|---|
| 1 | Adresse de la politique de confidentialité | `[À COMPLÉTER]` — « Required for iOS and macOS apps » (page d'Apple citée plus haut) ; texte dans `CONFIDENTIALITE_BROUILLON.md` |
| 2 | Adresse d'assistance, adresse marketing, mention de copyright | `[À COMPLÉTER]` |
| 3 | Disponibilité du nom « ParkRadar » | à vérifier dans App Store Connect ; une app « Park Radar - … » existe en Corée |
| 4 | Service communautaire | non déployé le 13/11/2026, réservé à Paris : décider avant de figer la description (ligne facultative) et le questionnaire (« Identifiant de l'appareil ») |
| 5 | Services tiers sans contrat | serveur d'itinéraire public (« One request per second max », « no heavy usage »), tuiles de repli, Photon et Postpass (essais et usage occasionnel seulement) : **à remplacer avant toute mise en vente**, `FLUX_DE_DONNEES.md`, § 0.4 et § 8.1 |
| 5 bis | Langue | six langues dans l'app ; cette fiche reste à traduire, et les traductions à relire par des personnes dont c'est la langue |
| 6 | Captures d'écran | à produire ; aucune marque tierce à l'image hormis les mentions d'attribution obligatoires de la carte |
| 7 | Classification par âge, droits sur le contenu tiers | `[À COMPLÉTER]` dans App Store Connect |
| 8 | Message de demande de notifications | l'app demande l'autorisation au premier réglage d'une fin de ticket ; à vérifier sur appareil |

Réglé dans le code de la 1.3.0, donc retiré de cette liste : attribution
« © OpenMapTiles » sur la carte, feuille « À propos » branchée (pastille de la
carte et Réglages).
