"""Prints the API's OpenAPI schema as the Dart models are generated from it.

Run in the backend's environment by generate.sh. Two changes to what the API
serves at /openapi.json:

- Calendar dates (`format: date`) become plain text: they're days, which the
  session reads as UTC, not as local midnights.
- FastAPI's validation errors (the 422 answers) go: the app shows their
  `detail` without a model.
"""

import json
import sys

from app.main import app


def _drop_date_formats(node: object) -> None:
    if isinstance(node, dict):
        if node.get("format") == "date":
            del node["format"]
        for value in node.values():
            _drop_date_formats(value)
    elif isinstance(node, list):
        for value in node:
            _drop_date_formats(value)


schema = app.openapi()
for operations in schema["paths"].values():
    for operation in operations.values():
        operation.get("responses", {}).pop("422", None)
for name in ("HTTPValidationError", "ValidationError"):
    schema["components"]["schemas"].pop(name)
_drop_date_formats(schema)
json.dump(schema, sys.stdout, indent=2, sort_keys=True)
