import uuid
from datetime import UTC, date, datetime

from sqlalchemy import select

from app import days
from app.models import Character, Server, ThemeHint
from app.rules import is_christmas
from tests.helpers import bearer, make_token
from tests.test_drawing_uploads import SKETCH
from tests.test_launch import LaunchTestCase
from tests.test_setup import ADMIN, FRIEND_SUBJECTS

SAM = FRIEND_SUBJECTS[0]

# A Monday, so the test session's day 1 is a forest day and day 2 a beach
# day. Prompts are written for the theme of the day their challenger is
# fought, three days later: on Monday for Thursday's snow, on Tuesday for
# Friday's jungle.
MONDAY = datetime(2026, 10, 5, 9, tzinfo=UTC)
SEEDED = datetime(2026, 1, 1, tzinfo=UTC)
HINTS = {"snow": ["a sauna regular", "a toast burner"], "jungle": ["a freezer fan"]}
# The premade title that comes with each hint.
TITLES = {
    "a sauna regular": "Lord of the Top Bench",
    "a toast burner": "The Toast Incinerator",
    "a freezer fan": "The Freezer Door Holder",
}


class TodayTestCase(LaunchTestCase):
    """A launched test session with Alex and Sam."""

    def setUp(self) -> None:
        super().setUp()
        self.code = self.play_once(self._launch)

    def _launch(self) -> str:
        # A test session with Alex (seat 0) and Sam (seat 1).
        self.code = self.create(is_test=True).json()["code"]
        self.sign_up(SAM, "Sam")
        self.claim(self.code, 1, SAM)
        self.start(self.code)
        for subject in (ADMIN, SAM):
            self.draw_all(self.code, subject)
            self.finish(self.code, subject)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.launched_at = MONDAY
            for theme, texts in HINTS.items():
                session.add_all(
                    ThemeHint(
                        theme=theme,
                        text=t,
                        premade_title=TITLES[t],
                        created_at=SEEDED,
                    )
                    for t in texts
                )
            session.commit()
        return self.code

    def today(self, subject: str = ADMIN):
        return self.get(f"/servers/{self.code}/today", subject).json()

    def post(self, path: str, subject: str = ADMIN, json=None):
        return self.client.post(
            f"/servers/{self.code}/{path}",
            json=json,
            headers=bearer(make_token(subject)),
        )

    def draw(self, subject: str = ADMIN):
        return self.client.put(
            f"/servers/{self.code}/today/challenger",
            json={"sketch": SKETCH},
            headers=bearer(make_token(subject)),
        )


