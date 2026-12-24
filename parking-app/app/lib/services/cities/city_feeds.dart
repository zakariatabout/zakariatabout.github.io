import 'barcelona.dart';
import 'brisbane.dart';
import 'calgary.dart';
import 'camden.dart';
import 'city_feed.dart';
import 'hong_kong.dart';
import 'los_angeles.dart';
import 'new_york.dart';
import 'perth.dart';
import 'prague.dart';
import 'san_francisco.dart';
import 'seattle.dart';
import 'toulouse.dart';
import 'transport_for_london.dart';
import 'vancouver.dart';
import 'washington.dart';

/// Villes dont l'app lit l'inventaire officiel.
///
/// Conditions pour entrer ici : publié par la ville ou son exploitant, sans
/// clé, lisible depuis un navigateur, sous une licence ouverte qui permet un
/// usage commercial, relue à sa source.
List<CityFeed> cityFeeds({DateTime Function()? clock}) => [
  LosAngeles(clock: clock),
  const SanFrancisco(),
  const NewYork(),
  const Washington(),
  const Seattle(),
  const Vancouver(),
  const Calgary(),
  const Camden(),
  const TransportForLondon(),
  const Barcelona(),
  const Prague(),
  const Toulouse(),
  HongKong(clock: clock),
  const Brisbane(),
  const Perth(),
];
