/// Mots que l’anglais dit autrement hors d’Amérique du Nord, rangés sous la phrase française du code.
const britishTexts = <String, String>{
  'Règles et parkings du quartier': 'Rules and car parks in the area',
  'Recherche des parkings…': 'Looking for car parks…',
  'Parkings non chargés': 'Car parks not loaded',
  'Aucun parking recensé': 'No car park listed',
  'Aucun parking accessible': 'No car park open to the public',
  '{count} parking à proximité': '{count} car park nearby',
  '{count} parkings à proximité': '{count} car parks nearby',
  'Parking': 'Car park',
  'Parking à étages': 'Multi-storey car park',
  'Parking souterrain': 'Underground car park',
  'Parking sur toit': 'Rooftop car park',
  'Parking en surface': 'Open-air car park',
  'Parking couvert': 'Covered car park',
  'Prise domestique': 'Household socket',
  'Impasse': 'No through road',
  'Prenez la bretelle': 'Take the slip road',
  'Prenez la bretelle à gauche': 'Take the slip road on the left',
  'Prenez la bretelle à droite': 'Take the slip road on the right',
  'kilomètres par heure': 'kilometres per hour',
  'Fin du tour. Si rien ne convient, relancez un tour ou choisissez un parking.':
      'End of the loop. If nothing suits you, start another loop or choose a car park.',
  'Fin du tour. Si vous n’avez pas trouvé de place, relancez un tour ou choisissez un parking couvert.':
      'End of the loop. If you haven’t found a space, start another loop or choose a car park.',
  'En transports': 'By public transport',
  'Recentrer sur ma position': 'Recentre on my location',
  'Touchez un trottoir pour lire sa règle': 'Tap a kerb to read its rule',
  'Parcmètres de la ville de Los Angeles. Point vert\u00A0: libre d’après son capteur\u00A0; gris\u00A0: occupé\u00A0; bleu\u00A0: sans capteur. Une place libre peut être prise avant votre arrivée.':
      'City of Los Angeles parking meters. Green dot: available according to its sensor; grey: taken; blue: no sensor. An available space may be taken before you arrive.',
  'Règles relevées par les contributeurs d’OpenStreetMap\u00A0: rien ne dit si une place est libre, et le panneau sur place fait foi. Touchez un trottoir pour le détail.':
      'Rules recorded by OpenStreetMap contributors: nothing says whether a space is available, and the sign on site prevails. Tap a kerb for details.',
  'Retiré des favoris.': 'Removed from favourites.',
  'Ajouté aux favoris.': 'Added to favourites.',
  'Informations et licences cartographiques': 'Map information and licences',
  'Autocars': 'Coaches',
  'Réservé aux autocars': 'Coaches only',
  'Vérifiez sur place que votre carte est reconnue ici, et si la place est payante.':
      'Check on site that your permit is recognised here, and whether the space is paid.',
  'parkings en direct': 'live car parks',
  'rues et parkings en direct': 'streets and live car parks',
  'parkings et bornes': 'car parks and chargers',
  'parkings du quartier': 'neighbourhood car parks',
  'à étages': 'multi-storey',
  'en surface': 'open-air',
  'Aller au parking conseillé': 'Go to the suggested car park',
  'Aller au parking voisin': 'Go to the car park nearby',
  'Parking {name}': '{name} car park',
  'ParkRadar montre où se garer autour de votre destination, partout dans le monde\u00A0: les rues et leurs règles, les parkings et leurs prix, les bornes de recharge. Puis il vous y guide.':
      'ParkRadar shows where to park around your destination, anywhere in the world: streets and their rules, car parks and their prices, charging stations. Then it guides you there.',
  'Votre destination et les rues proposées, arrondies au mètre, sont envoyées au service d’itinéraire OSRM, exploité par l’association FOSSGIS, qui indique enregistrer les requêtes dans ses journaux. Quand un itinéraire part de votre position, elle y est jointe, arrondie elle aussi, avec votre sens de marche si vous roulez. Pendant le guidage, le tracé de la route part vers un autre serveur de la même association, Valhalla, qui rend les limitations de vitesse et les tunnels. Si vous regardez tout le trajet, il propose aussi d’autres itinéraires, à partir de votre position.':
      'Your destination and the suggested streets, rounded to the nearest metre, are sent to the OSRM routing service run by the FOSSGIS association, which says it logs requests. When a route starts from your location, that location is sent too, also rounded, with your heading if you are driving. During guidance, the shape of the route goes to another server of the same association, Valhalla, which returns speed limits and tunnels. If you look at the whole trip, it also suggests other routes from your location.',
  'Votre recherche part vers le service d’adresses de l’IGN et, pour le reste du monde, vers Photon et Postpass, avec votre région arrondie à une dizaine de kilomètres pour classer les réponses.':
      'Your search goes to the French mapping agency’s (IGN) address service and, for the rest of the world, to Photon and Postpass, with your region rounded to about ten kilometres to rank the answers.',
  'Les coordonnées de votre destination, arrondies à une dizaine de mètres, partent vers Postpass (et, quand il est en panne ou lent, puis dans les dix minutes qui suivent, vers dresel.systems aussi), vers Paris Data si elle est à Paris, et vers la source de la ville quand elle publie ses places en direct\u00A0; les portions de carte affichées, vers OpenFreeMap et OpenStreetMap. Comme tout site web, ces services voient l’adresse IP de votre connexion.':
      'Your destination’s coordinates, rounded to about ten metres, go to Postpass (and, when it is down or slow, and for the ten minutes after that, to dresel.systems too), to Paris Data if it is in Paris, and to the city’s own source when it publishes live spaces; the parts of the map on screen go to OpenFreeMap and OpenStreetMap. As with any website, these services see your connection’s IP address.',
  'Sont enregistrés sur cet appareil, sans copie chez ParkRadar\u00A0: l’endroit où vous êtes garé, votre minuteur, vos réglages, vos lieux et destinations récentes, et un historique de vos guidages (date, durée, résultat, sans position). Vous pouvez tout effacer dans Réglages. L’endroit exact où vous êtes garé ne part que si vous touchez «\u00A0Retrouver ma voiture\u00A0»\u00A0: arrondi au mètre, avec votre position, il va à ce serveur Valhalla, qui rend le chemin à pied\u00A0; de même pour une destination rejointe à pied. La boussole, elle, ne quitte pas votre téléphone.':
      'Stored on this device, with no copy at ParkRadar: where you parked, your timer, your settings, your places and recent destinations, and a history of your trips (date, duration, result, no location). You can erase everything in Settings. The exact spot where you parked leaves the device only if you tap “Find my car”: rounded to the nearest metre, along with your location, it goes to the Valhalla server, which returns the walking route; the same goes for a destination you walk to. The compass never leaves your phone.',
  'Sur iPhone, ouvrir la fiche d’un parking, d’une borne ou d’une rue demande à Apple la photo de cet endroit. Votre position n’y est pas jointe.':
      'On iPhone, opening the details of a car park, a charging station or a street asks Apple for a photo of that place. Your location is not included.',
  'Stationnement sur voie publique (emplacements, zones tarifaires, secteurs résidentiels), noms des voies, stationnement en ouvrage, horodateurs, bornes Belib’, travaux perturbant la circulation, marchés découverts, secteurs Paris Respire. Ville de Paris, données lues en direct, sous licence ODbL.':
      'On-street parking (spaces, rate zones, resident areas), street names, car parks, pay machines, Belib’ chargers, roadworks affecting traffic, open-air markets, Paris Respire areas. City of Paris, data read live, under the ODbL.',
  'Rues, règles de stationnement, parkings et bornes du monde entier, relevés par les contributeurs d’OpenStreetMap (ODbL) et lus par le service Postpass.':
      'Streets, parking rules, car parks and chargers worldwide, recorded by OpenStreetMap contributors (ODbL) and read through the Postpass service.',
  'Places libres des parkings publics de Nantes, sous licence ODbL.':
      'Available spaces in Nantes public car parks, under the ODbL.',
  'Places libres des parkings de Strasbourg, sous Licence Ouverte (Etalab).':
      'Available spaces in Strasbourg car parks, under the Licence Ouverte (Etalab).',
  'Places libres des parkings de Gand, sous licence Gratis Hergebruik.':
      'Available spaces in Ghent car parks, under the Gratis Hergebruik licence.',
  'Places libres des parkings du Bade-Wurtemberg (Stuttgart, Fribourg, Heidelberg, Karlsruhe…), avec les villes qui les fournissent.':
      'Available spaces in car parks in Baden-Württemberg (Stuttgart, Freiburg, Heidelberg, Karlsruhe…), with the cities that provide them.',
  'Les données changent d’une ville à l’autre. Hors de Paris et de Los Angeles, les règles des rues viennent de contributeurs bénévoles et manquent dans beaucoup de quartiers\u00A0: l’app le dit alors, et propose les parkings.':
      'Data varies from city to city. Outside Paris and Los Angeles, street rules come from volunteer contributors and are missing in many neighbourhoods: the app then says so, and suggests car parks.',
  'Les places libres en direct ne sont connues que dans les parkings et sur les places équipées de capteurs des villes citées ci-dessus.':
      'Live spaces are known only in the car parks and at the sensor-equipped spaces of the cities listed above.',
  'Pas de trafic en direct\u00A0: l’heure d’arrivée ne compte pas les bouchons, et l’itinéraire ne contourne pas les travaux.':
      'No live traffic: the arrival time doesn’t include congestion, and the route doesn’t avoid roadworks.',
  'Sources et licences': 'Sources and licences',
  'Retirer des favoris': 'Remove from favourites',
  'Ajouter aux favoris': 'Add to favourites',
  '≈\u00A0: nombre estimé d’après la longueur du trottoir.':
      '≈: number estimated from the length of the kerb.',
  'Un parking à proximité': 'A car park nearby',
  'Voir les {count} parkings à proximité': 'See all {count} car parks nearby',
  'Les parkings n’ont pas pu être chargés cette fois.':
      'The car parks couldn’t be loaded this time.',
  'OpenStreetMap ne connaît aucun parking ouvert au public autour de cette adresse.':
      'OpenStreetMap knows of no public car park around this address.',
  'Voir tous les parkings': 'See all car parks',
  'Parkings de la Ville de Paris, complétés par OpenStreetMap.':
      'City of Paris car parks, completed by OpenStreetMap.',
  'Les parkings de la Ville de Paris n’ont pas pu être chargés cette fois\u00A0: la liste est incomplète.':
      'The City of Paris car parks couldn’t be loaded this time: the list is incomplete.',
  'Les parkings privés d’OpenStreetMap n’ont pas pu être chargés cette fois\u00A0: la liste est incomplète.':
      'OpenStreetMap’s private car parks couldn’t be loaded this time: the list is incomplete.',
  'Les parkings d’OpenStreetMap n’ont pas pu être chargés cette fois\u00A0: la liste est incomplète.':
      'OpenStreetMap’s car parks couldn’t be loaded this time: the list is incomplete.',
  'Parkings relevés dans OpenStreetMap.':
      'Car parks recorded in OpenStreetMap.',
  '{count} chantier': '{count} roadworks site',
  '{count} chantiers': '{count} roadworks sites',
  'Horodateur à {distance}': 'Pay machine {distance} away',
  'Payant du lundi au samedi de {from} à {to}, hors dimanches et jours fériés (Ville de Paris). Tarifs issus du jeu de données «\u00A0zones tarifaires\u00A0»\u00A0; les horodateurs proviennent d’un relevé de 2024. Le prix affiché sur place ou dans l’application de paiement fait foi.':
      'Paid parking Monday to Saturday from {from} to {to}, except Sundays and public holidays (City of Paris). Prices come from the “zones tarifaires” dataset; pay machines come from a 2024 survey. The price shown on site or in the payment app prevails.',
  'Travaux perturbant la circulation': 'Roadworks affecting traffic',
  'Parkings': 'Car parks',
  'Rues, règles, parkings et prix s’affichent.':
      'Streets, rules, car parks and prices appear.',
  '{count} point de charge': '{count} charging point',
  '{count} points de charge': '{count} charging points',
  'Touchez un trait gris pour changer': 'Tap a grey line to switch',
  'Favori': 'Favourite',
  'Mètres et kilomètres': 'Metres and kilometres',
  'ascenseur': 'lift',
  'puis ascenseur': 'then lift',
  'Cherchez une adresse, dans n’importe quelle ville\u00A0: rues, parkings et bornes autour d’elle.':
      'Search for an address in any city: streets, car parks and chargers around it.',
  'Aller au parking': 'Go to the car park',
  'Aller au parking, {street}': 'Go to the car park on {street}',
};
