# Politique de confidentialité de ParkRadar — BROUILLON

> **Brouillon à faire relire par un juriste avant publication.** Les faits
> viennent du code de ParkRadar **1.5.0** (22 décembre 2026) et de
> `FLUX_DE_DONNEES.md`. Les bases légales sont des propositions. Rien de ce
> texte n'est encore publié.

## À compléter avant publication

1. `[À COMPLÉTER : nom ou raison sociale de l'éditeur]`
2. `[À COMPLÉTER : statut de l'éditeur et, s'il y a lieu, numéro d'immatriculation]`
3. `[À COMPLÉTER : adresse postale de l'éditeur]`
4. `[À COMPLÉTER : adresse e-mail de contact]`
5. `[À COMPLÉTER : délégué à la protection des données, s'il y en a un ; sinon supprimer la ligne]`
6. `[À COMPLÉTER : société Supabase contractante et région d'hébergement du projet]`
7. `[À COMPLÉTER : durée de conservation des journaux techniques chez Supabase]`
8. `[À COMPLÉTER : pays d'hébergement et durée de conservation des journaux du serveur d'itinéraire (déclaration de confidentialité de FOSSGIS, non lue : page protégée)]`
9. `[À COMPLÉTER : transferts hors de l'Union européenne, selon la région Supabase et le pays du serveur d'itinéraire ; pour une destination hors de l'Union, la requête part vers le serveur public de cette ville (§ 5 bis)]`
10. `[À COMPLÉTER : adresse web où cette politique sera publiée]`
11. `[À COMPLÉTER : date d'entrée en vigueur]`
12. `[À DÉCIDER : service communautaire activé ou non à la publication]` — les
    passages **[SI COMMUNAUTÉ ACTIVE]** n'ont de sens que si le serveur est
    déployé et vérifié (voir la fin du document). Le 13/11/2026, il ne l'est
    pas.
13. `[À COMPLÉTER : hébergement et conservation des journaux chez les services de recherche mondiale (Photon) et de lecture d'OpenStreetMap (Postpass) réellement utilisés en production — les serveurs publics actuels ne conviennent qu'à des essais]`
14. `[À VALIDER PAR UN JURISTE : le réglage « carte mobilité inclusion » révèle un handicap ; il reste sur l'appareil et n'est jamais transmis — confirmer qu'aucune formalité n'en découle pour l'éditeur]`

---

## 1. Qui est responsable de vos données

ParkRadar est édité par `[À COMPLÉTER : nom ou raison sociale]`,
`[À COMPLÉTER : statut et numéro d'immatriculation]`,
`[À COMPLÉTER : adresse postale]`.

Contact pour toute question sur vos données :
`[À COMPLÉTER : adresse e-mail]`.

`[À COMPLÉTER : délégué à la protection des données, ou supprimer]`

## 2. L'essentiel

- ParkRadar fonctionne **sans compte**. L'app ne demande ni nom, ni e-mail, ni
  numéro de téléphone.
- L'app ne contient **ni publicité, ni outil de mesure d'audience, ni
  traceur publicitaire**. Vos données ne sont ni vendues ni utilisées pour
  vous profiler.
- Votre **position** n'est lue que si vous l'avez autorisée, et seulement
  quand l'app est à l'écran ou pendant un trajet, même écran verrouillé.
- Pour répondre à vos demandes, l'app interroge des **services publics,
  associatifs ou gratuits** (adresses, données des villes, OpenStreetMap,
  cartes, itinéraires).
  Ils reçoivent ce qui est nécessaire à leur réponse, arrondi quand c'est
  possible, et voient l'adresse IP de votre connexion.
- Ce que l'app mémorise est enregistré **sur votre appareil**, et vous pouvez
  l'effacer depuis les réglages de l'app.
- **[SI COMMUNAUTÉ ACTIVE]** Le partage avec la communauté est **facultatif**
  et ne transmet jamais votre position exacte.

## 3. Les données traitées, et pourquoi

### 3.1 Votre recherche

