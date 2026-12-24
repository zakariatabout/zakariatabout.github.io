#!/usr/bin/env bash
# Prépare la source native dont le moteur de carte vectorielle a besoin pour
# se compiler sur une machine neuve (intégration continue, nouveau poste).
#
# Pourquoi ce script existe : `flutter_scene_importer` 0.9.0-0 (dépendance de
# `vector_tile_renderer` 7.0.0-beta.1) télécharge tinygltf à la compilation,
# au commit 4fea26f6c8652f545560807bccc934cf0cdd86dd. Le projet tinygltf a
# depuis réécrit son historique pour retirer un exécutable Windows : ce commit
# n'est plus joignable par un clonage ordinaire, et `flutter test` comme
# `flutter build` échouent avec « unable to read tree ». Le commit réécrit
# ci-dessous contient exactement les mêmes sources (seul
# `tools/windows/premake5.exe` a disparu) ; l'empreinte de `tiny_gltf.h` est
# contrôlée avant usage.
#
# Depuis la 1.7, le dépôt embarque ce paquet sans son outil 3D
# (`app/third_party/flutter_scene_importer`) : il n'y a plus rien à préparer.
# Le reste ne sert que si l'on revient au paquet publié.
#
# Le script ne touche qu'au dossier `build/` du paquet dans le cache pub. Il
# ne fait rien si la source est déjà en place. Usage :
#   ./parking-app/prepare_native_deps.sh [dossier du paquet flutter_scene_importer]
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
app_dir="$script_dir/app"

TINYGLTF_REPOSITORY="https://github.com/syoyo/tinygltf.git"
TINYGLTF_COMMIT="ffa2c665f9dc26d7cefc7dec059dade502439984"
TINYGLTF_HEADER_SHA256="1146a06ff52d5ea3b8d1ceeaec6a697e0427d95b55ac766ac54bbd84833d01ba"

package_dir="${1:-}"
if [[ -z "$package_dir" ]]; then
  package_config="$app_dir/.dart_tool/package_config.json"
  if [[ ! -f "$package_config" ]]; then
    echo "Dépendances non résolues : lancer d'abord « flutter pub get » dans $app_dir." >&2
    exit 1
  fi
  package_dir="$(python3 - "$package_config" <<'PY'
import json
import sys
from urllib.parse import unquote, urlparse

with open(sys.argv[1], encoding="utf-8") as handle:
    packages = json.load(handle)["packages"]
for package in packages:
    if package["name"] == "flutter_scene_importer":
        print(unquote(urlparse(package["rootUri"]).path))
        break
PY
)"
fi

if [[ -z "$package_dir" ]]; then
  echo "flutter_scene_importer absent des dépendances : rien à préparer."
  exit 0
fi
if [[ "$package_dir" == *third_party/flutter_scene_importer* ]]; then
  echo "flutter_scene_importer est embarqué dans le dépôt : rien à préparer."
  exit 0
fi
if [[ ! -f "$package_dir/CMakeLists.txt" ]]; then
  echo "Paquet flutter_scene_importer introuvable : $package_dir" >&2
  exit 1
fi

build_dir="$package_dir/build"
source_dir="$build_dir/parkradar-tinygltf"

header_sha256() {
  python3 - "$1" <<'PY'
import hashlib
import sys

with open(sys.argv[1], "rb") as handle:
    print(hashlib.sha256(handle.read()).hexdigest())
PY
}

# Déjà téléchargé par CMake avant la réécriture amont : rien à faire.
if [[ -f "$build_dir/_deps/tinygltf-src/tiny_gltf.h" ]]; then
  echo "tinygltf déjà en place dans $build_dir/_deps/tinygltf-src."
  exit 0
fi

if [[ ! -f "$source_dir/tiny_gltf.h" ]]; then
  mkdir -p "$source_dir"
  git -C "$source_dir" init --quiet
  git -C "$source_dir" fetch --quiet --depth 1 "$TINYGLTF_REPOSITORY" "$TINYGLTF_COMMIT"
  git -C "$source_dir" -c advice.detachedHead=false checkout --quiet --detach FETCH_HEAD
fi

actual_sha256="$(header_sha256 "$source_dir/tiny_gltf.h")"
if [[ "$actual_sha256" != "$TINYGLTF_HEADER_SHA256" ]]; then
  echo "tiny_gltf.h inattendu : $actual_sha256 (attendu $TINYGLTF_HEADER_SHA256)." >&2
  exit 1
fi

# CMake garde cette variable dans son cache : la compilation lancée ensuite
# par Flutter (`cmake -Bbuild`) réutilise la source locale sans rien cloner.
cmake -S "$package_dir" -B "$build_dir" \
  -DCMAKE_BUILD_TYPE=Debug \
  -DFETCHCONTENT_SOURCE_DIR_TINYGLTF="$source_dir"

echo "tinygltf $TINYGLTF_COMMIT prêt dans $source_dir."
