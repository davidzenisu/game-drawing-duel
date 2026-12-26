import unittest
from datetime import UTC, datetime

from app import days
from app.models import Server
from app.rules import Theme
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


if __name__ == "__main__":
    unittest.main()