| | |
|---|---|
| **Donnée** | le texte que vous tapez dans le champ de destination, y compris quand vous cherchez l'adresse de votre domicile ou de votre travail pour l'enregistrer |
| **Finalité** | proposer des adresses et des lieux, en France et dans le monde |
| **Quand** | dès 3 caractères, après une courte pause de frappe. Le nom d'une grande ville est reconnu sur l'appareil. |
| **Destinataires** | en France, service de géocodage de la Géoplateforme de l'IGN (`data.geopf.fr`) ; ailleurs, moteur de recherche Photon (`photon.komoot.io`) et, s'il ne répond pas, base OpenStreetMap Postpass (`postpass.geofabrik.de`) |
| **Votre région, pas votre position** | pour proposer d'abord les lieux proches, un **point arrondi à environ 11 km** accompagne le texte : la destination affichée, sinon votre dernière position connue. À Paris, c'est toujours le centre de la ville. Votre position exacte n'est pas envoyée. |
| **Base légale proposée** | exécution du service que vous demandez (article 6.1.b du RGPD) |
| **Conservation par ParkRadar** | aucune sur un serveur |

### 3.2 Votre destination

| | |
|---|---|
| **Donnée** | les coordonnées de la destination choisie, **arrondies à une dizaine de mètres** |
| **Finalité** | charger les rues voisines, les règles de stationnement, les parkings, les bornes de recharge et, à Paris, les informations du quartier (tarifs, travaux, marchés, zones à circulation restreinte) ; mesurer le temps de conduite entre ces rues |
| **Quand** | au choix d'une destination, qu'elle vienne de la recherche ou de vos lieux enregistrés. Si l'écran montre des places libres en direct, la demande est refaite toutes les 2 minutes, pendant une heure au plus. |
| **Destinataires** | partout : base OpenStreetMap Postpass (`postpass.geofabrik.de`) — et, quand elle est en panne ou met plus de 4 secondes à répondre, puis pendant 10 minutes, serveur Overpass de secours (`ovp.dresel.systems`, Allemagne) — et serveur d'itinéraire OSRM (`router.project-osrm.org`). Selon la ville choisie : Paris Data (`opendata.paris.fr`, hébergé par Opendatasoft), ou le serveur de la ville, nommé au § 5 bis |
| **Base légale proposée** | exécution du service que vous demandez (article 6.1.b) |
| **Conservation par ParkRadar** | aucune sur un serveur ; les réponses sont gardées en mémoire dans l'app, 24 heures au plus, et perdues à sa fermeture |

Pour une destination à Paris, l'app interroge aussi le serveur communautaire de
ParkRadar, afin d'afficher les signalements d'autres conducteurs, avec une
**zone élargie** autour de votre destination, pas le point exact. Cette interrogation a lieu que vous partagiez
ou non vos propres stationnements ; elle se répète toutes les 20 secondes tant
que le service répond, et cesse après trois échecs.

### 3.3 Votre position

| | |
|---|---|
| **Donnée** | la position GPS de l'appareil |
| **Finalité** | vous situer sur la carte, calculer l'itinéraire, vous guider, mémoriser l'endroit où vous êtes garé |
| **Quand** | l'autorisation vous est demandée quand vous touchez le bouton de localisation, lancez un guidage ou signalez que vous êtes garé, jamais au lancement. Une fois donnée, la position est lue en continu tant que l'app est à l'écran, pour que votre point avance sur la carte, et pendant un guidage, même écran verrouillé, pour que la voix continue de vous guider. Hors guidage, la lecture s'arrête quand l'app quitte l'écran. Écran verrouillé, elle s'arrête d'elle-même dès que vous êtes garé, trois minutes après l'arrivée, ou après un quart d'heure sans bouger. Jamais quand l'app est fermée. |
| **Ce qui quitte l'appareil** | le **point de départ** de l'itinéraire, et votre position du moment lors d'un recalcul, **arrondis au mètre** et envoyés avec la destination au service d'itinéraire. Si vous roulez, votre **sens de marche** y est joint, pour que l'itinéraire parte devant vous. Pendant le guidage, le **tracé de l'itinéraire** part en plus vers le serveur Valhalla, qui rend les limitations de vitesse et les tunnels. Quand vous ouvrez la vue d'ensemble d'un trajet, votre **position du moment**, votre sens de marche et l'endroit où vous allez y partent aussi : il rend d'autres itinéraires possibles. Quand vous demandez à être ramené à votre voiture, à moins de 5 km, votre **position du moment** et celle de la **voiture** partent vers ce même serveur, qui rend le chemin à pied. |
| **Ce qui ne quitte pas l'appareil** | le suivi continu de votre position, sur la carte comme pendant le guidage : tout est calculé sur le téléphone, et vos déplacements ne sont pas enregistrés |
| **Destinataires** | serveur d'itinéraire OSRM (`router.project-osrm.org`) et serveur Valhalla (`valhalla1.openstreetmap.de`), exploités par l'association FOSSGIS. Pour le premier, celle-ci indique que les demandes d'itinéraire sont enregistrées dans les journaux du serveur. `[À COMPLÉTER : pays et durée]` |
| **Base légale proposée** | exécution du service que vous demandez (article 6.1.b). L'accès à la position passe en outre par l'autorisation de votre téléphone, que vous pouvez retirer à tout moment dans ses réglages. |
| **Conservation par ParkRadar** | aucune sur un serveur |

