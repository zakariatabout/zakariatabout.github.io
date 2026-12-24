/// Mots que l’espagnol dit autrement en Amérique, rangés sous la phrase française du code.
const latinAmericanTexts = <String, String>{
  'Recherche des places…': 'Buscando lugares…',
  'Règles et parkings du quartier': 'Reglas y estacionamientos de la zona',
  'Aucune place libre repérée': 'No se vio ningún lugar libre',
  'Toutes prises d’après les capteurs,': 'Todos ocupados según los sensores,',
  'Rien de permis à cette heure dans les rues voisines':
      'No se permite estacionar a esta hora en las calles cercanas',
  'Rien de permis à l’heure choisie dans les rues voisines':
      'No se permite estacionar a la hora elegida en las calles cercanas',
  'Règles de rue non chargées': 'No se cargaron las reglas de la calle',
  'La source n’a pas répondu. Réessayez dans un instant.':
      'La fuente no respondió. Vuelva a intentarlo en un momento.',
  '{distance}, par {count} rue où se garer':
      '{distance}, por {count} calle donde estacionar',
  '{distance}, par {count} rues où se garer':
      '{distance}, por {count} calles donde estacionar',
  '{count} place libre repérée': '{count} lugar libre detectado',
  '{count} places libres repérées': '{count} lugares libres detectados',
  'Vue par capteur': 'Visto por un sensor',
  'Vues par capteur': 'Vistos por sensores',
  '{count} rue où se garer': '{count} calle donde estacionar',
  '{count} rues où se garer': '{count} calles donde estacionar',
  'places permises, pas forcément libres':
      'lugares permitidos, no necesariamente libres',
  'Places permises, pas forcément libres':
      'Lugares permitidos, no necesariamente libres',
  'Recherche des parkings…': 'Buscando estacionamientos…',
  'Parkings non chargés': 'No se cargaron los estacionamientos',
  'La source n’a pas répondu': 'La fuente no respondió',
  'Aucun parking recensé': 'Ningún estacionamiento registrado',
  'Aucun parking accessible': 'Ningún estacionamiento accesible',
  '{count} parking à proximité': '{count} estacionamiento cerca',
  '{count} parkings à proximité': '{count} estacionamientos cerca',
  'places libres non publiées ici': 'lugares libres no publicados aquí',
  'places libres en direct pour {sources}':
      'lugares libres en vivo en {sources}',
  '{place} · disponibilité en direct': '{place} · disponibilidad en vivo',
  'Les zones sont dérivées de l’inventaire de stationnement de la Ville de Paris.':
      'Las zonas se obtienen del inventario de estacionamiento de la Ciudad de París.',
  'Impossible de charger les rues. Réessayez.':
      'No se pudieron cargar las calles. Vuelva a intentarlo.',
  'Aucun stationnement ParkRadar actif à libérer.':
      'No hay ningún estacionamiento activo de ParkRadar que liberar.',
  'Voiture garée ici': 'Auto estacionado aquí',
  'Ma voiture': 'Mi auto',
  '{count} place': '{count} lugar',
  '{count} places': '{count} lugares',
  'Parking': 'Estacionamiento',
  'Parking à étages': 'Estacionamiento de varios niveles',
  'Parking souterrain': 'Estacionamiento subterráneo',
  'Parking sur toit': 'Estacionamiento en azotea',
  'Parking en surface': 'Estacionamiento en superficie',
  'Parking couvert': 'Estacionamiento cubierto',
  'Prise domestique': 'Tomacorriente doméstico',
  'Rue barrée': 'Calle cerrada',
  'Zone à trafic limité': 'Zona de tránsito limitado',
  'Faites demi-tour': 'Dé vuelta en U',
  'Aucune voiture notée pour le moment.':
      'Todavía no hay ningún auto guardado.',
  'Je suis garé': 'Ya estacioné',
  'Le partage n’a pas pu s’ouvrir.': 'No se pudo abrir la opción de compartir.',
  'Où est la voiture': 'Dónde está el auto',
  'Je suis sur place{where}, je cherche où me garer.':
      'Ya estoy aquí{where}, buscando dónde estacionar.',
  'J’arrive vers {hour}{where}, le temps de me garer.':
      'Hora de llegada prevista: {hour}{where}, más el tiempo de estacionar.',
  'Fin du tour. Si rien ne convient, relancez un tour ou choisissez un parking.':
      'Fin del recorrido. Si nada le conviene, inicie otro recorrido o elija un estacionamiento.',
  'Fin du tour. Si vous n’avez pas trouvé de place, relancez un tour ou choisissez un parking couvert.':
      'Fin del recorrido. Si no encontró lugar, inicie otro recorrido o elija un estacionamiento cubierto.',
  'Réglages': 'Configuración',
  'Position à {error} près\u00A0: trop vague pour noter la voiture.':
      'Su ubicación solo se conoce con un margen de {error}: demasiado impreciso para guardar el auto.',
  'Démonstration terminée. Aucune place n’a été enregistrée.':
      'Demostración terminada. No se guardó ningún lugar.',
  'Votre voiture est notée là où vous l’avez laissée.':
      'Su auto está guardado donde lo dejó.',
  'Pas de GPS ici\u00A0: voiture notée au dernier point connu. Un repère aidera à la retrouver.':
      'Aquí no hay GPS: auto guardado en el último punto conocido. Una nota le ayudará a encontrarlo.',
  'Stationnement mémorisé pour cette session, mais la sauvegarde locale a échoué.':
      'Estacionamiento guardado para esta sesión, pero no se pudo almacenar en este dispositivo.',
  'Votre voiture est maintenant ici.': 'Su auto está ahora aquí.',
  'Voiture notée à {error} près\u00A0: un repère aidera à la retrouver.':
      'Auto guardado con un margen de {error}: una nota le ayudará a encontrarlo.',
  'Place libérée.': 'Lugar liberado.',
  'Place libérée, mais le nettoyage local a échoué.':
      'Lugar liberado, pero no se pudo borrar la copia de este dispositivo.',
  'Place libérée, mais le signal aux autres n’est pas parti.':
      'Lugar liberado, pero no se envió el aviso a los demás.',
  'Stationnement mémorisé ici\u00A0; le partage n’a pas pu se faire.':
      'Estacionamiento guardado aquí; no se pudo compartir.',
  'Partage confirmé, mais son état n’a pas pu être sauvegardé localement.':
      'Se ha compartido, pero no se pudo guardar el estado en este dispositivo.',
  'Mémoriser votre stationnement': 'Guardar dónde estacionó',
  'Marché demain près de votre voiture': 'Mañana hay mercado cerca de su auto',
  '{market} {from}. Le stationnement peut y être interdit\u00A0: vérifiez les panneaux.':
      '{market} {from}. Es posible que no se pueda estacionar allí: compruebe las señales.',
  'Voiture': 'Auto',
  'Lieux enregistrés, voiture garée, minuteur, réglages et historique seront supprimés de cet appareil. Cette action est définitive.':
      'Los lugares guardados, el auto estacionado, el temporizador, la configuración y el historial se eliminarán de este dispositivo. Esta acción no se puede deshacer.',
  'Place': 'Lugar',
  'Signal de place libérée dans cette zone il y a {age}':
      'Aviso de lugar liberado en esta zona hace {age}',
  'Signal de place prise dans cette zone il y a {age}':
      'Aviso de lugar ocupado en esta zona hace {age}',
  'Votre voiture est garée ici': 'Su auto está estacionado aquí',
  'Rue barrée\u00A0: {street}': 'Calle cerrada: {street}',
  'Impossible d’ouvrir ce lien.': 'No se pudo abrir este enlace.',
  'Voir les places autour de moi': 'Ver los lugares a mi alrededor',
  'Afficher les places une par une': 'Mostrar los lugares uno por uno',
  'Voir ma voiture': 'Ver mi auto',
  'Aucun lieu trouvé. Ajoutez le nom de la ville, ou appuyez longuement sur la carte.':
      'No se encontró ningún lugar. Añada el nombre de la ciudad o mantenga pulsado el mapa.',
  'Voiture garée': 'Auto estacionado',
  'Garé\u00A0?': '¿Ya estacionó?',
  'Pas trouvé de place\u00A0?': '¿No encuentra lugar?',
  'Touchez un trottoir pour lire sa règle':
      'Toque el borde de la acera para leer su regla',
  'Places payantes gratuites {until}': 'Lugares de pago gratuitos {until}',
  'Aucune place gratuite ici à cette heure · les places payantes le deviennent {at}':
      'Ningún lugar gratuito aquí a esta hora · los de pago serán gratuitos {at}',
  'Les places payantes deviennent gratuites {at}':
      'Los lugares de pago serán gratuitos {at}',
  '{count} gratuite': '{count} gratuito',
  '{count} gratuites': '{count} gratuitos',
  '{count} PMR': '{count} para discapacidad',
  'Places à proximité': 'Lugares cercanos',
  'Stationnement payant {until}.': 'Estacionamiento de pago {until}.',
  'Stationnement gratuit {until}.': 'Estacionamiento gratuito {until}.',
  'Parcmètres de la ville de Los Angeles. Point vert\u00A0: libre d’après son capteur\u00A0; gris\u00A0: occupé\u00A0; bleu\u00A0: sans capteur. Une place libre peut être prise avant votre arrivée.':
      'Parquímetros de la ciudad de Los Ángeles. Punto verde: libre según su sensor; gris: ocupado; azul: sin sensor. Un lugar libre puede ocuparse antes de que llegue.',
  'Règles relevées par les contributeurs d’OpenStreetMap\u00A0: rien ne dit si une place est libre, et le panneau sur place fait foi. Touchez un trottoir pour le détail.':
      'Reglas registradas por los colaboradores de OpenStreetMap: nada indica si un lugar está libre, y la señal de la calle es la que vale. Toque el borde de la acera para ver los detalles.',
  'Emplacements recensés par la Ville de Paris\u00A0: ils existent, mais rien ne dit s’ils sont libres. Touchez une pastille pour le détail.':
      'Lugares registrados por la Ciudad de París: existen, pero nada indica si están libres. Toque un punto para ver los detalles.',
  'Place trouvée': 'Lugar encontrado',
  'La voiture s’est arrêtée': 'El auto se detuvo',
  'Voiture restée à {distance}': 'El auto quedó a {distance}',
  'Non, je continue': 'No, sigo manejando',
  'Repère de la place': 'Nota sobre el lugar',
  'Étage, numéro de place…': 'Planta, número de lugar…',
  'Moto, scooter': 'Moto, scooter',
  'Stationnement interdit': 'Prohibido estacionar',
  'Réservé PMR (GIG-GIC)': 'Reservado para personas con discapacidad (GIG-GIC)',
  'Deux-roues motorisés': 'Motos y scooters',
  'Autocars': 'Autobuses de turismo',
  'Stationnement autorisé': 'Estacionamiento permitido',
  'Ticket HANDI à prendre sur une place payante.':
      'En un lugar de pago hay que sacar un ticket HANDI.',
  'Réservé PMR\u00A0: gratuit avec votre carte':
      'Reservado para personas con discapacidad: gratis con su tarjeta',
  'Zone de livraison partagée\u00A0: stationnement autorisé de {from} à {to}, le dimanche et les jours fériés.':
      'Zona de carga y descarga compartida: se permite estacionar de {from} a {to}, y los domingos y festivos.',
  'Réservé aux deux-roues motorisés': 'Reservado a motos y scooters',
  'Réservé aux autocars': 'Reservado a autobuses de turismo',
  'Emplacement réservé': 'Lugar reservado',
  'Réservé PMR': 'Reservado para personas con discapacidad',
  'Vérifiez sur place que votre carte est reconnue ici, et si la place est payante.':
      'Compruebe en el lugar que su tarjeta se reconoce aquí y si el lugar es de pago.',
  'Stationnement interdit {until}': 'Prohibido estacionar {until}',
  'Ensuite, stationnement interdit.': 'Después, prohibido estacionar.',
  'Règle écrite pour les voitures\u00A0: vérifiez-la pour votre deux-roues.':
      'Regla escrita para autos: compruébela para su moto.',
  'Avec une carte PMR, la gratuité dépend de la ville.':
      'Con una tarjeta de discapacidad, la gratuidad depende de la ciudad.',
  'Toutes': 'Todos',
  'Gratuites': 'Gratuitos',
  'PMR': 'Discapacidad',
  'place par place': 'lugar por lugar',
  'parkings en direct': 'estacionamientos en vivo',
  'rues et parkings en direct': 'calles y estacionamientos en vivo',
  'parkings et bornes': 'estacionamientos y cargadores',
  'parkings du quartier': 'estacionamientos de la zona',
  '{count} place libre': '{count} lugar libre',
  '{count} places libres': '{count} lugares libres',
  'à étages': 'de varios niveles',
  'Aller au parking conseillé': 'Ir al estacionamiento recomendado',
  'Aller au parking voisin': 'Ir al estacionamiento cercano',
  'Retrouver ma voiture': 'Encontrar mi auto',
  'Je suis garé ici': 'Estacioné aquí',
  'Autorisez la localisation de ce site dans les réglages du navigateur.':
      'Permita la ubicación de este sitio en la configuración del navegador.',
  'Autorisez la localisation de ParkRadar dans les réglages.':
      'Permita la ubicación de ParkRadar en la configuración.',
  'Avec votre carte mobilité inclusion «\u00A0stationnement\u00A0», le stationnement de surface est gratuit. Sur une place payante, prenez un Ticket HANDI (gratuit) ou référencez votre véhicule dans Handi’Stat.':
      'Con su tarjeta francesa de movilidad e inclusión («stationnement»), estacionar en la calle es gratis. En un lugar de pago, saque un ticket HANDI (gratuito) o registre su vehículo en Handi’Stat.',
  'Stationnement\u00A0: plus que {minutes}\u00A0min':
      'Estacionamiento: quedan {minutes}\u00A0min',
  'Stationnement terminé': 'Estacionamiento terminado',
  'Stationnement payant dans {minutes}\u00A0min':
      'Estacionamiento de pago en {minutes}\u00A0min',
  'Déplacez la voiture ou prenez un ticket.':
      'Mueva el auto o saque un ticket.',
  'Stationnement payant': 'Estacionamiento de pago',
  'Déplacez la voiture dans les {minutes}\u00A0min':
      'Mueva el auto en {minutes}\u00A0min',
  'Le stationnement va être interdit dans cette rue.':
      'Va a prohibirse estacionar en esta calle.',
  'Votre voiture n’a plus le droit de rester dans cette rue.':
      'Su auto ya no puede quedarse en esta calle.',
  'Parking {name}': 'Estacionamiento {name}',
  'Roulez doucement et lisez bien les panneaux.':
      'Maneje despacio y lea bien las señales.',
  'Roulez doucement et cherchez une place.':
      'Maneje despacio y busque un lugar.',
  'ParkRadar montre où se garer autour de votre destination, partout dans le monde\u00A0: les rues et leurs règles, les parkings et leurs prix, les bornes de recharge. Puis il vous y guide.':
      'ParkRadar muestra dónde estacionar alrededor de su destino, en todo el mundo: las calles y sus reglas, los estacionamientos y sus precios, las estaciones de carga. Y después le guía hasta allí.',
  'Ce sont des indications, pas des garanties\u00A0: aucune place n’est réservée, et une place annoncée libre peut être prise avant votre arrivée. La signalisation sur place prévaut toujours.':
      'Son indicaciones, no garantías: ningún lugar está reservado, y un lugar anunciado como libre puede ocuparse antes de que llegue. Las señales del lugar son siempre las que valen.',
  'Votre position n’est lue que quand l’app est à l’écran, et pendant un trajet, même écran verrouillé\u00A0: jusqu’à l’arrivée, ou dès que vous vous garez. Une fois que vous l’avez autorisée, elle vous situe sur la carte, vous guide et note où vous êtes garé. Vous êtes suivi sur cet appareil seulement\u00A0: ce qui en part est dit ci-dessous.':
      'Su ubicación solo se lee cuando la app está en pantalla y, durante un trayecto, también con la pantalla bloqueada: hasta la llegada, o en cuanto estaciona. Una vez que la autoriza, le sitúa en el mapa, le guía y anota dónde estacionó. El seguimiento se hace solo en este dispositivo: lo que sale de él se explica más abajo.',
  'Votre destination et les rues proposées, arrondies au mètre, sont envoyées au service d’itinéraire OSRM, exploité par l’association FOSSGIS, qui indique enregistrer les requêtes dans ses journaux. Quand un itinéraire part de votre position, elle y est jointe, arrondie elle aussi, avec votre sens de marche si vous roulez. Pendant le guidage, le tracé de la route part vers un autre serveur de la même association, Valhalla, qui rend les limitations de vitesse et les tunnels. Si vous regardez tout le trajet, il propose aussi d’autres itinéraires, à partir de votre position.':
      'Su destino y las calles propuestas, redondeados al metro, se envían al servicio de rutas OSRM, gestionado por la asociación FOSSGIS, que indica que registra las peticiones. Cuando una ruta sale de su ubicación, esta se adjunta, también redondeada, con el sentido de la marcha si está manejando. Durante la navegación, el trazado de la ruta se envía a otro servidor de la misma asociación, Valhalla, que devuelve los límites de velocidad y los túneles. Si mira todo el trayecto, también propone otras rutas a partir de su ubicación.',
  'Les coordonnées de votre destination, arrondies à une dizaine de mètres, partent vers Postpass (et, quand il est en panne ou lent, puis dans les dix minutes qui suivent, vers dresel.systems aussi), vers Paris Data si elle est à Paris, et vers la source de la ville quand elle publie ses places en direct\u00A0; les portions de carte affichées, vers OpenFreeMap et OpenStreetMap. Comme tout site web, ces services voient l’adresse IP de votre connexion.':
      'Las coordenadas de su destino, redondeadas a unos diez metros, se envían a Postpass (y, cuando está averiado o lento, y durante los diez minutos siguientes, también a dresel.systems), a Paris Data si está en París, y a la fuente de la ciudad cuando publica sus lugares en vivo; las partes del mapa que se muestran, a OpenFreeMap y OpenStreetMap. Como en cualquier sitio web, estos servicios ven la dirección IP de su conexión.',
  'Sont enregistrés sur cet appareil, sans copie chez ParkRadar\u00A0: l’endroit où vous êtes garé, votre minuteur, vos réglages, vos lieux et destinations récentes, et un historique de vos guidages (date, durée, résultat, sans position). Vous pouvez tout effacer dans Réglages. L’endroit exact où vous êtes garé ne part que si vous touchez «\u00A0Retrouver ma voiture\u00A0»\u00A0: arrondi au mètre, avec votre position, il va à ce serveur Valhalla, qui rend le chemin à pied\u00A0; de même pour une destination rejointe à pied. La boussole, elle, ne quitte pas votre téléphone.':
      'Se guardan en este dispositivo, sin copia en ParkRadar: dónde estacionó, su temporizador, su configuración, sus lugares y destinos recientes, y un historial de sus trayectos (fecha, duración, resultado, sin ubicación). Puede borrarlo todo en Configuración. El punto exacto donde estacionó solo sale si toca «Encontrar mi auto»: redondeado al metro, junto con su ubicación, va al servidor Valhalla, que devuelve el camino a pie; lo mismo ocurre con un destino al que va a pie. La brújula no sale de su teléfono.',
  'Partager votre heure d’arrivée ou l’endroit de la voiture, c’est vous qui le faites, à qui vous voulez. Le lien porte ce lieu et rien d’autre\u00A0: ni votre position du moment, ni votre nom. ParkRadar n’en garde aucune trace.':
      'Compartir su hora de llegada o el lugar del auto es decisión suya, y con quien usted quiera. El enlace lleva ese lugar y nada más: ni su ubicación actual ni su nombre. ParkRadar no conserva ningún rastro.',
  'Sur iPhone, ouvrir la fiche d’un parking, d’une borne ou d’une rue demande à Apple la photo de cet endroit. Votre position n’y est pas jointe.':
      'En el iPhone, abrir la ficha de un estacionamiento, de una estación de carga o de una calle pide a Apple la foto de ese lugar. Su ubicación no se incluye.',
  'Communauté, à Paris seulement\u00A0: pour afficher les signalements d’autres conducteurs, l’app envoie au serveur de ParkRadar une zone large autour de votre destination, pas le point exact. Partager votre stationnement est facultatif et n’est proposé que si ce service répond\u00A0: l’app envoie alors une zone arrondie d’environ {from} à {to} et un identifiant aléatoire propre à cette installation, jamais votre position exacte.':
      'Comunidad, solo en París: para mostrar los avisos de otros conductores, la app envía al servidor de ParkRadar una zona amplia alrededor de su destino, no el punto exacto. Compartir su estacionamiento es opcional y solo se propone si este servicio responde: la app envía entonces una zona redondeada de unos {from} a {to} y un identificador aleatorio propio de esta instalación, nunca su ubicación exacta.',
  'Stationnement sur voie publique (emplacements, zones tarifaires, secteurs résidentiels), noms des voies, stationnement en ouvrage, horodateurs, bornes Belib’, travaux perturbant la circulation, marchés découverts, secteurs Paris Respire. Ville de Paris, données lues en direct, sous licence ODbL.':
      'Estacionamiento en la vía pública (lugares, zonas tarifarias, sectores residenciales), nombres de las calles, estacionamientos, parquímetros, cargadores Belib’, obras que afectan a la circulación, mercados al aire libre, sectores Paris Respire. Ciudad de París, datos leídos en vivo, bajo licencia ODbL.',
  'Jeu «\u00A0Zone à Trafic Limité (ZTL)\u00A0». Ville de Paris, données lues en direct, sous Licence Ouverte (Etalab).':
      'Conjunto de datos «Zone à Trafic Limité (ZTL)». Ciudad de París, datos leídos en vivo, bajo Licence Ouverte (Etalab).',
  'Rues, règles de stationnement, parkings et bornes du monde entier, relevés par les contributeurs d’OpenStreetMap (ODbL) et lus par le service Postpass.':
      'Calles, reglas de estacionamiento, estacionamientos y cargadores de todo el mundo, registrados por los colaboradores de OpenStreetMap (ODbL) y leídos por el servicio Postpass.',
  'Photos des rues, sur iPhone. Ce sont des photos d’archive, à la date écrite dessous\u00A0: elles montrent l’endroit, pas les places libres.':
      'Fotos de las calles, en el iPhone. Son fotos de archivo, de la fecha escrita debajo: muestran el lugar, no los lugares libres.',
  'Places libres des parkings publics de Nantes, sous licence ODbL.':
      'Lugares libres de los estacionamientos públicos de Nantes, bajo licencia ODbL.',
  'Places libres des parkings de Strasbourg, sous Licence Ouverte (Etalab).':
      'Lugares libres de los estacionamientos de Estrasburgo, bajo Licence Ouverte (Etalab).',
  'Places libres des parkings de Gand, sous licence Gratis Hergebruik.':
      'Lugares libres de los estacionamientos de Gante, bajo licencia Gratis Hergebruik.',
  'Places libres des parkings de Hong Kong, publiées sur DATA.GOV.HK.':
      'Lugares libres de los estacionamientos de Hong Kong, publicados en DATA.GOV.HK.',
  'Places libres des parkings du Bade-Wurtemberg (Stuttgart, Fribourg, Heidelberg, Karlsruhe…), avec les villes qui les fournissent.':
      'Lugares libres de los estacionamientos de Baden-Wurtemberg (Stuttgart, Friburgo, Heidelberg, Karlsruhe…), con las ciudades que los facilitan.',
  'Les données changent d’une ville à l’autre. Hors de Paris et de Los Angeles, les règles des rues viennent de contributeurs bénévoles et manquent dans beaucoup de quartiers\u00A0: l’app le dit alors, et propose les parkings.':
      'Los datos cambian de una ciudad a otra. Fuera de París y de Los Ángeles, las reglas de las calles vienen de colaboradores voluntarios y faltan en muchos barrios: la app lo dice entonces y propone los estacionamientos.',
  'Les places libres en direct ne sont connues que dans les parkings et sur les places équipées de capteurs des villes citées ci-dessus.':
      'Los lugares libres en vivo solo se conocen en los estacionamientos y en los lugares con sensor de las ciudades citadas más arriba.',
  'Pas de trafic en direct\u00A0: l’heure d’arrivée ne compte pas les bouchons, et l’itinéraire ne contourne pas les travaux.':
      'Sin tránsito en vivo: la hora de llegada no cuenta los embotellamientos, y la ruta no evita las obras.',
  'Même officielles, les données peuvent être incomplètes ou anciennes\u00A0: fiez-vous aux panneaux.':
      'Aunque sean oficiales, los datos pueden estar incompletos o ser antiguos: confíe en las señales.',
  'Les signalements de la communauté sont des indices de courte durée, jamais la preuve qu’une place vous attend.':
      'Los avisos de la comunidad son indicios de corta duración, nunca la prueba de que le espera un lugar.',
  '€ payant · 0\u00A0€ gratuit · ×N places':
      '€ de pago · 0\u00A0€ gratis · ×N lugares',
  'environ {count} place': 'aprox. {count} lugar',
  'environ {count} places': 'aprox. {count} lugares',
  'La Ville rattache cet emplacement à un marché\u00A0: les jours de marché, fiez-vous aux panneaux.':
      'La Ciudad asocia este lugar a un mercado: los días de mercado, confíe en las señales.',
  'Zone de stationnement {zone}.': 'Zona de estacionamiento {zone}.',
  'Aucune place libre': 'Ningún lugar libre',
  'Ma voiture est ici': 'Mi auto está aquí',
  'Rues connues où se garer': 'Calles conocidas donde estacionar',
  'L’app ne sait pas si l’on peut se garer dans ces rues\u00A0: seul le panneau sur place le dit. Rues privées, ponts et tunnels sont écartés.':
      'La app no sabe si se puede estacionar en estas calles: solo lo dice la señal del lugar. Se descartan las calles privadas, los puentes y los túneles.',
  'Places relevées par la Ville de Paris{years}\u00A0: le panneau sur place fait foi.':
      'Lugares registrados por la Ciudad de París{years}: vale la señal del lugar.',
  'Parcmètres et capteurs de la ville de Los Angeles (LADOT). Une place libre peut être prise avant votre arrivée.':
      'Parquímetros y sensores de la ciudad de Los Ángeles (LADOT). Un lugar libre puede ocuparse antes de que llegue.',
  '≈\u00A0: nombre estimé d’après la longueur du trottoir.':
      '≈: número estimado según la longitud de la acera.',
  'Un parking à proximité': 'Un estacionamiento cerca',
  'Voir les {count} parkings à proximité':
      'Ver los {count} estacionamientos cercanos',
  'Les parkings n’ont pas pu être chargés cette fois.':
      'Esta vez no se pudieron cargar los estacionamientos.',
  'OpenStreetMap ne connaît aucun parking ouvert au public autour de cette adresse.':
      'OpenStreetMap no conoce ningún estacionamiento abierto al público alrededor de esta dirección.',
  'Voir tous les parkings': 'Ver todos los estacionamientos',
  'Parkings de la Ville de Paris, complétés par OpenStreetMap.':
      'Estacionamientos de la Ciudad de París, completados con OpenStreetMap.',
  'Les parkings de la Ville de Paris n’ont pas pu être chargés cette fois\u00A0: la liste est incomplète.':
      'Esta vez no se pudieron cargar los estacionamientos de la Ciudad de París: la lista está incompleta.',
  'Les parkings privés d’OpenStreetMap n’ont pas pu être chargés cette fois\u00A0: la liste est incomplète.':
      'Esta vez no se pudieron cargar los estacionamientos privados de OpenStreetMap: la lista está incompleta.',
  'Les parkings d’OpenStreetMap n’ont pas pu être chargés cette fois\u00A0: la liste est incomplète.':
      'Esta vez no se pudieron cargar los estacionamientos de OpenStreetMap: la lista está incompleta.',
  'Parkings relevés dans OpenStreetMap.':
      'Estacionamientos registrados en OpenStreetMap.',
  'Les places libres n’ont pas pu être chargées.':
      'No se pudieron cargar los lugares libres.',
  'Places libres\u00A0: {sources}.': 'Lugares libres: {sources}.',
  'Bornes Belib’, état publié en direct par la Ville de Paris. Une borne libre peut être prise avant votre arrivée.':
      'Cargadores Belib’, estado publicado en vivo por la Ciudad de París. Un cargador libre puede ocuparse antes de que llegue.',
  'Bornes relevées dans OpenStreetMap, sans état en direct.':
      'Cargadores registrados en OpenStreetMap, sin estado en vivo.',
  'Recherche des places en cours': 'Buscando lugares',
  'Une place peut se libérer avant votre arrivée.':
      'Puede quedar libre un lugar antes de que llegue.',
  'Tarif voiture': 'Precio para autos',
  '{count} place PMR': '{count} lugar para discapacidad',
  '{count} places PMR': '{count} lugares para discapacidad',
  '{count} place avec recharge': '{count} lugar con carga eléctrica',
  '{count} places avec recharge': '{count} lugares con carga eléctrica',
  '{count} place moto': '{count} lugar para motos',
  '{count} places moto': '{count} lugares para motos',
  'Parking relais': 'Estacionamiento de transferencia',
  'Places libres non publiées': 'Lugares libres no publicados',
  'Rue barrée à proximité': 'Calle cerrada cerca',
  'Stationnement en voirie · zone\u00A0{zone}':
      'Estacionamiento en la calle · zona\u00A0{zone}',
  'Si vous vous garez {when} ({vehicle}, tarif visiteur)':
      'Si estaciona {when} ({vehicle}, tarifa de visitante)',
  'voiture': 'auto',
  'Le stationnement redevient gratuit à {hour}\u00A0: seules les heures payantes sont comptées.':
      'Estacionar vuelve a ser gratis a las {hour}: solo se cuentan las horas de pago.',
  'Durée maximale au même emplacement': 'Duración máxima en el mismo lugar',
  'Les jours de marché, le stationnement peut être interdit sur l’emprise et autour\u00A0: fiez-vous aux panneaux, pas à la carte.':
      'Los días de mercado, puede estar prohibido estacionar en su recinto y alrededor: confíe en las señales, no en el mapa.',
  'Parkings': 'Estacionamientos',
  'Rues, règles, parkings et prix s’affichent.':
      'Aparecen calles, reglas, estacionamientos y precios.',
  'Aucune place n’est réservée ni garantie.':
      'Ningún lugar está reservado ni garantizado.',
  'Votre voiture est sur l’emprise publiée de ce marché, ou tout contre.':
      'Su auto está en el recinto publicado de este mercado, o justo al lado.',
  'Emprise du marché à environ {distance} de votre voiture.':
      'Recinto del mercado a unos {distance} de su auto.',
  'Le stationnement peut y être interdit ce jour-là\u00A0: fiez-vous aux panneaux.':
      'Puede estar prohibido estacionar allí ese día: confíe en las señales.',
  'Garé à l’instant': 'Estacionado ahora mismo',
  'Garé il y a {duration}': 'Estacionado hace {duration}',
  'Garé il y a {count} jour': 'Estacionado hace {count} día',
  'Garé il y a {count} jours': 'Estacionado hace {count} días',
  'voiture {where}': 'auto {where}',
  'Stationnement enregistré': 'Estacionamiento guardado',
  'Je libère ma place': 'Dejo mi lugar',
  'Dire à un proche où est garée la voiture':
      'Decir a alguien dónde está estacionado el auto',
  'Gratuit avec votre carte · Ticket HANDI sur place payante':
      'Gratis con su tarjeta · Ticket HANDI en lugares de pago',
  'Les coûts sont des estimations au tarif visiteur\u00A0; ParkRadar ne paie pas à votre place et ne sait pas ce que vous avez réellement réglé. Durée maximale\u00A0: 6 heures au même emplacement.':
      'Los costos son estimaciones con la tarifa de visitante; ParkRadar no paga por usted y no sabe lo que ha pagado realmente. Duración máxima: 6 horas en el mismo lugar.',
  'aucune vue libre': 'ninguno visto libre',
  'Partir vers {place}': 'Ir en auto a {place}',
  'Partir vers le domicile': 'Ir en auto a casa',
  'Partir vers le travail': 'Ir en auto al trabajo',
  'Places réservées, et voirie gratuite à Paris':
      'Lugares reservados, y calle gratuita en París',
  'Me garer à côté': 'Estacionar al lado',
  'C’est ma voiture': 'Es mi auto',
  'C’est ma voiture\u00A0: la garder en mémoire': 'Es mi auto: recordarlo',
  'État publié en direct\u00A0: une borne libre peut être prise avant votre arrivée.':
      'Estado publicado en vivo: un cargador libre puede ocuparse antes de que llegue.',
  'On y cherche une place': 'Aquí se busca un lugar',
  'Cet appareil n’a que sa voix de base. Vous pouvez en télécharger une plus naturelle\u00A0: Réglages › Accessibilité › Lire et énoncer (ou Contenu énoncé) › Voix › {language}.':
      'Este dispositivo solo tiene su voz básica. Puede descargar una más natural: Configuración › Accesibilidad › Leer y hablar (o Contenido leído) › Voces › {language}.',
  'Pour en ajouter\u00A0: Paramètres › Accessibilité › Sortie de la synthèse vocale.':
      'Para añadir más: Configuración › Accesibilidad › Salida de síntesis de voz.',
  'Voiture retrouvée': 'Auto encontrado',
  'Votre voiture est tout près': 'Su auto está muy cerca',
  'Voiture à {distance}': 'Auto a {distance}',
  'Où voulez-vous vous garer\u00A0?': '¿Dónde quiere estacionar?',
  'Cherchez une adresse, dans n’importe quelle ville\u00A0: rues, parkings et bornes autour d’elle.':
      'Busque una dirección en cualquier ciudad: calles, estacionamientos y cargadores a su alrededor.',
  'Aller au parking': 'Ir al estacionamiento',
  'Aller au parking, {street}': 'Ir al estacionamiento de {street}',
};
