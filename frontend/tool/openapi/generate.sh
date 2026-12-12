#!/usr/bin/env bash
# Generates the API's models, frontend/lib/backend/api/, from the backend's
# OpenAPI schema: the request and response bodies as Dart classes. Run it
# after changing the API's schemas, from anywhere:
#
#   frontend/tool/openapi/generate.sh
#
# Needs uv (with the backend's dependencies), Java 11 or later, and Flutter's
# dart. CI runs it too and fails if the generated models differ.
set -euo pipefail

# openapi-generator's `dart` target, models only. A pinned version, checked
# against its checksum, so every run generates the same code.
version=7.28.0
sha256=5790e99b92fb0d3c423aebe524222fbb7b835e7088bafcc4f241f93f73845b00

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
frontend=$(cd "$here/../.." && pwd)
backend=$(cd "$frontend/../backend" && pwd)
out="$frontend/lib/backend/api"

jar="${XDG_CACHE_HOME:-$HOME/.cache}/openapi-generator/openapi-generator-cli-$version.jar"
if ! echo "$sha256  $jar" | sha256sum --check --status 2>/dev/null; then
  mkdir -p "$(dirname "$jar")"
  curl -sSfL -o "$jar" \
    "https://repo1.maven.org/maven2/org/openapitools/openapi-generator-cli/$version/openapi-generator-cli-$version.jar"
  echo "$sha256  $jar" | sha256sum --check --quiet
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

(cd "$backend" && PYTHONPATH=. uv run --quiet python "$here/schema.py") > "$work/openapi.json"

java -jar "$jar" generate --generator-name dart \
  --input-spec "$work/openapi.json" \
  --output "$work/out" \
  --template-dir "$here/templates" \
  --global-property models,supportingFiles=api.dart:api_helper.dart,modelDocs=false,modelTests=false \
  > "$work/generator.log" || { cat "$work/generator.log"; exit 1; }

rm -rf "$out"
mv "$work/out/lib" "$out"
dart format --line-length 120 "$out" > /dev/null
