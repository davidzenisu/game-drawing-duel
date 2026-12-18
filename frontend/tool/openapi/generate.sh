#!/usr/bin/env bash
# Generates the API's models, frontend/lib/backend/api/, from the API's
# OpenAPI schema, backend/openapi.json: the request and response bodies as
# Dart classes. Run it after writing the schema again, from anywhere:
#
#   frontend/tool/openapi/generate.sh
#
# Needs Java 11 or later and Flutter's dart. CI runs it too and fails if the
# generated models differ.
set -euo pipefail

# openapi-generator's `dart` target, models only. A pinned version, checked
# against its checksum, so every run generates the same code.
version=7.28.0
sha256=5790e99b92fb0d3c423aebe524222fbb7b835e7088bafcc4f241f93f73845b00

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
frontend=$(cd "$here/../.." && pwd)
schema=$(cd "$frontend/../backend" && pwd)/openapi.json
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

# Two changes to the schema as the API serves it:
# - calendar dates (`format: date`) stay text: they're days, which the session
#   reads as UTC, not as local midnights;
# - FastAPI's validation errors (the 422 answers) get no models: the app shows
#   their `detail` without one.
java -jar "$jar" generate --generator-name dart \
  --input-spec "$schema" \
  --output "$work/out" \
  --template-dir "$here/templates" \
  --global-property models,supportingFiles=api.dart:api_helper.dart,modelDocs=false,modelTests=false \
  --type-mappings date=String \
  --schema-mappings HTTPValidationError=Object,ValidationError=Object,Location_inner=Object \
  > "$work/generator.log" || { cat "$work/generator.log"; exit 1; }

rm -rf "$out"
mv "$work/out/lib" "$out"
# The generator leaves folders it has nothing to write to (auth/).
find "$out" -type d -empty -delete
# The same width as the rest of the frontend (analysis_options.yaml), given
# here because the generator runs without the packages it would resolve.
dart format --line-length 100 "$out" > /dev/null
