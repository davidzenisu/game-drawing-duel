from sqlalchemy import select

from app.models import Hurry, PlayerBlock, Server
from tests.helpers import bearer, make_token
from tests.test_account_deletion import DeletionMixin
from tests.test_fights import ROBIN, SAM, FightTestCase
from tests.test_setup import ADMIN


class ModerationTestCase(DeletionMixin, FightTestCase):
    """A launched game of Alex (its admin), Sam and Robin."""

    def call(self, method: str, path: str, subject: str, json=None):
        return self.client.request(
            method,
            f"/servers/{self.code}{path}",
            json=json,
            headers=bearer(make_token(subject)),
        )

    def ok(self, response):
        self.assertLess(response.status_code, 300, response.text)
        return response.json() if response.content else None

    def overview(self, subject: str) -> dict:
        return self.ok(self.call("GET", "/moderation", subject))

    def suggest(self, subject: str) -> str:
        body = {"kind": "idea", "title": "Idea", "description": "More"}
        return self.ok(self.call("POST", "/suggestions", subject, body))["id"]

    def comment(self, subject: str, suggestion_id: str) -> str:
        path = f"/suggestions/{suggestion_id}/comments"
        return self.ok(self.call("POST", path, subject, {"text": "Hm"}))["id"]

    def hurry(self, sender: int, target: int, day: int = 1) -> str:
        with self.session_factory() as session:
            server = session.scalar(select(Server))
            hurry = Hurry(
                sender_seat_id=server.seats[sender].id,
                target_seat_id=server.seats[target].id,
                day=day,
                at_fraction=0.5,
                message="Quick!",
            )
            session.add(hurry)
            session.commit()
            return str(hurry.id)


class BlockTests(ModerationTestCase):
    def block(self, subject: str, position: int, method: str = "PUT"):
        return self.call(method, f"/players/{position}/block", subject)

    def test_blocking_hides_what_a_player_writes_from_you_only(self) -> None:
        idea = self.suggest(SAM)
        self.suggest(ROBIN)
        self.comment(ROBIN, idea)
        self.hurry(sender=2, target=1)
        for _ in range(2):
            self.ok(self.block(SAM, 2))
        overview = self.overview(SAM)
        self.assertEqual(overview["blocked_positions"], [2])
        [mine] = self.ok(self.call("GET", "/suggestions", SAM))
        self.assertEqual((mine["id"], mine["comments"]), (idea, 0))
        path = f"/suggestions/{idea}/comments"
        self.assertEqual(self.ok(self.call("GET", path, SAM)), [])
        self.assertEqual(len(self.ok(self.call("GET", path, ADMIN))), 1)
        self.assertEqual(len(self.ok(self.call("GET", "/suggestions", ROBIN))), 2)
        self.assertEqual(self.overview(ROBIN)["blocked_positions"], [])

        self.ok(self.block(SAM, 2, "DELETE"))
        self.assertEqual(self.overview(SAM)["blocked_positions"], [])
        self.assertEqual(len(self.ok(self.call("GET", path, SAM))), 1)

    def test_a_blocked_players_hurry_hits_without_its_message(self) -> None:
        with self.session_factory() as session:
            day = session.scalar(select(Server.test_day))
        self.hurry(sender=2, target=1, day=day)

        def hurries() -> list[dict]:
            return self.today(SAM)["incoming_hurries"]

        self.assertEqual([h["message"] for h in hurries()], ["Quick!"])
        self.ok(self.block(SAM, 2))
        self.assertEqual([h["message"] for h in hurries()], [None])

    def test_who_cant_be_blocked(self) -> None:
        self.assertEqual(self.block(SAM, 1).status_code, 422)
        self.assertEqual(self.block(SAM, 9).status_code, 404)
        self.assertEqual(self.block(SAM, 3).status_code, 422, "hasn't joined")


class DeletedAccountTests(ModerationTestCase):
    def test_blocks_go_with_the_account(self) -> None:
        self.ok(self.call("PUT", "/players/2/block", SAM))
        self.deleted(ROBIN)
        self.assertEqual(self.count(PlayerBlock), 0)
