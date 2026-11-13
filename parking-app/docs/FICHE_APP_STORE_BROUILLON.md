# Fiche App Store de ParkRadar — BROUILLON

> Brouillon pour la version **1.3.0+4** (arbre de travail du 13 novembre 2026,
> non commité), rédigé à partir de `FLUX_DE_DONNEES.md`. Rien n'a été saisi
> dans App Store Connect.

Règles suivies pour les textes de fiche :

- aucune promesse de place garantie ; les estimations sont dites telles ;
- aucun chiffre de précision ou de réussite : l'app n'en mesure aucun
  (calibrateur « identité », zéro observation supervisée) ;
- aucun nom de marque ou d'app tierce ;
- chaque fonction citée existe dans le code de la 1.3.0 (tableau en fin de
  section 1).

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

### Sous-titre — 26 caractères sur 30

```
Chercher une place à Paris
```

Variantes : « Se garer à Paris, rue par rue » (29) ; « Stationnement à Paris,
guidé » (28).

### Texte promotionnel — 155 caractères sur 170

```
Indiquez où vous allez à Paris. ParkRadar estime les rues où une place est la plus probable et vous y guide à la voix. Une estimation, jamais une garantie.
```

### Description — 2 624 caractères sur 4 000

```
ParkRadar vous aide à chercher une place de stationnement dans la rue, à Paris.

Indiquez votre destination. L’app repère autour d’elle les rues où l’inventaire public de la ville recense des emplacements compatibles avec votre véhicule, estime celles où une place a le plus de chances d’être libre, puis vous guide de rue en rue.

CE QUE FAIT PARKRADAR

• Une boucle de recherche : un parcours qui enchaîne les rues les plus prometteuses près de votre destination.
• Un guidage de type GPS : flèche de manœuvre, distance, nom de la voie, carte orientée dans le sens de la marche, voix en français, recalcul si vous quittez l’itinéraire.
• Les règles sur la carte : emplacements payants, gratuits, réservés ou interdits, d’après l’inventaire public de la ville.
• Les infos du quartier : tarif visiteur de la zone et coût estimé de votre stationnement, parkings couverts publics (places, tarifs, horaires, hauteur), bornes de recharge publiques libres ou occupées, travaux, marchés, zones à circulation restreinte.
• Un plan B : le guidage direct vers un parking couvert proche.
• Votre voiture en mémoire : l’app retient où vous êtes garé, depuis quand, si le stationnement est payant en ce moment, et ouvre l’itinéraire à pied pour la rejoindre.
• La fin du ticket : un compte à rebours, un rappel dix minutes avant puis à l’échéance, et un repère libre pour l’étage ou le numéro de place.
• Vos lieux : domicile, travail, favoris et destinations récentes.
• Votre véhicule : voiture, deux-roues motorisé ou véhicule lourd, avec la prise en compte de la carte mobilité inclusion.
• Une heure d’arrivée : demandez l’estimation pour l’heure à laquelle vous comptez arriver.

CE QUE PARKRADAR NE FAIT PAS

• Il ne garantit aucune place et ne sait pas si une place précise est libre. Les chances affichées sont des estimations, pas encore vérifiées par des relevés de terrain.
• Il ne connaît ni le trafic en direct ni les limitations de vitesse, et ne contourne pas les travaux.
• Il ne couvre que Paris.
• Il ne paie pas le stationnement à votre place et ne sait pas ce que vous avez payé. Les tarifs et les horaires sont indicatifs : le prix affiché sur place fait foi.

La signalisation sur place prévaut toujours. Ne manipulez pas votre téléphone en conduisant.

VOS DONNÉES

• Pas de compte, pas de publicité, pas de traceur.
• Votre position n’est utilisée que lorsque l’app est ouverte, pour vous situer, calculer l’itinéraire et vous guider.
• Ce que l’app mémorise reste sur votre téléphone et s’efface depuis les réglages.

Les sources de données et leurs licences sont détaillées dans l’app, rubrique « À propos ».
```

Ligne à ajouter sous « VOS DONNÉES » **seulement si le service communautaire
est déployé et vérifié** (164 caractères) :

```
• Si vous le souhaitez, vous pouvez signaler aux autres conducteurs la zone où vous vous garez : seule une zone arrondie est partagée, jamais votre position exacte.
```

