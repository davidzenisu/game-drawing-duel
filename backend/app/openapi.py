"""Writes the API's OpenAPI schema to backend/openapi.json.

The file is the API's contract, kept in the repository: a pull request that
changes the API shows it there, and the frontend's models are generated from
it (frontend/tool/openapi/generate.sh). Write it again after changing the
API, from `backend/`:

    uv run python -m app.openapi

A test fails while it's out of date.
"""

import json
from pathlib import Path

from app.main import app

PATH = Path(__file__).resolve().parents[1] / "openapi.json"


NOTE = "Written by `uv run python -m app.openapi` in backend/ from the API's code: don't edit it, run that again."


def _sorted(node: object) -> object:
    if isinstance(node, dict):
        return {key: _sorted(node[key]) for key in sorted(node)}
    if isinstance(node, list):
        return [_sorted(value) for value in node]
    return node


def render() -> str:
    """The schema as the file holds it: sorted, with a note first that says
    where it comes from (an `x-` entry, which OpenAPI tools ignore). The API
    serves it without the note."""
    schema = {"x-generated-by": NOTE, **_sorted(app.openapi())}
    return json.dumps(schema, indent=2, ensure_ascii=False) + "\n"


if __name__ == "__main__":
    PATH.write_text(render())