### 3.4 Les cartes

| | |
|---|---|
| **Donnée** | la référence des portions de carte affichées, y compris à l'ouverture de l'app : autour de votre voiture garée, de votre dernière position connue ou de votre dernier lieu enregistré |
| **Finalité** | afficher le fond de carte et la ville en 3D |
| **Destinataires** | OpenFreeMap (`tiles.openfreemap.org`, Hyperknot Software Kft., Hongrie, diffusé par le réseau Cloudflare), sur le web aussi pour la ville en 3D ; en secours, sur le web et sur Android, les serveurs de tuiles de la fondation OpenStreetMap (`tile.openstreetmap.org`) |
| **Base légale proposée** | exécution du service que vous demandez (article 6.1.b) |
| **Conservation par ParkRadar** | aucune sur un serveur ; les portions de carte sont gardées en cache sur l'appareil (14 jours et 60 Mo au plus pour le fond principal) |

OpenFreeMap déclare ne pas enregistrer les adresses IP dans ses journaux
d'accès et supprimer ses journaux après 7 jours.

**Photos des rues (iPhone, iOS 16 et plus).** Quand vous ouvrez la fiche d'un
parking, d'une borne ou d'une rue, l'app demande à Plans d'Apple la photo de
cet endroit. Apple reçoit les **coordonnées de cet endroit**, pas les vôtres,
et l'adresse IP de votre connexion ; ses propres règles s'appliquent. L'image
n'est pas enregistrée par l'app. `[À COMPLÉTER : relire les conditions d'Apple
Plans avant publication]`

### 3.5 Le partage avec la communauté — **[SI COMMUNAUTÉ ACTIVE]**

Ce partage est **facultatif**. Quand vous indiquez avoir trouvé une place et
que le service communautaire répond, l'app vous propose trois choix : annuler,
mémoriser « Sur cet appareil », ou « Partager la zone ». Rien n'est transmis
sans ce dernier choix, fait à chaque stationnement. Si le service ne répond
pas, le choix n'est pas proposé et rien n'est envoyé.

| | |
|---|---|
| **Données** | le type de signalement (place prise ou libérée) ; une **zone arrondie** d'environ 70 à 110 m de côté, calculée sur l'appareil avant l'envoi ; un **identifiant aléatoire** créé par l'app sur votre appareil, sans lien avec votre identité ni avec le matériel ; l'adresse IP de la connexion |
| **Finalité** | indiquer aux autres conducteurs qu'une place vient d'être prise ou libérée dans une zone ; limiter les abus (nombre de signalements par installation, par adresse IP et par zone) |
| **Ce que garde le serveur** | la zone arrondie, le type et l'heure du signalement ; une **empreinte** de l'identifiant et une **empreinte** de l'adresse IP, jamais leur valeur en clair |
| **Ce que voient les autres utilisateurs** | des zones agrégées, avec une heure tronquée à la minute, pendant 15 minutes au plus. Jamais votre identifiant, votre adresse IP ni un point précis. |
| **Destinataire** | Supabase, hébergeur du serveur de ParkRadar `[À COMPLÉTER : société et région]` |
| **Base légale proposée** | votre consentement (article 6.1.a), donné par le choix « Partager la zone » ; l'intérêt légitime de l'éditeur à prévenir les abus (article 6.1.f) pour les empreintes |
| **Conservation** | suppression automatique après environ **24 heures** ; journaux techniques de l'hébergeur : `[À COMPLÉTER]` |

