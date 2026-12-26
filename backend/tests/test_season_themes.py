import unittest
from datetime import UTC, datetime

from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app import days, retheme
from app.database import SCHEMA, Base
from app.models import ChallengerPrompt, Character, Player, Server, ServerSeat
from app.rules import CHALLENGER, Theme
from app.speed import SPEED

# A Wednesday: week 0 is its Monday to Sunday, so day 6 is week 1's Monday.
LAUNCH = datetime(2026, 10, 7, 9, tzinfo=UTC)
# The first day of week 7, season 2's first week.
WEEK_7 = 6 + 6 * 7


def server(mode: str = "regular") -> Server:
    return Server(code="123456", mode=mode, launched_at=LAUNCH)


class SeasonThemesTest(unittest.TestCase):
    def test_season_1_has_its_seven(self) -> None:
        week_1 = [days.theme_of(server(), d) for d in range(6, 13)]
        self.assertEqual(
            week_1,
            [
                Theme.FOREST,
                Theme.BEACH,
                Theme.VOLCANO,
                Theme.SNOW,
                Theme.JUNGLE,
                Theme.SPACE,
                Theme.CASTLE,
            ],
        )
        self.assertEqual(days.theme_of(server(), 1), Theme.VOLCANO, "a Wednesday")

    def test_season_2_switches_on_week_7(self) -> None:
        self.assertEqual(days.theme_of(server(), WEEK_7 - 1), Theme.CASTLE)
        week_7 = [days.theme_of(server(), d) for d in range(WEEK_7, WEEK_7 + 7)]
        self.assertEqual(
            week_7,
            [
                Theme.SUNKEN,
                Theme.BAZAAR,
                Theme.SWAMP,
                Theme.TEMPLE,
                Theme.FRONTIER,
                Theme.SKY,
                Theme.CANDY,
            ],
        )

    def test_a_season_without_a_set_keeps_the_last_one(self) -> None:
        season_3 = WEEK_7 + 6 * 7
        self.assertEqual(days.theme_of(server(), season_3), Theme.SUNKEN)

    def test_a_challenger_takes_its_fight_days_theme(self) -> None:
        # Written on the Friday of week 6, fought on week 7's Monday.
        self.assertEqual(days.challenger_theme(server(), WEEK_7 - 3), Theme.SUNKEN)
        self.assertEqual(days.challenger_theme(server(), WEEK_7 - 4), Theme.CASTLE)

    def test_speed_mode_mixes_the_seasons(self) -> None:
        speed = server(SPEED)
        self.assertEqual(
            [days.theme_of(speed, d) for d in range(1, 7)],
            [
                Theme.VOLCANO,
                Theme.TEMPLE,
                Theme.JUNGLE,
                Theme.SKY,
                Theme.CASTLE,
                Theme.SUNKEN,
            ],
        )


class RethemeTest(unittest.TestCase):
    def setUp(self) -> None:
        self.engine = create_engine(
            "sqlite://",
            poolclass=StaticPool,
            execution_options={"schema_translate_map": {SCHEMA: None}},
        )
        Base.metadata.create_all(self.engine)
        self.session = Session(self.engine)
        admin = Player(auth0_id="admin", first_name="Alex")
        self.session.add(admin)
        self.session.flush()
        self.server = Server(code="123456", admin_id=admin.id, launched_at=LAUNCH)
        self.seat = ServerSeat(server=self.server, position=0, name="Alex")
        self.session.add_all([self.server, self.seat])
        self.session.flush()

    def tearDown(self) -> None:
        self.session.close()
        self.engine.dispose()

    def challenger(
        self, drawn: int, theme: Theme
    ) -> tuple[ChallengerPrompt, Character]:
        prompt = ChallengerPrompt(
            author_seat_id=self.seat.id,
            subject_seat_id=self.seat.id,
            day=drawn - 1,
            title="Puddle Kraken",
            theme=theme.value,
        )
        character = Character(
            server_id=self.server.id,
            artist_seat_id=self.seat.id,
            subject_seat_id=self.seat.id,
            title="Puddle Kraken",
            rarity=CHALLENGER,
            prompt=CHALLENGER,
            day=drawn,
            theme=theme.value,
        )
        self.session.add_all([prompt, character])
        return prompt, character

    def test_week_7s_challengers_get_season_2s_themes(self) -> None:
        # Fought on week 7's Monday and Sunday, given season 1's themes.
        monday = self.challenger(WEEK_7 - 2, Theme.FOREST)
        sunday = self.challenger(WEEK_7 + 4, Theme.CASTLE)
        # Fought the Sunday before and the Monday after: left alone.
        before = self.challenger(WEEK_7 - 3, Theme.CASTLE)
        after = self.challenger(WEEK_7 + 5, Theme.SUNKEN)
        self.session.flush()

        done = retheme.retheme_week(self.session, self.server, 7)

        self.assertEqual(done, retheme.Rethemed(prompts=2, characters=2))
        for (prompt, character), theme in [
            (monday, Theme.SUNKEN),
            (sunday, Theme.CANDY),
            (before, Theme.CASTLE),
            (after, Theme.SUNKEN),
        ]:
            self.assertEqual((prompt.theme, character.theme), (theme, theme))
        self.assertEqual(
            retheme.retheme_week(self.session, self.server, 7),
            retheme.Rethemed(prompts=0, characters=0),
            "nothing left to change",
        )


if __name__ == "__main__":
    unittest.main()
