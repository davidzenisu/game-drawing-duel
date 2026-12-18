import uuid
from datetime import UTC, datetime
from types import SimpleNamespace
from unittest.mock import patch

from sqlalchemy import select

from app import pulls
from app.gacha import Banner
from app.models import Character, Server, ServerSeat
from app.rules import Rarity
from tests.helpers import bearer, make_token
from tests.test_pulls import PullTestCase
from tests.test_setup import ADMIN
from tests.test_speed import SpeedTestCase

# A Monday: the test session's day 1, so days 1 to 7 are its first week.
MONDAY = datetime(2026, 10, 5, 9, tzinfo=UTC)


class StandardRateUpTests(PullTestCase):
    def setUp(self) -> None:
        super().setUp()
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.launched_at = MONDAY
            # Played alone, you drew every setup drawing, so you'd own every
            # legend: they're another seat's drawings here, not yours yet.
            other = next(seat for seat in server.seats if seat.player_id is None)
            for character in session.scalars(
                select(Character).where(
                    Character.server_id == server.id,
                    Character.assignment_id.is_not(None),
                    Character.rarity == "legend",
                )
            ):
                character.artist_seat_id = other.id
            session.commit()

    def choose(self, character_id: str):
        return self.client.put(
            f"/servers/{self.code}/gacha/standard-rate-up",
            json={"character_id": character_id},
            headers=bearer(make_token(ADMIN)),
        )

    def setup_characters(self, rarity: str) -> list[str]:
        with self.session_factory() as session:
            return [
                str(c)
                for c in session.scalars(
                    select(Character.id)
                    .join(Server, Server.id == Character.server_id)
                    .where(
                        Server.code == self.code,
                        Character.assignment_id.is_not(None),
                        Character.rarity == rarity,
                    )
                )
            ]

    def set_day(self, day: int) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.test_day = day
            session.commit()

    def test_no_rate_up_until_you_choose_one(self) -> None:
        gacha = self.gacha()
        self.assertIsNone(gacha["standard_rate_up"])
        self.assertIsNone(gacha["standard_rate_up_pulled"])
        self.assertTrue(gacha["can_choose_standard_rate_up"])

    def test_a_starter_legend_is_rated_up_once_chosen(self) -> None:
        [legend, *_] = self.setup_characters("legend")
        response = self.choose(legend)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["standard_rate_up"], legend)
        self.assertFalse(response.json()["can_choose_standard_rate_up"])
        self.assertEqual(self.gacha()["standard_rate_up"], legend)

        with self.session_factory() as session:
            seat = session.scalar(
                select(ServerSeat)
                .join(Server, Server.id == ServerSeat.server_id)
                .where(Server.code == self.code, ServerSeat.player_id.is_not(None))
            )
            self.assertEqual(
                pulls.featured(session, seat, Banner.STANDARD),
                {uuid.UUID(legend)},
            )

    def test_it_is_chosen_once(self) -> None:
        [legend, *_] = self.setup_characters("legend")
        self.assertEqual(self.choose(legend).status_code, 200)
        response = self.choose(legend)
        self.assertEqual(response.status_code, 409, response.text)
        self.assertEqual(response.json()["detail"], "You already chose your rate-up")

    def test_it_holds_across_weeks(self) -> None:
        [legend, *_] = self.setup_characters("legend")
        self.set_day(3)
        self.assertEqual(self.choose(legend).status_code, 200)
        self.set_day(8)  # The next Monday
        gacha = self.gacha()
        self.assertEqual(gacha["standard_rate_up"], legend)
        self.assertFalse(gacha["can_choose_standard_rate_up"])
        self.set_day(50)
        self.assertEqual(self.gacha()["standard_rate_up"], legend)

    def test_pulling_it_uses_it_up(self) -> None:
        [legend, *_] = self.setup_characters("legend")
        self.assertEqual(self.choose(legend).status_code, 200)

        chosen = SimpleNamespace(id=uuid.UUID(legend))
        still_rated_up: list[bool] = []

        def pick(candidates, rate_up, rng):
            # Whether the chosen legend was rated up for each pull, as it
            # pulled; the chosen legend whenever a pull lands on it.
            still_rated_up.append(rate_up(chosen))
            return next((c for c in candidates if rate_up(c)), candidates[0])

        # Every pull a legend, so the first lands on it.
        with (
            patch("app.pulls.pick_character", side_effect=pick),
            patch("app.pulls.pull_rarity", return_value=Rarity.LEGEND),
        ):
            response = self.pull(10, "standard")
        self.assertEqual(response.status_code, 200, response.text)
        ids = [o["character"]["id"] for o in response.json()["outcomes"]]
        self.assertEqual(ids[0], legend)
        # Rated up for the pull that lands on it, then no more.
        self.assertEqual(still_rated_up, [True] + [False] * 9)

        gacha = response.json()["gacha"]
        self.assertIsNone(gacha["standard_rate_up"])
        self.assertEqual(gacha["standard_rate_up_pulled"], legend)
        self.assertFalse(gacha["can_choose_standard_rate_up"], "no second choice")
        [_, other, *_] = [*self.setup_characters("legend"), None]
        if other:
            self.assertEqual(self.choose(other).status_code, 409)

    def test_only_starter_legends_can_be_chosen(self) -> None:
        [basic, *_] = self.setup_characters("basic")
        response = self.choose(basic)
        self.assertEqual(response.status_code, 409, response.text)
        self.assertTrue(self.gacha()["can_choose_standard_rate_up"])

    def test_a_legend_you_own_cant_be_chosen(self) -> None:
        [legend, *_] = self.setup_characters("legend")
        with self.session_factory() as session:
            yours = session.scalar(
                select(ServerSeat)
                .join(Server, Server.id == ServerSeat.server_id)
                .where(Server.code == self.code, ServerSeat.player_id.is_not(None))
            )
            session.get(Character, uuid.UUID(legend)).artist_seat_id = yours.id
            session.commit()
        response = self.choose(legend)
        self.assertEqual(response.status_code, 409, response.text)
        self.assertIn("don't own", response.json()["detail"])
        self.assertTrue(self.gacha()["can_choose_standard_rate_up"])

    def test_a_legend_that_isnt_a_starter_cant_be_chosen(self) -> None:
        [legend, *_] = self.setup_characters("legend")
        with self.session_factory() as session:
            character = session.get(Character, uuid.UUID(legend))
            character.assignment_id = None  # As if crowned, not drawn in the setup.
            session.commit()
        self.assertEqual(self.choose(legend).status_code, 409)

    def test_unknown_characters_are_not_found(self) -> None:
        response = self.choose("00000000-0000-0000-0000-000000000000")
        self.assertEqual(response.status_code, 404, response.text)

    def test_without_a_choice_standard_pulls_rate_up_nobody(self) -> None:
        with patch("app.pulls.pick_character", wraps=pulls.pick_character) as pick:
            self.assertEqual(self.pull(10, "standard").status_code, 200)
        self.assertFalse(
            any(call.args[1](c) for call in pick.call_args_list for c in call.args[0])
        )


class SpeedStandardRateUpTests(SpeedTestCase):
    def test_speed_sessions_have_none(self) -> None:
        self.launch()
        gacha = self.get(f"/servers/{self.code}/gacha").json()
        self.assertIsNone(gacha["standard_rate_up"])
        self.assertFalse(gacha["can_choose_standard_rate_up"])
        with self.session_factory() as session:
            character = session.scalar(
                select(Character.id)
                .join(Server, Server.id == Character.server_id)
                .where(Server.code == self.code)
                .limit(1)
            )
        response = self.client.put(
            f"/servers/{self.code}/gacha/standard-rate-up",
            json={"character_id": str(character)},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 409, response.text)