Si vous avez partagé une place, le signalement « libérée » est envoyé quand
vous indiquez la quitter ou quand vous relancez un guidage. L'identifiant
aléatoire reste sur votre appareil jusqu'à ce que vous effaciez vos données
locales ou désinstalliez l'app.

### 3.6 Ce que l'app ne traite pas

Nom, e-mail, téléphone, contacts, vos photos, micro, identifiant publicitaire,
moyens de paiement : l'app n'y accède pas. Le stationnement ne se paie pas
dans l'app : le bouton « Payer » ouvre la page officielle de la Ville de
Paris dans votre navigateur.

## 4. Ce qui reste sur votre appareil

Ces informations sont enregistrées dans le stockage de l'app, sur votre
téléphone. L'éditeur n'y a pas accès.

| Information | Durée |
|---|---|
| L'endroit où vous êtes garé, à la précision du GPS, et l'heure | jusqu'à ce que vous libériez la place, 7 jours au plus |
| L'heure de fin de votre ticket, le repère que vous avez saisi, le tarif ou les règles de la rue relevés au moment de vous garer ou, dans un parking, son nom et son prix | jusqu'à ce que vous libériez la place |
| Vos réglages : type de véhicule, carte mobilité inclusion, guidage vocal, ville en 3D | jusqu'à modification ou effacement |
| Vos lieux enregistrés : domicile, travail, favoris | jusqu'à suppression ou effacement |
| L'arrivée du trajet en cours, pour le reprendre si le téléphone ferme l'app | jusqu'à la fin du trajet, 2 heures au plus |
| Vos 8 dernières destinations, ajoutées automatiquement | jusqu'à ce que vous les vidiez |
| Un historique de vos guidages : date, estimation affichée, durée, place trouvée ou non. **Aucune position.** | 500 guidages au plus |
| L'identifiant aléatoire du partage communautaire, s'il a été créé | jusqu'à effacement |
| Le cache des cartes | 14 jours pour le fond principal |

**Effacer.** Dans l'app, Réglages → « Effacer mes données locales » supprime
tout ce qui précède, sauf le cache des cartes. Désinstaller l'app supprime
tout.

**Carte mobilité inclusion.** Ce réglage sert uniquement, sur votre appareil,
à inclure les emplacements réservés et à afficher la gratuité qui vous
concerne. Il n'est transmis à aucun service.

**L'endroit où vous êtes garé** ne quitte votre appareil que dans quatre cas,
tous à votre initiative :

- si vous touchez « Je suis garé », cet endroit, arrondi comme une destination,
  sert à charger les règles et les prix de la rue ;
- si vous touchez « Retrouver ma voiture », ce point et votre position, arrondis
  au mètre, sont envoyés au serveur Valhalla de FOSSGIS, qui rend le chemin à
  pied. À plus de 5 km, rien n'est envoyé : l'app propose « En transports »,
  qui transmet ce point à l'application de cartes de votre téléphone (Plans
  d'Apple sur iPhone, Google Maps sur les autres appareils), selon ses propres
  règles ;
- si vous l'envoyez vous-même à un proche, par l'application que vous
  choisissez : le message contient un lien avec ce point, arrondi au mètre, et
  votre repère s'il y en a un ;
- **[SI COMMUNAUTÉ ACTIVE]** si vous choisissez « Partager la zone », sous la
  forme arrondie décrite au § 3.5.

**Partager son arrivée.** Pendant un trajet, le message que vous envoyez donne
l'heure prévue et l'endroit où vous allez, avec un lien vers cet endroit. Il
ne contient ni votre position du moment ni votre nom, et ne se met pas à jour.
Le lieu est écrit dans la partie du lien qu'un navigateur n'envoie pas au
serveur du site : ParkRadar ne sait pas que vous l'avez partagé.

