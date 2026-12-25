from contextlib import contextmanager

from sqlalchemy import event, func, select

from app.models import Boost, Fight, Server
from tests.helpers import bearer, make_token
from tests.test_admin import SERVER_ADMIN
from tests.test_fights import PLAYERS, FightTestCase
from tests.test_setup import ADMIN


class CompletionMarkerTests(FightTestCase):
    """The stored markers of the days whose boosts and fights were completed
    by chance (`Server.boosts_completed_through`,
    `Server.fights_completed_through`)."""

    def setUp(self) -> None:
        super().setUp()
        self.play_once(self._to_day_five)

    def _to_day_five(self) -> None:
        # Day 3: nobody boosts, day 4: nobody fights, so chance does both.
        with self.without_rest():
            self.next_day()
            self.next_day()

    def markers(self) -> tuple[int | None, int | None]:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            return server.boosts_completed_through, server.fights_completed_through

    def clear_markers(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.boosts_completed_through = None
            server.fights_completed_through = None
            session.commit()

    def counts(self) -> tuple[int, int]:
        with self.session_factory() as session:
            return (
                session.scalar(select(func.count()).select_from(Boost)),
                session.scalar(select(func.count()).select_from(Fight)),
            )

    @contextmanager
    def queries(self):
        statements: list[str] = []

        def count(conn, cursor, statement, *args) -> None:
            statements.append(statement)

        event.listen(self.engine, "before_cursor_execute", count)
        try:
            yield statements
        finally:
            event.remove(self.engine, "before_cursor_execute", count)

    def recalculate(self, permissions=SERVER_ADMIN, complete: bool = False):
        return self.client.post(
            f"/manage/servers/{self.code}/recalculate",
            params={"complete": complete},
            headers=bearer(make_token(ADMIN, permissions=permissions)),
        )

    def test_completing_yesterday_stores_the_markers(self) -> None:
        self.assertEqual(self.today()["day"], 5)
        self.assertEqual(self.markers(), (4, 4))
        boosts, fights = self.counts()
        self.assertGreater(boosts, 0, "chance spread the day 3 boosts")
        self.assertEqual(fights, len(PLAYERS), "and picked the day 4 fighters")

    def test_responses_are_the_same_with_and_without_the_markers(self) -> None:
        with self.without_rest():
            marked = {subject: self.today(subject) for subject in PLAYERS}
            counts = self.counts()
            self.clear_markers()
            recomputed = {subject: self.today(subject) for subject in PLAYERS}
        self.assertEqual(recomputed, marked)
        self.assertEqual(self.counts(), counts, "nothing completed twice")
        self.assertEqual(self.markers(), (4, 4), "set again")

    def test_a_marked_day_is_not_completed_again(self) -> None:
        self.today()
        with self.queries() as marked:
            self.today()
        self.clear_markers()
        with self.queries() as recomputed:
            self.today()
        self.assertLess(len(marked), len(recomputed))
        # The completion passes alone ran a query per seat and day.
        self.assertGreaterEqual(len(recomputed) - len(marked), len(PLAYERS) * 2)

    def test_the_admin_recalculates_by_clearing_the_markers(self) -> None:
        self.today()
        response = self.recalculate()
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(
            response.json(),
            {"boosts_completed_through": None, "fights_completed_through": None},
        )
        self.assertEqual(self.markers(), (None, None))
        # The next request runs the full passes and sets them again.
        self.today()
        self.assertEqual(self.markers(), (4, 4))

    def test_recalculating_can_run_the_full_passes_right_away(self) -> None:
        counts = self.counts()
        response = self.recalculate(complete=True)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(
            response.json(),
            {"boosts_completed_through": 4, "fights_completed_through": 4},
        )
        self.assertEqual(self.markers(), (4, 4))
        self.assertEqual(self.counts(), counts, "what's stored stays as it is")

    def test_only_accounts_with_the_admin_permission_recalculate(self) -> None:
        response = self.recalculate(permissions=["read:api"])
        self.assertEqual(response.status_code, 403)
        self.assertEqual(self.markers(), (4, 4))
