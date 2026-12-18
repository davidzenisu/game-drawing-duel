import re
from contextlib import contextmanager

from sqlalchemy import event

from tests.test_finale import FinaleTestCase


class QueryCountTests(FinaleTestCase):
    """The ranking and the fights of a day load what they show together,
    not one challenger or fighter at a time."""

    def setUp(self) -> None:
        super().setUp()
        # Day 9: everyone drew a challenger every day of the first week.
        with self.without_rest():
            while self.today()["day"] < 9:
                self.draw_challengers()
                self.next_day()

    @contextmanager
    def queries(self):
        statements: list[str] = []

        def count(conn, cursor, statement, *args) -> None:
            statements.append(re.sub(r"\s+", " ", statement))

        event.listen(self.engine, "before_cursor_execute", count)
        try:
            yield statements
        finally:
            event.remove(self.engine, "before_cursor_execute", count)

    def reading(self, statements: list[str], table: str) -> list[str]:
        """The statements selecting from `table` (SQLite names it
        `main.<table>`)."""
        pattern = re.compile(rf"FROM (main\.)?{table}\b(?!_)")
        return [s for s in statements if pattern.search(s.split(" WHERE ")[0])]

    def get_ok(self, path: str):
        response = self.get(f"/servers/{self.code}/{path}")
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def test_the_ranking_reads_the_prompts_together(self) -> None:
        self.get_ok("ranking")  # Settles the week first.
        with self.queries() as statements:
            ranked = self.get_ok("ranking")["challengers"]
        prompt_days = {r["character"]["day"] - 1 for r in ranked}
        self.assertGreater(len(ranked), len(prompt_days), "several a day")
        # Each challenger links to its prompt, written or premade (#431):
        # one query for all of them, and no hand-out worked out again.
        self.assertEqual(len(self.reading(statements, "challenger_prompt")), 1)
        self.assertEqual(self.reading(statements, "hint_assignment"), [])

    def test_the_fights_of_a_day_load_together(self) -> None:
        self.get_ok("fights/8")
        with self.queries() as statements:
            shown = self.get_ok("fights/8")
        self.assertTrue(shown)
        # One query for the day's fights, one for their fighters, one for
        # the characters of both sides: none per seat or per fighter.
        day_fights = [
            s for s in self.reading(statements, "fight") if "fight.day = ?" in s
        ]
        self.assertEqual(len(day_fights), 1)
        self.assertEqual(len(self.reading(statements, "fighter")), 1)
        self.assertFalse(
            [
                s
                for s in self.reading(statements, "character")
                if "character.id = ?" in s
            ]
        )