**Siri, recherche de l'iPhone et appui long sur l'icône.** Ces raccourcis ne
transmettent à l'app que le geste demandé (« retrouver ma voiture »,
« domicile »…), jamais une adresse ni une position.

**Rappels de fin de stationnement.** Ce sont des notifications locales,
programmées sur l'iPhone, sans serveur. Le repère que vous avez saisi peut
apparaître sur l'écran verrouillé.

**Trajet et ticket sur l'écran verrouillé.** Pendant un trajet, l'écran
verrouillé et la Dynamic Island de l'iPhone montrent la prochaine manœuvre, la
rue et l'heure d'arrivée ; une fois garé, la fin du ticket et votre repère.
Quiconque voit votre téléphone peut les lire. L'iPhone peut aussi les montrer
sur votre Apple Watch et l'écran CarPlay de votre voiture. ParkRadar ne les
envoie à aucun serveur, et vous pouvez les refuser : Réglages de l'iPhone →
ParkRadar → Activités en direct.

## 5. Les destinataires

ParkRadar ne vend ni ne loue aucune donnée. Les seuls destinataires sont les
services qui répondent aux demandes de l'app :

| Service | Rôle | Ce qu'il reçoit |
|---|---|---|
| IGN — Géoplateforme (France) | recherche d'adresses en France | texte recherché, région (environ 11 km), adresse IP |
| Photon, serveur public de komoot | recherche dans le reste du monde | texte recherché, région (environ 11 km), adresse IP |
| Postpass, serveur public de Geofabrik | rues, règles, parkings et bornes d'OpenStreetMap ; recherche de secours | coordonnées arrondies de la destination, adresse IP ; en secours, texte recherché et ville citée |
| dresel.systems (Christian Dresel, Fürth, Allemagne) | secours de Postpass : rues, règles, parkings et bornes d'OpenStreetMap | coordonnées arrondies de la destination, adresse IP ; ses mentions légales annoncent des journaux gardés 14 jours |
| Ville de Paris — Paris Data, hébergée par Opendatasoft | règles de stationnement, informations du quartier | coordonnées arrondies de la destination, adresse IP |
| Serveurs des villes et des régions, nommés au § 5 bis | règles des rues ou places libres en direct, seulement pour une destination chez elles | coordonnées arrondies de la destination (à une centaine de mètres pour les rues, une dizaine pour les parkings) ou rien de localisé, adresse IP |
| Serveur Valhalla, exploité par FOSSGIS | limitations de vitesse et tunnels le long du trajet, pendant le guidage ; autres itinéraires, à l'ouverture de la vue d'ensemble ; chemin à pied | tracé de l'itinéraire arrondi au mètre ; à pied et pour les autres itinéraires, votre position et l'endroit où vous allez, arrondis au mètre ; sens de marche en roulant ; adresse IP |
| Serveur d'itinéraire OSRM, exploité par FOSSGIS | calcul de l'itinéraire, temps de conduite entre rues | point de départ arrondi au mètre, sens de marche en roulant, points de passage, destination, adresse IP |
| OpenFreeMap (Hyperknot Software Kft., Hongrie), via Cloudflare | fond de carte, ville en 3D | portions de carte affichées, adresse IP |
| Fondation OpenStreetMap | fond de carte de secours | portions de carte affichées, adresse IP |
| Supabase `[À COMPLÉTER]` | serveur communautaire de ParkRadar | zone élargie autour de la destination, adresse IP ; **[SI COMMUNAUTÉ ACTIVE]** en cas de partage : zone arrondie, identifiant aléatoire |
| Application de cartes du téléphone (Apple ou Google) | itinéraire en transports vers une voiture lointaine | l'endroit où vous êtes garé, à votre demande |
| Apple — Plans (iPhone seulement) | photo d'archive d'un parking, d'une borne ou d'une rue | coordonnées de cet endroit, adresse IP |

**5 bis. Serveurs des villes.** Seuls ceux de votre destination sont contactés.

