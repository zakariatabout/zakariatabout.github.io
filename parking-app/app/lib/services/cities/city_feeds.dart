import 'calgary.dart';
import 'city_feed.dart';
import 'los_angeles.dart';
import 'new_york.dart';
import 'san_francisco.dart';
import 'seattle.dart';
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
];
