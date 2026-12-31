import json
from unittest.mock import patch

from sqlalchemy import func, select

from app.models import (
    ChallengerPrompt,
    Character,
    Hurry,
    PlayerBlock,
    Report,
    Server,
    ServerSeat,
)
from app.moderation import REMOVED_TITLE
from app.schemas import SketchData
from app.storage import StorageUnavailable
from tests.helpers import bearer, make_token
from tests.test_account_deletion import DeletionMixin
from tests.test_fights import ROBIN, SAM, FightTestCase
from tests.test_setup import ADMIN

OWNER = "auth0|owner"
KIM = "auth0|kim"


class ModerationTestCase(DeletionMixin, FightTestCase):
    """A launched game of Alex (its admin), Sam and Robin, with an account
    that has the admin permission outside of it."""

    def ask(self, method: str, path: str, subject: str, json=None):
        token = make_token(
            subject,
            permissions=["read:api", "manage:servers"] if subject == OWNER else None,
        )
        return self.client.request(method, path, json=json, headers=bearer(token))

    def call(self, method: str, path: str, subject: str, json=None):
        return self.ask(method, f"/servers/{self.code}{path}", subject, json)

    def ok(self, response):
        self.assertLess(response.status_code, 300, response.text)
        return response.json() if response.content else None

    def report(self, subject: str, kind: str, content_id=None, **body):
        if content_id is not None:
            body["content_id"] = str(content_id)
        return self.call("POST", "/reports", subject, {"kind": kind, **body})

    def overview(self, subject: str) -> dict:
        return self.ok(self.call("GET", "/moderation", subject))

    def reports(self, subject: str = ADMIN) -> list[dict]:
        return self.ok(self.call("GET", "/reports", subject))

    def decide(self, report: dict, remove: bool, subject: str = ADMIN):
        path = f"/reports/{report['id']}/decision"
        if subject == OWNER:
            return self.ask("PUT", f"/manage{path}", OWNER, {"remove": remove})
        return self.call("PUT", path, subject, {"remove": remove})

    def drawing_of(self, position: int) -> str:
        with self.session_factory() as session:
            return str(
                session.scalars(
                    select(Character.id)
                    .join(ServerSeat, ServerSeat.id == Character.artist_seat_id)
                    .where(ServerSeat.position == position)
                ).first()
            )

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