class TodayTests(TodayTestCase):
    def test_day_one_starts_with_a_prompt_to_write(self) -> None:
        today = self.today()
        self.assertEqual((today["day"], today["theme"]), (1, "forest"))
        self.assertIsNone(today["to_draw"])
        self.assertIsNone(today["prompt"]["title"])
        # Not yourself, and not Sam, who draws it tomorrow.
        self.assertNotIn(today["prompt"]["subject_position"], {0, 1})
        self.assertEqual(self.today(), today, "the subject stays the same")
        self.assertEqual(
            self.draw().json()["detail"], "There's no prompt to draw today"
        )

    def prompt(self, title: str, subject_position: int, subject: str = ADMIN):
        return self.post(
            "today/prompt",
            subject,
            json={"title": title, "subject_position": subject_position},
        )

    def test_a_prompt_is_written_once_for_anyone_but_yourself(self) -> None:
        self.assertIsNone(self.today()["prompt"]["subject_position"])
        for position in (0, 99):
            response = self.prompt("The Owl King", position)
            self.assertEqual(response.status_code, 422, position)
        response = self.prompt(" The Owl King ", 2)
        self.assertEqual(response.status_code, 200, response.text)
        written = response.json()["prompt"]
        self.assertEqual(
            (written["title"], written["subject_position"]), ("The Owl King", 2)
        )
        again = self.prompt("Another", 3)
        self.assertEqual(again.status_code, 409)
        self.assertEqual(again.json()["detail"], "You wrote today's prompt already")
        # Several players may choose the same person, even someone who
        # hasn't joined, or the player who draws it.
        self.assertEqual(self.prompt("Owl Two", 2, SAM).status_code, 200)

    def test_the_next_player_draws_the_prompt_or_a_premade_one(self) -> None:
        written = self.prompt("The Owl King", 1).json()
        self.post("today/end")
        self.assertEqual(self.today()["day_ended"], [0])
        self.assertEqual(self.today()["day"], 1, "Sam isn't done yet")
        self.post("today/end", SAM)

        sam = self.today(SAM)
        self.assertEqual(sam["day"], 2)
        self.assertEqual(sam["theme"], "beach")
        self.assertEqual(sam["day_ended"], [])
        self.assertEqual(
            (sam["to_draw"]["author_position"], sam["to_draw"]["title"]),
            (0, "The Owl King"),
        )
        self.assertEqual(
            sam["to_draw"]["subject_position"], written["prompt"]["subject_position"]
        )
        self.assertEqual(sam["to_draw"]["hint"], written["prompt"]["hint"])
        self.assertIn(sam["to_draw"]["hint"], HINTS["snow"])
        self.assertFalse(sam["to_draw"]["premade"])
        self.assertEqual(sam["to_draw"]["theme"], "snow")

        # Sam wrote nothing, so Alex draws a premade snow prompt of
        # someone other than Sam: the premade title of Sam's hint, with it.
        alex = self.today()["to_draw"]
        self.assertTrue(alex["premade"])
        self.assertEqual(alex["author_position"], 1)
        self.assertEqual(alex["theme"], "snow")
        self.assertNotEqual(alex["subject_position"], 1)
        self.assertIn(alex["hint"], HINTS["snow"])
        self.assertNotEqual(alex["hint"], written["prompt"]["hint"], "Sam's")
        self.assertEqual(alex["title"], TITLES[alex["hint"]])

    def test_a_challenger_earns_a_pull_but_stays_out_of_the_pool(self) -> None:
        self.post("days/next")
        response = self.draw(SAM)
        self.assertEqual(response.status_code, 200, response.text)
        challenger = response.json()["to_draw"]["challenger"]
        self.assertEqual(
            (challenger["rarity"], challenger["prompt"], challenger["day"]),
            ("hero", "challenger", 2),
            "shown as a hero",
        )
        with self.session_factory() as session:
            stored = session.get(Character, uuid.UUID(challenger["id"]))
            self.assertEqual(stored.rarity, "challenger", "until it's crowned")
        self.assertEqual(challenger["theme"], "snow")
        pool = [c["id"] for c in self.get(f"/servers/{self.code}/pool").json()]
        self.assertNotIn(challenger["id"], pool)
        [listed] = self.get(f"/servers/{self.code}/challengers", SAM).json()
        self.assertEqual(listed["character"]["id"], challenger["id"])
        self.assertEqual((listed["fights"], listed["wins"]), (0, 0))
        self.assertEqual(
            self.get(f"/servers/{self.code}/challengers").json(),
            [],
            "the others haven't encountered it yet",
        )
        self.assertEqual(
            self.get(f"/servers/{self.code}/gacha", SAM).json()["tickets"], 11
        )
        self.assertEqual(
            response.json()["gacha"],
            self.get(f"/servers/{self.code}/gacha", SAM).json(),
            "the pull and stars come with the answer",
        )
        self.assertIsNone(self.today(SAM)["gacha"], "polling today doesn't pay for it")
        self.assertEqual(self.files.files[challenger["id"]][2]["kind"], "challenger")

        again = self.draw(SAM)
        self.assertEqual(again.status_code, 409)
        self.assertEqual(again.json()["detail"], "You drew today's challenger already")
        self.assertEqual(
            self.get(f"/servers/{self.code}/gacha", SAM).json()["tickets"], 11
        )

    def test_only_the_admin_starts_the_next_day(self) -> None:
        response = self.post("days/next", SAM)
        self.assertEqual(response.status_code, 403)
        self.assertEqual(self.post("days/next").json()["day"], 2)
        self.assertEqual(self.today(SAM)["day"], 2)

    def test_the_day_needs_a_launched_game(self) -> None:
        code = self.create(is_test=True).json()["code"]
        response = self.get(f"/servers/{code}/today")
        self.assertEqual(response.status_code, 409)


