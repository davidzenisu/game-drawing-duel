import re
import uuid
from contextlib import contextmanager

from sqlalchemy import event, select

from app.models import Fight, ServerSeat
from tests.test_finale import FinaleTestCase


class QueryCountTests(FinaleTestCase):
    """The ranking and the fights of a day load what they show together,
    not one challenger or fighter at a time."""

    def setUp(self) -> None:
        super().setUp()
        self.play_once(self._to_day_nine)

    def _to_day_nine(self) -> None:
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
        # Who won is stored with each fight: no fighters (#628).
        self.assertEqual(len(self.reading(statements, "fight")), 1)
        self.assertEqual(self.reading(statements, "fighter"), [])

    def test_your_challengers_load_their_fights_together(self) -> None:
        # Three queries per challenger before (#611).
        self.get_ok("challengers")
        with self.queries() as statements:
            listed = self.get_ok("challengers")
        self.assertGreater(sum(c["fights"] > 0 for c in listed), 1)
        self.assertEqual(len(self.reading(statements, "fight")), 1)
        self.assertEqual(self.reading(statements, "fighter"), [])

        # Collecting builds the list once, for the check and the answer.
        lost = next(c for c in listed if c["stars_to_collect"])
        with self.queries() as statements:
            response = self.post(f"challengers/{lost['character']['id']}/stars")
        self.assertEqual(response.status_code, 200, response.text)
        items = {c["character"]["id"]: c for c in response.json()["items"]}
        collected = items[lost["character"]["id"]]
        self.assertEqual(collected["stars_to_collect"], 0)
        self.assertEqual(collected["stars_collected"], lost["stars_to_collect"])
        lists = [
            s for s in self.reading(statements, "fight") if "challenger_id IN" in s
        ]
        self.assertEqual(len(lists), 1)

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

    def test_today_counts_the_arenas_challengers(self) -> None:
        self.get_ok("today")
        with self.queries() as statements:
            shown = self.get_ok("today")
        self.assertGreater(shown["arena"]["challengers"], 0)
        self.assertEqual(
            shown["arena"], self.get_ok("arena")["status"], "as the Arena counts them"
        )
        # The week's drawings by their artists, not one by one (#628).
        week = [
            s for s in self.reading(statements, "character") if "character.day >=" in s
        ]
        self.assertTrue([s for s in week if "count(*)" in s])

    def test_today_loads_only_your_fights_of_yesterday(self) -> None:
        self.get_ok("today")
        loaded: list[Fight] = []

        def count(fight, _context) -> None:
            loaded.append(fight)

        event.listen(Fight, "load", count)
        try:
            shown = self.get_ok("today")
        finally:
            event.remove(Fight, "load", count)
        yesterday = shown["day"] - 1
        with self.session_factory() as session:
            fights = session.scalars(select(Fight).where(Fight.day == yesterday)).all()
            seat = session.scalar(select(ServerSeat).where(ServerSeat.position == 0))
            yours = {
                f.id
                for f in fights
                if seat.id in (f.owner_seat_id, f.challenger.artist_seat_id)
            }
        self.assertLess(len(yours), len(fights), "others fought too")
        self.assertEqual({uuid.UUID(r["id"]) for r in shown["results"]}, yours)
        self.assertEqual({f.id for f in loaded if f.day == yesterday}, yours)
