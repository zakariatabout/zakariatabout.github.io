# flutter_scene_importer, sans son convertisseur

Copie de [`flutter_scene_importer` 0.9.0-0](https://pub.dev/packages/flutter_scene_importer)
(Brandon DeRosier, licence MIT, voir `LICENSE`), que `vector_tile_renderer`
demande à travers `flutter_scene`.

**Pourquoi une copie.** À chaque compilation neuve, l'original télécharge et
compile un convertisseur de modèles 3D (`.glb`) dont ParkRadar ne se sert pas.
Il lui faut un état précis de `syoyo/tinygltf` ; le 24/12/2026, ce dépôt a
réécrit son historique, et plus aucune compilation neuve n'aboutissait :

    fatal: unable to read tree (4fea26f6c8652f545560807bccc934cf0cdd86dd)

**Ce qui change.** Le code lu par l'app (`importer.dart`, `flatbuffer.dart`,
`constants.dart`, `generated/`, `third_party/`) est celui de l'original, au
caractère près. L'outil de compilation (`hook/`, C++) n'y est plus, et
`offline_import.dart` ne fait rien : le fichier qu'il produisait est déjà là.

**Quand l'enlever.** Dès que `vector_tile_renderer` n'aura plus besoin de
`flutter_scene_importer`, ou que celui-ci ne téléchargera plus rien : retirer
`dependency_overrides` de `pubspec.yaml`, puis ce dossier.
