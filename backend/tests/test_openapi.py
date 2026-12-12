from app.openapi import PATH, render
from tests.helpers import SeededTestCase


class OpenApiTests(SeededTestCase):
    def test_the_committed_schema_is_the_apis(self) -> None:
        self.assertEqual(
            PATH.read_text(),
            render(),
            "backend/openapi.json is out of date: run `uv run python -m app.openapi` in backend/ and commit it.",
        )