- Règles des rues : San Francisco (`data.sf.gov`), Los Angeles
  (`data.lacity.org`), New York (`data.cityofnewyork.us`), Washington
  (`maps2.dcgis.dc.gov`), Seattle (`services.arcgis.com`), Vancouver
  (`opendata.vancouver.ca`), Calgary (`data.calgary.ca`), Londres
  (`opendata.camden.gov.uk`, `services1.arcgis.com`), Barcelone
  (`opendata-ajuntament.barcelona.cat`), Prague (`mp.iprpraha.cz`), Toulouse
  (`data.toulouse-metropole.fr`), Hong Kong (`portal.csdi.gov.hk`,
  `resource.data.one.gov.hk`), Brisbane (`data.brisbane.qld.gov.au`), Perth
  (`services7.arcgis.com`).
- Places libres des parkings : Nantes (`data.nantesmetropole.fr`), Strasbourg
  (`data.strasbourg.eu`), Bordeaux (`opendata.bordeaux-metropole.fr`), Orléans
  (`data.orleans-metropole.fr`), Lille (`data.lillemetropole.fr`), Montpellier
  (`portail-api-data.montpellier.fr`), Grenoble (`data.mobilites-m.fr`), Lyon
  (`download.data.grandlyon.com`, `data.grandlyon.com`), Gand
  (`data.stad.gent`), Bâle (`data.bs.ch`), Bologne
  (`opendata.comune.bologna.it`), Florence (`datigis.comune.fi.it`), Dortmund
  (`open-data.dortmund.de`), Valence (`geoportal.valencia.es`), Brno
  (`services6.arcgis.com`), Edmonton (`data.edmonton.ca`), Hong Kong
  (`api.data.gov.hk`), Singapour (`api.data.gov.sg`, `data.gov.sg`),
  Luxembourg (`feed.vdl.lu`), Pays-Bas (`npropendata.rdw.nl`),
  Bade-Wurtemberg (`api.mobidata-bw.de`).
- Tarifs des parkings, sans leurs places libres : Toulouse
  (`data.toulouse-metropole.fr`).

Ces services ne reçoivent pas votre identité. Chacun applique sa propre
politique de conservation ; l'éditeur ne la maîtrise pas.

Les liens que vous ouvrez depuis l'app (page officielle de paiement, règles
officielles, sites d'exploitants de parkings, pages de licence) s'ouvrent dans
votre navigateur.

