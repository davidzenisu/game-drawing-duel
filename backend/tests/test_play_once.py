from unittest.mock import patch

from sqlalchemy import func, select

from app import finale, rules
from app.models import Player
from tests.helpers import ApiTestCase


class PlayOnceTests(ApiTestCase):
    """The games tests share, see `ApiTestCase.play_once`."""

    plays = 0

    def setUp(self) -> None:
        super().setUp()
        # Nothing played by another test.
        self.enterContext(patch.dict(ApiTestCase._played, clear=True))

    def new_game(self) -> None:
        """An empty game, as the next test's."""
        self.tearDown()
        ApiTestCase.setUp(self)

    def sign_up_sam(self, name: str = "Sam") -> str:
        type(self).plays += 1
        self.files.upload(name, b"drawing", content_type="image/png", metadata={})
        return self.sign_up("auth0|sam", name)["first_name"]

    def players(self) -> int:
        with self.session_factory() as session:
            return session.scalar(select(func.count()).select_from(Player))

    def played(self, *args: str) -> int:
        """How often asking for it now plays it."""
        before = self.plays
        self.play_once(self.sign_up_sam, *args)
        return self.plays - before

    def test_the_next_test_gets_a_copy(self) -> None:
        self.assertEqual(self.play_once(self.sign_up_sam), "Sam")
        # What a test does next stays its own.
        self.sign_up("auth0|robin", "Robin")
        self.files.delete("Sam")

        self.new_game()
        self.assertEqual(self.players(), 0)
        before = self.plays
        self.assertEqual(self.play_once(self.sign_up_sam), "Sam")
        self.assertEqual(self.plays, before, "not played again")
        self.assertEqual(self.players(), 1)
        self.assertEqual(self.files.download("Sam"), b"drawing")

    def test_other_games_are_played(self) -> None:
        self.assertEqual(self.played(), 1)
        self.new_game()
        self.assertEqual(self.played("Samuel"), 1, "other arguments")
        self.new_game()
        with patch.dict(rules.REST_DAYS, dict.fromkeys(rules.REST_DAYS, 0)):
            self.assertEqual(self.played(), 1, "other rules")
        self.new_game()
        self.assertEqual(self.played(), 0)

    def test_a_changed_game_goes_on(self) -> None:
        self.assertEqual(self.played(), 1)
        self.new_game()
        self.sign_up("auth0|robin", "Robin")
        self.assertEqual(self.played(), 1)
        self.assertEqual(self.players(), 2, "Robin is still there")

    def test_a_patched_app_or_test_plays_and_shares_nothing(self) -> None:
        with patch.object(finale, "settle"):
            self.assertEqual(self.played(), 1)
        self.new_game()
        self.sign_up_sam = self.sign_up_sam
        self.assertEqual(self.played(), 1)
        del self.sign_up_sam
        self.new_game()
        self.assertEqual(self.played(), 1, "neither was kept")