### Mots-clés — 95 caractères, 95 octets sur 100

```
stationnement,parking,place,garer,rue,paris,voiture,guidage,gps,tarif,horodateur,borne,recharge
```

Treize mots, sans accent (un caractère accentué compte deux octets), sans le
nom de l'app, sans nom d'app ou de société.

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
• Fiche « voiture garée » : où elle est, depuis quand, si le stationnement est payant en ce moment, et l’itinéraire à pied pour la rejoindre.
• Fin du ticket : compte à rebours, rappel dix minutes avant puis à l’échéance, repère libre (étage, numéro de place).
• Lieux enregistrés : domicile, travail, favoris et destinations récentes.
• Réglages : type de véhicule, carte mobilité inclusion, guidage vocal. La voix passe même en mode silencieux et baisse la musique pendant une annonce.
• Vos données : les coordonnées envoyées pour charger les données et calculer l’itinéraire sont arrondies, un bouton efface vos données locales, et la rubrique « À propos » détaille les sources et leurs licences.
```

Ce champ n'existe pas pour la première version publiée d'une app. Si la 1.3.0
est la première sur l'App Store, il est sans objet ; si la 1.2.0 y a été
publiée, c'est le texte ci-dessus qui s'applique.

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

Chemins sous `parking-app/app/`, arbre de travail du 13/11/2026.

| Affirmation | Preuve |
|---|---|
| boucle de recherche | `lib/services/search_loop_planner.dart` ; `lib/controllers/parking_map_controller.dart`, `_recompute` |
| emplacements compatibles avec le véhicule, d'après l'inventaire public | `lib/services/parking_eligibility_service.dart` ; contrôleur, `setProfile` (l. 644) |
| guidage, voix en français, recalcul | `lib/services/voice_guidance_service.dart`, l. 29 ; contrôleur, `_maybeReroute` (l. 938) |
| règles sur la carte | couche réglementaire, `README.md` (« payant, gratuit, résident, réservé et interdit ») |
| infos du quartier | `lib/services/paris_city_data_service.dart`, `fetchInsights` (l. 119) |
| guidage vers un parking couvert | contrôleur, `startDirectGuidance` (l. 814) ; bouton « Y aller », `lib/widgets/park_insights.dart`, l. 807 |
| voiture en mémoire, depuis quand, payant ou non, itinéraire à pied | `lib/services/parking_session_store.dart` ; `lib/widgets/park_parked_card.dart`, l. 125-148, 248 ; `lib/screens/map_screen.dart`, `_walkToCar` (l. 1255) |
| compte à rebours, rappels dix minutes avant puis à l'échéance, repère | `lib/services/parking_timer_store.dart` ; `lib/services/parking_reminder_service.dart`, l. 51-76 ; `ios/Runner/AppDelegate.swift`, `ParkingReminders` |
| domicile, travail, favoris, récents | `lib/models/saved_place.dart` ; `map_screen.dart`, `_chooseSuggestion`, `_toggleFavorite`, `_rememberRecent` |
| type de véhicule, carte mobilité inclusion | `lib/services/app_settings_store.dart` ; `lib/widgets/park_settings_sheet.dart` |
| heure d'arrivée | `map_screen.dart`, `_pickArrivalHour` (l. 1431) |
| estimations non vérifiées sur le terrain | `README.md` (« prior heuristique non calibré ») ; `lib/main.dart`, l. 21-23 |
| Paris uniquement | `lib/services/paris_parking_service.dart`, `isInParis` ; `lib/services/geocoding_service.dart`, l. 70 |
| ne paie pas, ne sait pas ce qui a été payé | `parking_timer_store.dart`, l. 8-12 ; `map_screen.dart`, `_openPayment` (l. 1276) |
| pas de compte, de publicité, de traceur | `FLUX_DE_DONNEES.md`, § 6 |
| position utilisée seulement app ouverte | `ios/Runner/Info.plist`, l. 35-36 (aucune autorisation permanente) |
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
2. Les services publics appelés par l'app (IGN, Paris Data, Overpass,
   serveur d'itinéraire, cartes) ne sont pas des « partenaires tiers » au sens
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
| Position approximative | Non | — | — | — | Aucune donnée de résolution inférieure à trois décimales n'est envoyée. |
| **Identifiant de l'appareil** | **Oui, seulement si la communauté est active** ; sinon Non | Fonctionnalité de l'app (prévention des abus) | Non | Non | Jeton aléatoire d'installation joint à chaque signalement partagé (`community_service.dart`, `_clientToken`, l. 408-421), conservé sous forme d'empreinte environ 24 h pour limiter le nombre de signalements (`schema.sql:118-121, 146-163`). Ce n'est pas un identifiant matériel ni publicitaire ; « Effacer mes données locales » le renouvelle. |
| Identifiant de l'utilisateur | Non | — | — | — | Aucun compte (`FLUX_DE_DONNEES.md`, § 6). |
| Historique des recherches | Non | — | — | — | Le texte saisi part vers l'IGN pour obtenir des suggestions (`lib/services/geocoding_service.dart`, `search`, l. 63-79) ; l'éditeur ne le reçoit ni ne le conserve, et aucun code de l'IGN n'est dans l'app. Voir 3.3. |
| Informations sensibles | Non | — | — | — | Le réglage « carte mobilité inclusion » est écrit dans `app_settings_v1` (`lib/services/app_settings_store.dart`, l. 66-70) et lu seulement par le calcul local et l'affichage (`lib/services/parking_eligibility_service.dart`, l. 229) ; aucun service réseau ne le reçoit. |
| Adresse physique et autres coordonnées (nom, e-mail, téléphone) | Non | — | — | — | L'app n'en demande aucune. Domicile et travail restent dans `saved_places_v1`, sur l'appareil (`lib/services/saved_places_store.dart`). |
| Interactions avec le produit, autres données d'utilisation | Non | — | — | — | L'historique des guidages reste sur l'appareil (`lib/services/search_outcome_store.dart`, l. 87-103) ; aucun appel réseau ne le transmet. |
| Diagnostics (plantages, performances) | Non | — | — | — | Aucun kit de rapport de plantage ou de mesure (`pubspec.yaml`, l. 30-47). |
| Contenu utilisateur | Non | — | — | — | Le repère de place est un texte libre gardé dans `parking_timer_v1` et affiché dans une notification locale ; il n'est pas envoyé. |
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
   de « collecter »). La durée de conservation des requêtes par l'IGN n'a pas
   été trouvée à la source ; qui préfère sur-déclarer répondra « Oui,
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
6. **« Y aller à pied »** ouvre l'app de cartes du téléphone avec la position
   de la voiture. C'est une transmission voulue par l'utilisateur vers une
   autre app, pas une collecte par l'éditeur ; elle est décrite dans la
   politique de confidentialité.

---

## 4. À compléter ou à vérifier avant soumission

| # | Point | État |
|---|---|---|
| 1 | Adresse de la politique de confidentialité | `[À COMPLÉTER]` — « Required for iOS and macOS apps » (page d'Apple citée plus haut) ; texte dans `CONFIDENTIALITE_BROUILLON.md` |
| 2 | Adresse d'assistance, adresse marketing, mention de copyright | `[À COMPLÉTER]` |
| 3 | Disponibilité du nom « ParkRadar » | à vérifier dans App Store Connect ; une app « Park Radar - … » existe en Corée |
| 4 | Service communautaire | non déployé le 13/11/2026 : décider avant de figer la description (ligne facultative) et le questionnaire (« Identifiant de l'appareil ») |
| 5 | Services tiers sans contrat | serveur d'itinéraire public (« One request per second max », « no heavy usage »), tuiles de repli, instance publique Overpass : `FLUX_DE_DONNEES.md`, § 8.1 |
| 6 | Captures d'écran | à produire ; aucune marque tierce à l'image hormis les mentions d'attribution obligatoires de la carte |
| 7 | Classification par âge, droits sur le contenu tiers | `[À COMPLÉTER]` dans App Store Connect |
| 8 | Message de demande de notifications | l'app demande l'autorisation au premier réglage d'une fin de ticket ; à vérifier sur appareil |

Réglé dans le code de la 1.3.0, donc retiré de cette liste : attribution
« © OpenMapTiles » sur la carte, feuille « À propos » branchée (pastille de la
carte et Réglages).