**Transferts hors de l'Union européenne.** `[À COMPLÉTER : selon la région
Supabase retenue, le pays du serveur d'itinéraire et les serveurs des villes
situées hors de l'Union (Amérique du Nord, Royaume-Uni, Suisse, Hong Kong,
Singapour, Australie) ; la diffusion des cartes
passe par des réseaux mondiaux (Cloudflare, Fastly)]`

## 6. Durées de conservation

| Donnée | Où | Durée |
|---|---|---|
| Recherche, position exacte | serveurs de ParkRadar | jamais reçues |
| Zone élargie autour de la destination | serveur de ParkRadar | non enregistrée par le service ; journaux techniques de l'hébergeur : `[À COMPLÉTER]` |
| Signalement partagé **[SI COMMUNAUTÉ ACTIVE]** | serveur de ParkRadar | environ 24 heures |
| Données locales | votre appareil | voir la section 4 |
| Journaux des services tiers | chez chaque service | selon sa politique |

## 7. Vos droits

Vous disposez des droits d'accès, de rectification, d'effacement, de
limitation, d'opposition et de portabilité, du droit de retirer votre
consentement à tout moment, et du droit de définir des directives sur le sort
de vos données après votre décès.

En pratique :

- **Données locales** : elles sont sur votre appareil. « Effacer mes données
  locales », dans les réglages de l'app, les supprime ; désinstaller l'app
  aussi.
- **Position** : vous pouvez retirer l'autorisation dans les réglages du
  téléphone. La carte et la recherche restent utilisables ; le guidage ne
  l'est plus.
- **Notifications** : vous pouvez les refuser ou les couper dans les réglages
  du téléphone ; le compte à rebours reste visible dans l'app.
- **[SI COMMUNAUTÉ ACTIVE] Partage communautaire** : vous retirez votre
  consentement en choisissant « Sur cet appareil ». Les signalements déjà
  envoyés sont supprimés automatiquement au bout d'environ 24 heures.
  L'éditeur ne conserve que des empreintes et ne peut pas, à partir de
  celles-ci, retrouver les signalements d'une personne.

Pour toute demande : `[À COMPLÉTER : adresse e-mail]`. Vous pouvez aussi
adresser une réclamation à la CNIL (cnil.fr).

## 8. Sécurité

L'app n'accepte que des connexions chiffrées (HTTPS) vers ses services.

**[SI COMMUNAUTÉ ACTIVE]** Le serveur communautaire ne garde ni l'identifiant
d'installation ni l'adresse IP en clair, et la table des signalements n'est
pas accessible directement depuis l'extérieur.

## 9. Mineurs

ParkRadar s'adresse à des conducteurs. L'app ne demande ni âge ni identité.

## 10. Évolution de cette politique

Cette politique est mise à jour quand l'app change. La date d'entrée en
vigueur figure ci-dessous ; la version précédente reste disponible sur
demande.

Date d'entrée en vigueur : `[À COMPLÉTER]` — version de l'app : 1.5.0.

---

## Écarts restants avant publication

Ce que le code tient déjà : coordonnées arrondies avant l'envoi,
partage proposé seulement si le service répond, voiture garée jamais envoyée
d'office, bouton d'effacement, message d'autorisation iOS fidèle au code.
Références dans `FLUX_DE_DONNEES.md`.

Ce qui reste :

| # | Promesse du texte | État constaté le 13/11/2026 | À faire, et par qui |
|---|---|---|---|
| 1 | Signalements supprimés après 24 heures, empreintes seulement, lecture agrégée, table inaccessible (§ 3.5, § 8) | **Le serveur décrit dans le dépôt n'est pas déployé** : la lecture agrégée, le contrôle de santé et la fonction d'écriture répondent 404. L'ancienne table répond encore en lecture au rôle anonyme. L'app, elle, ne propose aucun partage dans cet état. | **Éditeur** : déployer `supabase/schema.sql` et la fonction, obtenir un `verify_backend.sh` vert, fermer l'ancienne table. Sinon, supprimer les passages **[SI COMMUNAUTÉ ACTIVE]**. |
| 2 | Publier sans la communauté | Corrigé dans le code après le relevé : sans service distant configuré, aucun partage n'est proposé et la place n'est mémorisée que sur l'appareil. | Rien à faire. |
| 3 | « Une zone élargie, pas le point exact » (§ 3.2) | Vrai. Corrigé dans le code après le relevé : le centre est calé sur une grille d'environ 100 m avant de construire le rectangle, le serveur ne peut donc situer la destination qu'à la cellule près. | Rien à faire. |
| 4 | « Le point de départ est envoyé au service d'itinéraire » (§ 3.3) | Vrai, arrondi au mètre, vers un serveur associatif sans contrat qui enregistre les requêtes. Durée de conservation inconnue. | **Éditeur** : lire la déclaration de FOSSGIS et compléter ; prévoir un serveur sous contrat avant une diffusion large. |
| 5 | Durées et hébergement chez les tiers (§ 5, § 6) | Non documentés pour Supabase, l'IGN, Opendatasoft, FOSSGIS, komoot (Photon), Geofabrik (Postpass) et les villes en direct. | **Éditeur** : compléter les `[À COMPLÉTER]`. |
| 5 bis | Recherche mondiale et lecture d'OpenStreetMap | Photon et Postpass répondent depuis des serveurs publics réservés aux essais et à un usage occasionnel. | **Éditeur** : instances propres ou sous contrat avant une diffusion large, puis mettre à jour § 3.1, § 3.2 et § 5. |
| 6 | Identifiant aléatoire « sans lien avec votre identité » (§ 3.5) | Vrai ; il n'expire pas tant que l'utilisateur n'efface pas ses données. | **Code**, facultatif : le renouveler périodiquement. |
| 7 | Carte mobilité inclusion « transmise à aucun service » (§ 4) | Vrai dans le code. Donnée révélant un handicap. | **Éditeur** : faire valider par un juriste ; ne jamais l'ajouter à un envoi. |
| 8 | Adresse publique de la politique | Apple exige une adresse de politique de confidentialité pour une app iOS. | **Éditeur** : publier ce texte et renseigner l'adresse. |
