import 'package:flutter/foundation.dart' show kIsWeb;

import 'dutch_live.dart';
import 'french_live.dart';
import 'hong_kong_live.dart';
import 'live_feed.dart';
import 'opendatasoft_live.dart';
import 'park_api_live.dart';
import 'singapore_live.dart';
import 'world_live.dart';

/// Villes et exploitants qui publient leurs places libres en direct.
///
/// Conditions pour entrer ici : une source officielle, sans clé, sous une
/// licence ouverte qui permet un usage commercial, et qui date ses relevés.
/// Quand deux zones se recouvrent, la première l'emporte : les villes passent
/// avant les régions.
final List<LiveFeed> liveFeeds = [
  ...opendatasoftFeeds,
  ...frenchFeeds,
  ...worldFeeds,
  const HongKongGarages(),
  const SingaporeGarages(),
  // Leurs serveurs ne répondent pas aux pages web.
  if (!kIsWeb) ...[luxembourgFeed, const DutchLiveGarages()],
  const ParkApiGarages(),
];
