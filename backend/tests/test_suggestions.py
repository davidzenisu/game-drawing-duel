from tests.helpers import bearer, make_token
from tests.test_servers import ADMIN, ServerTestCase

SAM = "auth0|sam"
KIM = "auth0|kim"


class SuggestionTests(ServerTestCase):
    """A lobby with Alex (the admin) and Sam; Kim plays on another server."""

    def setUp(self) -> None:
        super().setUp()
        self.code = self.create().json()["code"]
        self.sign_up(SAM, "Sam")
        self.assertEqual(self.claim(self.code, 1, SAM).status_code, 200)
        self.sign_up(KIM, "Kim")
        other = self.create(["Lee", "Max", "Ana", "Tom"], subject=KIM)
        self.assertEqual(other.status_code, 201, other.text)
        self.other = other.json()["code"]

    def suggest(self, subject: str = ADMIN, code: str | None = None, **body):
        return self.client.post(
            f"/servers/{code or self.code}/suggestions",
            json={
                "kind": "idea",
                "title": "Dark mode",
                "description": "Easier on the eyes at night.",
                **body,
            },
            headers=bearer(make_token(subject)),
        )

    def board(self, subject: str = ADMIN, code: str | None = None):
        return self.client.get(
            f"/servers/{code or self.code}/suggestions",
            headers=bearer(make_token(subject)),
        )

    def vote(self, suggestion_id: str, subject: str, up: bool = True):
        method = self.client.put if up else self.client.delete
        return method(
            f"/servers/{self.code}/suggestions/{suggestion_id}/vote",
            headers=bearer(make_token(subject)),
        )

    def test_players_post_ideas_and_bugs_the_server_sees(self) -> None:
        posted = self.suggest(title="  Dark mode  ")
        self.assertEqual(posted.status_code, 201, posted.text)
        idea = posted.json()
        self.assertEqual(
            (idea["kind"], idea["title"], idea["author"], idea["votes"], idea["yours"]),
            ("idea", "Dark mode", "Alex", 0, True),
        )
        bug = self.suggest(SAM, kind="bug", title="Crash on undo").json()
        board = self.board(SAM).json()
        self.assertEqual({s["title"] for s in board}, {"Dark mode", "Crash on undo"})
        mine = next(s for s in board if s["id"] == bug["id"])
        self.assertEqual((mine["author"], mine["yours"]), ("Sam", True))
        self.assertEqual(
            self.board(SAM).json()[0]["description"], board[0]["description"]
        )

    def test_only_the_servers_players_see_and_post(self) -> None:
        self.suggest()
        self.assertEqual(self.board(KIM).status_code, 403)
        self.assertEqual(self.suggest(KIM).status_code, 403)
        self.assertEqual(
            self.board(KIM, self.other).json(), [], "another server's board"
        )
        self.suggest(KIM, self.other, title="More themes")
        self.assertEqual([s["title"] for s in self.board().json()], ["Dark mode"])

    def test_a_suggestion_needs_a_title_a_description_and_a_kind(self) -> None:
        self.assertEqual(self.suggest(title=" ").status_code, 422)
        self.assertEqual(self.suggest(description="").status_code, 422)
        self.assertEqual(self.suggest(kind="rant").status_code, 422)
        self.assertEqual(self.suggest(title="x" * 81).status_code, 422)

    def test_upvotes_count_once_rank_the_board_and_can_be_taken_back(self) -> None:
        first = self.suggest(SAM, title="First").json()
        second = self.suggest(SAM, title="Second").json()
        self.assertEqual(
            [s["title"] for s in self.board().json()],
            ["Second", "First"],
            "newest first",
        )
        voted = self.vote(first["id"], ADMIN)
        self.assertEqual(voted.status_code, 200, voted.text)
        self.assertEqual((voted.json()["votes"], voted.json()["voted"]), (1, True))
        self.assertEqual(self.vote(first["id"], ADMIN).json()["votes"], 1, "once")
        self.assertEqual(
            [s["title"] for s in self.board().json()],
            ["First", "Second"],
            "most upvoted first",
        )
        taken = self.vote(first["id"], ADMIN, up=False).json()
        self.assertEqual((taken["votes"], taken["voted"]), (0, False))
        self.assertEqual(self.vote(second["id"], SAM).status_code, 422, "not your own")
        self.assertEqual(self.vote(second["id"], KIM).status_code, 403)

    def test_another_servers_suggestion_cant_be_voted_on(self) -> None:
        theirs = self.suggest(KIM, self.other).json()
        self.assertEqual(self.vote(theirs["id"], ADMIN).status_code, 404)

    def remove(self, suggestion_id: str, subject: str, permissions=None):
        return self.client.delete(
            f"/servers/{self.code}/suggestions/{suggestion_id}",
            headers=bearer(make_token(subject, permissions=permissions)),
        )

    def test_authors_remove_their_own_and_server_admins_any(self) -> None:
        mine = self.suggest(SAM, title="Mine").json()
        theirs = self.suggest(title="Alex's").json()
        self.vote(theirs["id"], SAM)
        self.assertEqual(
            {s["title"]: s["removable"] for s in self.board(SAM).json()},
            {"Mine": True, "Alex's": False},
        )
        self.assertEqual(self.remove(theirs["id"], SAM).status_code, 403)
        self.assertEqual(self.remove(mine["id"], SAM).status_code, 204)
        self.assertEqual([s["title"] for s in self.board().json()], ["Alex's"])

        # Sam, as a server admin, removes Alex's too, with its upvote.
        admin = ["read:api", "manage:servers"]
        listed = self.client.get(
            f"/servers/{self.code}/suggestions",
            headers=bearer(make_token(SAM, permissions=admin)),
        ).json()
        self.assertTrue(listed[0]["removable"])
        self.assertEqual(self.remove(theirs["id"], SAM, admin).status_code, 204)
        self.assertEqual(self.board().json(), [])
        self.assertEqual(self.remove(theirs["id"], ADMIN).status_code, 404)

    def set_status(
        self, suggestion_id: str, value: str, subject: str = SAM, admin=True
    ):
        permissions = ["read:api", "manage:servers"] if admin else None
        return self.client.put(
            f"/servers/{self.code}/suggestions/{suggestion_id}/status",
            json={"status": value},
            headers=bearer(make_token(subject, permissions=permissions)),
        )

    def confirm_fixed(self, suggestion_id: str, subject: str = ADMIN):
        return self.client.post(
            f"/servers/{self.code}/suggestions/{suggestion_id}/fixed",
            headers=bearer(make_token(subject)),
        )

    def test_suggestions_are_open_and_only_server_admins_set_their_status(self) -> None:
        idea = self.suggest().json()
        self.assertEqual(idea["status"], "open")
        self.assertEqual(
            self.set_status(idea["id"], "in_progress", admin=False).status_code, 403
        )
        for value in ("in_progress", "rejected", "in_review", "open"):
            changed = self.set_status(idea["id"], value)
            self.assertEqual(changed.status_code, 200, changed.text)
            self.assertEqual(changed.json()["status"], value)
            self.assertEqual(self.board(SAM).json()[0]["status"], value)
        self.assertEqual(
            self.set_status(idea["id"], "done").status_code, 422, "up to the author"
        )
        self.assertEqual(self.set_status(idea["id"], "closed").status_code, 422)
        theirs = self.suggest(KIM, self.other).json()
        self.assertEqual(self.set_status(theirs["id"], "in_review").status_code, 404)

    def test_the_author_confirms_a_fix_in_review_and_gets_a_pull_once(self) -> None:
        from app.models import Gift, GiftDelivery, ServerSeat
        from app.routers.suggestions import fixed_message

        idea = self.suggest(title="Dark mode").json()
        self.assertEqual(
            self.confirm_fixed(idea["id"]).status_code, 409, "not in review yet"
        )
        self.set_status(idea["id"], "in_review")
        self.assertEqual(
            self.confirm_fixed(idea["id"], SAM).status_code, 403, "not Sam's"
        )

        confirmed = self.confirm_fixed(idea["id"])
        self.assertEqual(confirmed.status_code, 200, confirmed.text)
        self.assertEqual(confirmed.json()["status"], "done")
        self.assertEqual(self.confirm_fixed(idea["id"]).status_code, 409, "only once")
        self.assertEqual(
            self.set_status(idea["id"], "open").status_code, 409, "done stays done"
        )

        with self.session_factory() as session:
            gifts = session.query(Gift).all()
            self.assertEqual(len(gifts), 1)
            gift = gifts[0]
            self.assertEqual(
                (gift.message, gift.pulls, gift.stars),
                ("Dark mode has been fixed. Thank you for reporting it.", 1, 0),
            )
            self.assertEqual(gift.message, fixed_message("Dark mode"))
            seats = [
                session.get(ServerSeat, d.seat_id).name
                for d in session.query(GiftDelivery).all()
            ]
        self.assertEqual(seats, ["Alex"], "only to its author")

    def comment(self, suggestion_id: str, text: str, subject: str = SAM, code=None):
        return self.client.post(
            f"/servers/{code or self.code}/suggestions/{suggestion_id}/comments",
            json={"text": text},
            headers=bearer(make_token(subject)),
        )

    def comments(self, suggestion_id: str, subject: str = ADMIN, code=None):
        return self.client.get(
            f"/servers/{code or self.code}/suggestions/{suggestion_id}/comments",
            headers=bearer(make_token(subject)),
        )

    def uncomment(
        self, suggestion_id: str, comment_id: str, subject: str, permissions=None
    ):
        return self.client.delete(
            f"/servers/{self.code}/suggestions/{suggestion_id}/comments/{comment_id}",
            headers=bearer(make_token(subject, permissions=permissions)),
        )

    def test_players_comment_on_suggestions_oldest_first(self) -> None:
        idea = self.suggest().json()
        self.assertEqual(idea["comments"], 0)
        posted = self.comment(idea["id"], "  Same here, on my phone.  ")
        self.assertEqual(posted.status_code, 201, posted.text)
        self.assertEqual(
            {k: posted.json()[k] for k in ("author", "text", "yours", "removable")},
            {
                "author": "Sam",
                "text": "Same here, on my phone.",
                "yours": True,
                "removable": True,
            },
        )
        self.comment(idea["id"], "Only at night, though.", ADMIN)
        listed = self.comments(idea["id"]).json()
        self.assertEqual(
            [(c["author"], c["text"], c["yours"]) for c in listed],
            [
                ("Sam", "Same here, on my phone.", False),
                ("Alex", "Only at night, though.", True),
            ],
        )
        self.assertEqual(self.board(SAM).json()[0]["comments"], 2)

    def test_a_comment_holds_1_to_500_characters(self) -> None:
        idea = self.suggest().json()
        self.assertEqual(self.comment(idea["id"], " ").status_code, 422)
        self.assertEqual(self.comment(idea["id"], "x" * 501).status_code, 422)
        self.assertEqual(self.comment(idea["id"], "x" * 500).status_code, 201)

    def test_only_the_servers_players_comment_and_read_comments(self) -> None:
        idea = self.suggest().json()
        self.comment(idea["id"], "Yes please")
        self.assertEqual(self.comments(idea["id"], KIM).status_code, 403)
        self.assertEqual(self.comment(idea["id"], "Me too", KIM).status_code, 403)
        theirs = self.suggest(KIM, self.other).json()
        self.assertEqual(
            self.comments(theirs["id"]).status_code, 404, "another server's"
        )
        self.assertEqual(self.comment(theirs["id"], "Hi", ADMIN).status_code, 404)

    def test_rejected_and_done_suggestions_take_no_new_comments(self) -> None:
        idea = self.suggest().json()
        for value in ("in_progress", "in_review", "open"):
            self.set_status(idea["id"], value)
            self.assertEqual(self.comment(idea["id"], value).status_code, 201, value)
        self.set_status(idea["id"], "rejected")
        self.assertEqual(self.comment(idea["id"], "But why?").status_code, 409)
        self.set_status(idea["id"], "in_review")
        self.confirm_fixed(idea["id"])
        self.assertEqual(self.comment(idea["id"], "Thanks!").status_code, 409)
        self.assertEqual(len(self.comments(idea["id"]).json()), 3, "they stay")

    def test_authors_remove_their_comments_and_server_admins_any(self) -> None:
        idea = self.suggest().json()
        mine = self.comment(idea["id"], "Mine").json()
        theirs = self.comment(idea["id"], "Alex's", ADMIN).json()
        self.assertEqual(
            {c["text"]: c["removable"] for c in self.comments(idea["id"], SAM).json()},
            {"Mine": True, "Alex's": False},
        )
        self.assertEqual(self.uncomment(idea["id"], theirs["id"], SAM).status_code, 403)
        self.assertEqual(self.uncomment(idea["id"], mine["id"], SAM).status_code, 204)
        self.assertEqual(
            [c["text"] for c in self.comments(idea["id"]).json()], ["Alex's"]
        )
        admin = ["read:api", "manage:servers"]
        self.assertEqual(
            self.uncomment(idea["id"], theirs["id"], SAM, admin).status_code, 204
        )
        self.assertEqual(self.comments(idea["id"]).json(), [])
        self.assertEqual(
            self.uncomment(idea["id"], theirs["id"], ADMIN).status_code, 404
        )

    def test_removing_a_suggestion_removes_its_comments(self) -> None:
        from app.models import SuggestionComment

        idea = self.suggest().json()
        self.comment(idea["id"], "Yes please")
        self.assertEqual(self.remove(idea["id"], ADMIN).status_code, 204)
        with self.session_factory() as session:
            self.assertEqual(session.query(SuggestionComment).count(), 0)

    def test_server_admins_work_on_the_board_of_a_server_without_a_seat(self) -> None:
        idea = self.suggest(SAM).json()
        admin = bearer(make_token(KIM, permissions=["read:api", "manage:servers"]))
        board = f"/servers/{self.code}/suggestions"
        path = f"{board}/{idea['id']}"

        [listed] = self.client.get(board, headers=admin).json()
        self.assertEqual(
            (listed["author"], listed["yours"], listed["voted"], listed["removable"]),
            ("Sam", False, False, True),
        )
        changed = self.client.put(
            f"{path}/status", json={"status": "in_progress"}, headers=admin
        )
        self.assertEqual(changed.status_code, 200, changed.text)
        self.assertEqual(self.board(SAM).json()[0]["status"], "in_progress")

        posted = self.client.post(
            f"{path}/comments", json={"text": "On it."}, headers=admin
        )
        self.assertEqual(posted.status_code, 201, posted.text)
        keys = ("author", "yours", "removable", "by_admin", "reportable")
        self.assertEqual(
            [posted.json()[k] for k in keys], ["Kim", True, True, True, False]
        )
        [seen] = self.comments(idea["id"], SAM).json()
        self.assertEqual([seen[k] for k in keys], ["Kim", False, False, True, False])
        self.assertEqual(self.board(SAM).json()[0]["comments"], 1)
        report = self.client.post(
            f"/servers/{self.code}/reports",
            json={"kind": "comment", "content_id": seen["id"]},
            headers=bearer(make_token(SAM)),
        )
        self.assertEqual(report.status_code, 422, report.text)

        # Taking part as a player still needs a seat.
        for method, url, body in (
            ("POST", board, {"kind": "idea", "title": "x", "description": "x"}),
            ("PUT", f"{path}/vote", None),
            ("DELETE", f"{path}/vote", None),
            ("POST", f"{path}/fixed", None),
        ):
            answer = self.client.request(method, url, json=body, headers=admin)
            self.assertEqual(answer.status_code, 403, f"{method} {url}")

        self.assertEqual(
            self.client.delete(
                f"{path}/comments/{seen['id']}", headers=admin
            ).status_code,
            204,
        )
        self.assertEqual(self.client.delete(path, headers=admin).status_code, 204)
        self.assertEqual(self.board(SAM).json(), [])

    def test_comments_of_server_admins_who_play_there_are_marked_too(self) -> None:
        idea = self.suggest().json()
        self.comment(idea["id"], "As a player")
        self.client.post(
            f"/servers/{self.code}/suggestions/{idea['id']}/comments",
            json={"text": "As an admin"},
            headers=bearer(make_token(SAM, permissions=["read:api", "manage:servers"])),
        )
        self.assertEqual(
            [
                (c["author"], c["text"], c["by_admin"], c["reportable"])
                for c in self.comments(idea["id"]).json()
            ],
            [("Sam", "As a player", False, True), ("Sam", "As an admin", True, True)],
        )

    def test_deleting_an_admins_account_deletes_their_comments_elsewhere(self) -> None:
        from app.account_deletion import delete_account
        from app.models import Player

        idea = self.suggest().json()
        self.client.post(
            f"/servers/{self.code}/suggestions/{idea['id']}/comments",
            json={"text": "On it."},
            headers=bearer(make_token(KIM, permissions=["read:api", "manage:servers"])),
        )
        # Someone else plays on Kim's server, so the player record stays.
        self.assertEqual(self.claim(self.other, 1, SAM).status_code, 200)
        with self.session_factory() as session:
            delete_account(session, session.query(Player).filter_by(auth0_id=KIM).one())
            session.commit()
        self.assertEqual(self.comments(idea["id"]).json(), [])