class ReportTests(ModerationTestCase):
    def test_a_reported_drawing_goes_to_the_admin_who_removes_it(self) -> None:
        drawing = self.drawing_of(2)
        self.ok(self.report(SAM, "drawing", drawing, reason=" Rude "))
        self.assertEqual(self.overview(ADMIN)["open_reports"], 1)
        [entry] = self.reports()
        self.assertEqual(
            (entry["kind"], entry["content_id"], entry["author"]),
            ("drawing", drawing, "Robin"),
        )
        self.assertEqual((entry["reports"], entry["reasons"]), (1, ["Rude"]))
        self.assertNotIn("Sam", json.dumps(entry))

        self.ok(self.decide(entry, remove=True))
        self.assertEqual(self.reports(), [])
        sketch = self.ok(self.ask("GET", f"/characters/{drawing}/sketch", SAM))
        SketchData.model_validate(sketch)
        self.assertEqual(sketch["strokes"][0]["type"], "fill")
        overview = self.overview(ROBIN)
        self.assertEqual(overview["removed_drawings"], [drawing])
        self.assertFalse(overview["can_review"])
        pool = self.ok(self.call("GET", "/pool", SAM))
        self.assertIn(REMOVED_TITLE, json.dumps(pool))
        for subject in (ADMIN, SAM, ROBIN):
            self.today(subject)
        self.assertEqual(self.next_day().status_code, 200)

    def test_a_removed_challenger_loses_its_prompts_title_too(self) -> None:
        with self.session_factory() as session:
            drawing = session.scalars(
                select(Character).where(Character.prompt_id.is_not(None))
            ).first()
            seat = session.get(ServerSeat, drawing.artist_seat_id)
            prompt_id = drawing.prompt_id
            drawing_id, position = drawing.id, seat.position
        reporter = SAM if position != 1 else ROBIN
        self.ok(self.report(reporter, "drawing", drawing_id))
        [entry] = self.ok(self.ask("GET", "/manage/reports", OWNER))
        self.ok(self.decide(entry, True, OWNER))
        with self.session_factory() as session:
            prompt = session.get(ChallengerPrompt, prompt_id)
            self.assertEqual(prompt.title, REMOVED_TITLE)

    def test_several_reports_of_one_thing_are_decided_together(self) -> None:
        idea = self.suggest(ROBIN)
        self.ok(self.report(SAM, "suggestion", idea, reason="Spam"))
        self.ok(self.report(SAM, "suggestion", idea, reason="Again"))
        self.ok(self.report(ADMIN, "suggestion", idea))
        [entry] = self.reports()
        self.assertEqual((entry["reports"], entry["reasons"]), (2, ["Spam"]))
        self.ok(self.decide(entry, remove=False))
        self.assertEqual(self.reports(), [])
        self.assertEqual(self.decide(entry, remove=True).status_code, 404)
        self.assertEqual(len(self.ok(self.call("GET", "/suggestions", SAM))), 1)
        # What the admin kept, the game's admins can still remove.
        [decided] = self.ok(self.ask("GET", "/manage/reports", OWNER))
        self.assertEqual((decided["decision"], decided["reports"]), ("kept", 2))
        self.ok(self.decide(decided, True, OWNER))
        self.assertEqual(self.ok(self.call("GET", "/suggestions", SAM)), [])
        [decided] = self.ok(self.ask("GET", "/manage/reports", OWNER))
        self.assertEqual((decided["decision"], decided["reports"]), ("removed", 2))

    def test_comments_messages_and_names_can_be_removed(self) -> None:
        idea = self.suggest(SAM)
        comment = self.comment(ROBIN, idea)
        message = self.hurry(sender=2, target=1)
        self.ok(self.report(SAM, "comment", comment))
        self.ok(self.report(SAM, "message", message))
        self.ok(self.report(SAM, "player", position=2))
        entries = {e["kind"]: e for e in self.reports()}
        self.assertEqual(
            {k: e["text"] for k, e in entries.items()},
            {"comment": "Hm", "message": "Quick!", "player": "Robin"},
        )
        for entry in entries.values():
            self.ok(self.decide(entry, remove=True))
        self.assertEqual(
            self.ok(self.call("GET", f"/suggestions/{idea}/comments", SAM)), []
        )
        self.assertEqual(self.overview(SAM)["messages"], [])
        seats = self.server(self.code, SAM)["seats"]
        self.assertEqual(seats[2]["name"], "Player 3")

    def test_only_messages_to_you_that_arrived_can_be_reported(self) -> None:
        arrived = self.hurry(sender=2, target=1)
        coming = self.hurry(sender=2, target=1, day=99)
        self.assertEqual([m["id"] for m in self.overview(SAM)["messages"]], [arrived])
        self.assertEqual(self.report(ADMIN, "message", arrived).status_code, 404)
        self.assertEqual(self.report(SAM, "message", coming).status_code, 404)

    def test_the_admins_own_things_go_past_them(self) -> None:
        drawing = self.drawing_of(0)
        self.ok(self.report(SAM, "drawing", drawing))
        self.assertEqual(self.reports(), [])
        self.assertEqual(self.overview(ADMIN)["open_reports"], 0)
        [entry] = self.ok(self.ask("GET", "/manage/reports", OWNER))
        self.assertEqual((entry["author"], entry["server_code"]), ("Alex", self.code))
        self.assertEqual(self.decide(entry, False).status_code, 404)
        self.ok(self.decide(entry, True, OWNER))
        self.assertEqual(self.overview(SAM)["removed_drawings"], [drawing])

    def test_what_cant_be_reported(self) -> None:
        self.assertEqual(
            self.report(ROBIN, "drawing", self.drawing_of(2)).status_code, 422
        )
        self.assertEqual(self.report(SAM, "player", position=1).status_code, 422)
        self.assertEqual(self.report(SAM, "player", position=9).status_code, 404)
        self.assertEqual(self.report(SAM, "player").status_code, 422)
        self.assertEqual(self.report(SAM, "drawing").status_code, 422)
        missing = "00000000-0000-0000-0000-000000000000"
        for kind in ("drawing", "message", "suggestion", "comment"):
            self.assertEqual(self.report(SAM, kind, missing).status_code, 404, kind)

    def test_only_admins_see_and_decide_reports(self) -> None:
        self.ok(self.report(SAM, "drawing", self.drawing_of(2)))
        [entry] = self.reports()
        self.assertEqual(self.call("GET", "/reports", SAM).status_code, 403)
        self.assertEqual(self.decide(entry, True, SAM).status_code, 403)
        self.assertEqual(self.ask("GET", "/manage/reports", ADMIN).status_code, 403)
        self.sign_up(KIM, "Kim")
        self.assertEqual(self.call("GET", "/moderation", KIM).status_code, 403)
        self.assertEqual(
            self.report(KIM, "drawing", self.drawing_of(2)).status_code, 403
        )

    def test_nothing_changes_if_the_drawing_cant_be_replaced(self) -> None:
        self.ok(self.report(SAM, "drawing", self.drawing_of(2)))
        [entry] = self.reports()
        with patch.object(self.files, "upload", side_effect=StorageUnavailable("x")):
            self.assertEqual(self.decide(entry, True).status_code, 503)
        self.assertEqual(self.reports(), [entry])
        self.assertEqual(self.overview(SAM)["removed_drawings"], [])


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
        self.assertEqual(overview["messages"], [])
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
    def test_reports_and_blocks_go_with_the_account(self) -> None:
        self.ok(self.call("PUT", "/players/2/block", SAM))
        self.ok(self.report(ROBIN, "player", position=1))
        self.ok(self.report(SAM, "player", position=2))
        self.ok(self.report(SAM, "drawing", self.drawing_of(2)))
        self.deleted(ROBIN)
        self.assertEqual(self.count(PlayerBlock), 0)
        with self.session_factory() as session:
            self.assertEqual(session.scalars(select(Report.kind)).all(), ["drawing"])
        [entry] = self.reports()
        self.assertEqual(entry["author"], "Deleted player")

    def test_reports_go_with_a_cancelled_server(self) -> None:
        self.ok(self.report(SAM, "drawing", self.drawing_of(2)))
        self.ok(self.call("DELETE", "", SAM))
        with self.session_factory() as session:
            self.assertEqual(session.scalar(select(func.count(Report.id))), 0)
