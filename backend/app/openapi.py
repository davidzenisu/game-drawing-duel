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


def render() -> str:
    """The schema as the file holds it."""
    return (
        json.dumps(app.openapi(), indent=2, sort_keys=True, ensure_ascii=False) + "\n"
    )


if __name__ == "__main__":
    PATH.write_text(render())