class LeastPickedTests(TodayTestCase):
    """A prompt for one of the players the week picked least earns a star more."""

    def stars(self, subject: str = ADMIN) -> int:
        return self.get(f"/servers/{self.code}/gacha", subject).json()["stars"]

    def prompt(self, subject_position: int, subject: str = ADMIN):
        response = self.post(
            "today/prompt",
            subject,
            json={"title": "Title", "subject_position": subject_position},
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def next_day(self) -> None:
        self.post("today/end")
        self.post("today/end", SAM)

    def picks(self) -> dict[int, int]:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            picks = days.week_picks(session, server, days.current_day(server))
            return {s.position: picks[s.id] for s in server.seats}

    def test_the_stars_come_with_the_answer(self) -> None:
        self.assertEqual(self.prompt(2)["gacha"]["stars"], self.stars())

    def test_none_on_the_first_day_of_the_week(self) -> None:
        # Monday: nobody was picked yet, but there's no bonus either.
        self.assertEqual(self.today()["prompt"]["least_picked"], [])
        self.prompt(2)
        self.assertEqual(self.stars(), 3)

    def test_the_least_picked_players_earn_a_star_more(self) -> None:
        self.prompt(2)
        self.prompt(3, SAM)
        self.next_day()
        # Tuesday: Alex (0), Sam (1) and seat 4 weren't picked; Alex can't
        # choose themselves. Today's picks don't count until tomorrow.
        self.assertEqual(self.picks(), {0: 0, 1: 0, 2: 1, 3: 1, 4: 0})
        self.assertEqual(self.today()["prompt"]["least_picked"], [1, 4])
        self.assertEqual(self.today(SAM)["prompt"]["least_picked"], [0, 4])
        before = self.stars()
        written = self.prompt(4)
        self.assertEqual(written["prompt"]["least_picked"], [1, 4], "all day")
        self.assertEqual(self.stars() - before, 3 + 1)
        before = self.stars(SAM)
        self.prompt(2, SAM)
        self.assertEqual(self.stars(SAM) - before, 3, "seat 2 was picked already")
        self.next_day()
        # Wednesday: 0 and 1 weren't picked, and the three tied at one pick
        # would make five: only those two.
        self.assertEqual(self.picks(), {0: 0, 1: 0, 2: 2, 3: 1, 4: 1})
        self.assertEqual(self.today()["prompt"]["least_picked"], [1])

    def test_premade_prompts_standing_in_count_too(self) -> None:
        self.prompt(2)
        # Sam writes none: a premade one picks someone for them.
        self.next_day()
        picks = self.picks()
        self.assertEqual(sum(picks.values()), 2)
        self.assertEqual(picks[1], 0, "never the author of the premade one")
        self.assertGreaterEqual(picks[2], 1)


class RegularDayTests(LaunchTestCase):
    def test_days_change_at_midnight_utc(self) -> None:
        server = Server(
            is_test=False, launched_at=datetime(2026, 10, 9, 23, 30, tzinfo=UTC)
        )
        self.assertEqual(
            days.current_day(server, datetime(2026, 10, 9, 23, 59, tzinfo=UTC)), 1
        )
        self.assertEqual(
            days.current_day(server, datetime(2026, 10, 10, 0, 1, tzinfo=UTC)), 2
        )
        self.assertEqual(
            days.current_day(server, datetime(2026, 10, 16, 12, tzinfo=UTC)), 8
        )

    def test_regular_servers_cannot_end_the_day_early(self) -> None:
        code = self.started_server()
        for subject in [ADMIN, *FRIEND_SUBJECTS]:
            self.draw_all(code, subject)
            self.finish(code, subject)
        for path in ("today/end", "days/next"):
            response = self.client.post(
                f"/servers/{code}/{path}", headers=bearer(make_token(ADMIN))
            )
            self.assertEqual(response.status_code, 409, path)
        today = self.get(f"/servers/{code}/today").json()
        self.assertEqual(today["day"], 1)


class HurryTests(TodayTestCase):
    def test_a_free_hurry_a_day_cuts_the_targets_drawing_time(self) -> None:
        self.assertIsNone(self.today()["hurry_sent_to"])
        response = self.post("today/hurry", json={"target_position": 1})
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["hurry_sent_to"], 1)
        self.assertEqual(response.json()["incoming_hurries"], [])
        self.assertEqual(self.today(SAM)["incoming_hurries"], [], "it hits tomorrow")

        again = self.post("today/hurry", json={"target_position": 1})
        self.assertEqual(again.status_code, 409)
        self.assertEqual(again.json()["detail"], "You sent today's hurry already")

        # Day 2: it hits Sam's drawing; a new day, a new hurry.
        self.post("days/next")
        [incoming] = self.today(SAM)["incoming_hurries"]
        self.assertEqual(incoming["by_position"], 0)
        self.assertTrue(15 <= incoming["left_seconds"] <= 55)
        self.assertIsNone(incoming["message"], "no message")
        self.assertIsNone(self.today()["hurry_sent_to"])
        self.post("days/next")
        self.assertEqual(self.today(SAM)["incoming_hurries"], [], "a day only")

    def test_a_short_message_shows_when_it_hits(self) -> None:
        too_long = self.post(
            "today/hurry", json={"target_position": 1, "message": "x" * 61}
        )
        self.assertEqual(too_long.status_code, 422)
        response = self.post(
            "today/hurry", json={"target_position": 1, "message": "  Tick tock ⏰ "}
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["hurry_message"], "Tick tock ⏰")
        self.assertEqual(self.today()["hurry_message"], "Tick tock ⏰")
        self.assertIsNone(self.today(SAM)["hurry_message"])

        self.post("days/next")
        [incoming] = self.today(SAM)["incoming_hurries"]
        self.assertEqual(incoming["message"], "Tick tock ⏰")
        self.assertIsNone(self.today()["hurry_message"], "a new day")

    def test_a_blank_message_is_none(self) -> None:
        self.post("today/hurry", json={"target_position": 1, "message": "   "})
        self.assertIsNone(self.today()["hurry_message"])
        self.post("days/next")
        [incoming] = self.today(SAM)["incoming_hurries"]
        self.assertIsNone(incoming["message"])

    def test_only_other_players_who_joined(self) -> None:
        self.assertEqual(
            self.post("today/hurry", json={"target_position": 0}).status_code, 422
        )
        self.assertEqual(
            self.post("today/hurry", json={"target_position": 3}).status_code, 404
        )


