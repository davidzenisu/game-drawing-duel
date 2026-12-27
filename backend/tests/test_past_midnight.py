import uuid
from datetime import UTC, datetime
from unittest import mock

from sqlalchemy import select

from app import days
from app.models import BusyStreakDay, PullGrant, Server, StarGrant
from tests.helpers import bearer, make_token
from tests.test_drawing_uploads import SKETCH
from tests.test_setup import ADMIN
from tests.test_today import SAM, TodayTestCase


class Clock(datetime):
    """The time the game's days go by."""

    at: datetime

    @classmethod
    def now(cls, tz=None):
        return cls.at


class PastMidnightTests(TodayTestCase):
    """A regular server with Alex and Sam, launched on Monday, October 5. It's
    Tuesday, day 2, and both wrote a title on both days."""

    def setUp(self) -> None:
        super().setUp()
        with self.session_factory() as session:
            session.scalar(select(Server)).is_test = False
            session.commit()
        self.enterContext(mock.patch.object(days, "datetime", Clock))
        for day in (1, 2):
            self.at(4 + day, 12, 0)
            for subject, name in ((ADMIN, "Alex"), (SAM, "Sam")):
                response = self.send(
                    "post",
                    "prompt",
                    json={"title": f"{name} {day}", "subject_position": 2},
                    subject=subject,
                )
                self.assertEqual(response.status_code, 200, response.text)

    def at(self, date: int, hour: int, minute: int) -> None:
        Clock.at = datetime(2026, 10, date, hour, minute, tzinfo=UTC)

    def send(self, method: str, step: str, day=None, json=None, subject=ADMIN):
        return self.client.request(
            method,
            f"/servers/{self.code}/today/{step}",
            params={} if day is None else {"day": day},
            json=json,
            headers=bearer(make_token(subject)),
        )

    def draw_for(self, day: int | None):
        return self.send("put", "challenger", day, {"sketch": SKETCH})

    def drawn(self) -> list[tuple[str, int]]:
        challengers = self.get(f"/servers/{self.code}/challengers").json()
        return [(c["character"]["title"], c["character"]["day"]) for c in challengers]

    def test_a_drawing_sent_just_after_midnight_counts_for_its_own_day(self) -> None:
        self.at(7, 0, 1)
        response = self.draw_for(2)
        self.assertEqual(response.status_code, 200, response.text)
        today = response.json()
        self.assertEqual(today["day"], 3, "the answer is the new day's")
        self.assertFalse(today["boost_forfeited"], "yesterday's drawing is done")
        self.assertIsNone(today["to_draw"]["challenger"], "today's is still to draw")
        self.assertEqual(self.drawn(), [("Sam 1", 2)])
        with self.session_factory() as session:
            for grant in (PullGrant, StarGrant):
                reasons = session.scalars(
                    select(grant.reason).where(grant.reason.like("challenger:%"))
                ).all()
                self.assertEqual(reasons, ["challenger:day-2"])

        self.assertEqual(self.draw_for(2).status_code, 409, "once a day")
        self.assertEqual(self.draw_for(3).status_code, 200)
        self.assertCountEqual(self.drawn(), [("Sam 1", 2), ("Sam 2", 3)])

    def test_ten_minutes_after_midnight_it_is_too_late(self) -> None:
        self.at(7, 0, 10)
        self.assertEqual(self.draw_for(2).status_code, 412)
        self.assertEqual(self.drawn(), [])
        self.at(7, 0, 9)
        self.assertEqual(self.draw_for(1).status_code, 412, "only yesterday's")
        self.assertEqual(self.draw_for(4).status_code, 412, "nor tomorrow's")
        self.assertEqual(self.draw_for(2).status_code, 200)

    def test_app_versions_that_send_no_day_draw_todays(self) -> None:
        self.at(7, 0, 1)
        self.assertEqual(self.draw_for(None).status_code, 200)
        self.assertEqual(self.drawn(), [("Sam 2", 3)])

    def test_a_late_drawing_counts_for_the_streak(self) -> None:
        self.at(7, 0, 1)
        streak = f"/servers/{self.code}/player-stats/streak"
        self.assertEqual(self.get(streak).json()["current"], 0)
        with self.session_factory() as session:
            stored = session.scalars(select(BusyStreakDay).filter_by(day=2)).all()
            self.assertEqual([s.streak for s in stored], [0], "kept as skipped")
        self.draw_for(2)
        self.assertEqual(self.get(streak).json()["current"], 2)

    def test_the_other_steps_never_count_for_the_new_day(self) -> None:
        self.at(7, 0, 1)
        for method, step, body in (
            ("post", "prompt", {"title": "Late", "subject_position": 2}),
            ("post", "challenger/retry", None),
            ("put", "fighters", {"character_ids": [str(uuid.uuid4())]}),
            ("put", "one-more", {"character_ids": [str(uuid.uuid4())]}),
            ("post", "surrender", None),
            ("put", "boosts", {"boosts": []}),
        ):
            with self.subTest(step):
                response = self.send(method, step, 2, body)
                self.assertEqual(response.status_code, 412, response.text)
        self.assertIsNone(self.today()["prompt"]["title"])

    def test_test_sessions_get_no_extra_time(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server))
            server.is_test, server.test_day = True, 3
            session.commit()
        self.at(7, 0, 1)
        self.assertEqual(self.draw_for(2).status_code, 412)