class ThemeTests(TodayTestCase):
    def test_each_player_gets_a_hint_of_the_challengers_theme(self) -> None:
        monday = self.today()
        alex, sam = monday["prompt"], self.today(SAM)["prompt"]
        self.assertEqual((monday["theme"], alex["theme"]), ("forest", "snow"))
        self.assertIn(alex["hint"], HINTS["snow"])
        self.assertIn(sam["hint"], HINTS["snow"])
        self.assertEqual(self.today()["prompt"], alex, "the hint stays the same")

        self.post("days/next")
        tuesday = self.today()
        self.assertEqual(
            (tuesday["theme"], tuesday["prompt"]["theme"]), ("beach", "jungle")
        )
        self.assertEqual(tuesday["prompt"]["hint"], "a freezer fan")

        # Saturday's space has no hints. Nobody wrote a title on Tuesday, so
        # Alex draws the premade one standing in for theirs: the title of
        # Friday's jungle hint they got.
        self.post("days/next")
        wednesday = self.today()
        self.assertEqual(wednesday["theme"], "volcano")
        self.assertEqual(wednesday["prompt"]["theme"], "space")
        self.assertIsNone(wednesday["prompt"]["hint"])
        self.assertEqual(wednesday["to_draw"]["title"], TITLES["a freezer fan"])
        self.assertEqual(wednesday["to_draw"]["theme"], "jungle")

    def test_a_server_uses_every_hint_once(self) -> None:
        monday = {s: self.today(s)["prompt"]["hint"] for s in (ADMIN, SAM)}
        self.assertEqual(set(monday.values()), set(HINTS["snow"]))
        self.assertEqual(self.today()["prompt"]["hint"], monday[ADMIN], "it stays")
        for _ in range(7):
            self.post("days/next")

        # Next Monday, the two snow hints are used up.
        prompt = self.today()["prompt"]
        self.assertEqual(prompt["theme"], "snow")
        self.assertIsNone(prompt["hint"])
        self.assertIsNone(self.today(SAM)["prompt"]["hint"])
        written = self.post(
            "today/prompt", json={"title": "Untold", "subject_position": 1}
        )
        self.assertEqual(written.status_code, 200, "a title can be written anyway")

        # A new hint goes to one player the Monday after.
        with self.session_factory() as session:
            session.add(
                ThemeHint(
                    theme="snow",
                    text="a chili lover",
                    premade_title="The Chili King",
                    created_at=SEEDED,
                )
            )
            session.commit()
        self.assertIsNone(self.today()["prompt"]["hint"], "today's stay")
        for _ in range(7):
            self.post("days/next")
        hints = [self.today(s)["prompt"]["hint"] for s in (ADMIN, SAM)]
        self.assertCountEqual(hints, ["a chili lover", None])

    def test_new_hints_count_from_the_day_after_they_were_added(self) -> None:
        before = self.today()["prompt"]["hint"]
        with self.session_factory() as session:
            # Added now, long after the test session's Monday began.
            session.add(
                ThemeHint(theme="snow", text="a brand new hint", premade_title="New")
            )
            session.commit()
        self.assertEqual(self.today()["prompt"]["hint"], before)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            self.assertNotIn(
                "a brand new hint",
                {
                    days.prompt_hint(session, server, 1, s)
                    for s in days.active_seats(server)
                },
            )

    def test_christmas_hints_come_first_on_the_christmas_days(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            # Day 1 is December 23, written for Saturday the 26th.
            server.launched_at = datetime(2026, 12, 23, 9, tzinfo=UTC)
            session.add_all(
                ThemeHint(
                    theme=theme, text=text, premade_title="Title", created_at=SEEDED
                )
                for theme, text in [
                    ("space", "a stargazer"),
                    ("space", "a gamer"),
                    ("christmas", "a carol singer"),
                    ("castle", "a couch ruler"),
                    ("castle", "a brunch host"),
                ]
            )
            session.commit()

        def hints() -> list[str | None]:
            return [self.today(s)["prompt"]["hint"] for s in (ADMIN, SAM)]

        self.assertCountEqual(hints(), ["a stargazer", "a gamer"], "not yet")
        self.post("days/next")
        christmas_eve = hints()
        self.assertIn("a carol singer", christmas_eve)
        # The one Christmas hint is used up: the challenger's theme follows.
        (other,) = set(christmas_eve) - {"a carol singer"}
        self.assertIn(other, ["a couch ruler", "a brunch host"])
        # The day keeps its weekday's theme.
        self.assertEqual(self.today()["theme"], "snow")
        self.assertEqual(self.today()["prompt"]["theme"], "castle")

    def test_christmas_is_december_24_to_27(self) -> None:
        festive = [d for d in range(1, 32) if is_christmas(date(2026, 12, d))]
        self.assertEqual(festive, [24, 25, 26, 27])
        self.assertFalse(is_christmas(date(2026, 11, 24)))

    def test_the_theme_follows_the_weekday(self) -> None:
        sunday = Server(launched_at=datetime(2026, 10, 11, 23, 59, tzinfo=UTC))
        self.assertEqual(days.theme_of(sunday, 1).value, "castle")
        self.assertEqual(days.theme_of(sunday, 2).value, "forest")
        self.assertEqual(days.theme_of(sunday, 6).value, "jungle")


class WaitingOnYouTests(TodayTestCase):
    def waiting(self, subject: str = ADMIN) -> bool:
        (server,) = [
            s
            for s in self.get("/servers/mine", subject).json()
            if s["code"] == self.code
        ]
        return server["waiting_on_you"]

    def prompt(self, title: str, subject_position: int, subject: str = ADMIN):
        return self.post(
            "today/prompt",
            subject,
            json={"title": title, "subject_position": subject_position},
        )

    def test_a_server_waits_for_your_title_and_drawing_of_the_day(self) -> None:
        self.assertTrue(self.waiting(), "day 1: a title to write")
        self.prompt("The Owl King", 2)
        self.assertFalse(self.waiting())
        self.assertTrue(self.waiting(SAM), "Sam hasn't written theirs")
        self.post("days/next")
        self.prompt("The Owl Queen", 3)
        self.assertTrue(self.waiting(), "day 2: a challenger to draw")
        self.draw()
        self.assertFalse(self.waiting())

    def test_ending_the_day_stops_the_wait(self) -> None:
        self.post("today/end")
        self.assertFalse(self.waiting())

    def test_a_setup_waits_for_your_drawings(self) -> None:
        code = self.create(is_test=True).json()["code"]
        self.claim(code, 1, SAM)

        def waiting(subject: str) -> bool:
            mine = self.get("/servers/mine", subject).json()
            return next(s for s in mine if s["code"] == code)["waiting_on_you"]

        self.assertFalse(waiting(ADMIN), "nothing to do in the lobby")
        self.start(code)
        self.assertTrue(waiting(ADMIN))
        self.draw_all(code, ADMIN)
        self.finish(code, ADMIN)
        self.assertFalse(waiting(ADMIN))
        self.assertTrue(waiting(SAM))
