import io
import json
import os
from unittest.mock import patch
from urllib.error import HTTPError

from sqlalchemy import func, select

from app import auth0_management
from app.auth0_management import AccountsUnavailable, Auth0Accounts, get_accounts
from app.main import app
from app.models import (
    Character,
    Gift,
    GiftDelivery,
    Hurry,
    Player,
    Server,
    ServerSeat,
    Suggestion,
    SuggestionComment,
    TutorialSeen,
)
from tests.helpers import ApiTestCase, bearer, make_token
from tests.test_fights import ROBIN, SAM, FightTestCase
from tests.test_setup import ADMIN, FRIEND_SUBJECTS, SetupTestCase


class FakeAccounts:
    def __init__(self) -> None:
        self.deleted: list[str] = []
        self.unavailable = False

    def delete(self, auth0_id: str) -> None:
        if self.unavailable:
            raise AccountsUnavailable("down")
        self.deleted.append(auth0_id)


class DeletionMixin:
    def setUp(self) -> None:
        super().setUp()
        self.accounts = FakeAccounts()
        app.dependency_overrides[get_accounts] = lambda: self.accounts

    def delete_me(self, subject: str = ADMIN):
        return self.client.delete("/me", headers=bearer(make_token(subject)))

    def deleted(self, subject: str) -> None:
        response = self.delete_me(subject)
        self.assertEqual(response.status_code, 204, response.text)

    def count(self, model) -> int:
        with self.session_factory() as session:
            return session.scalar(select(func.count()).select_from(model))

    def server(self, code: str, subject: str) -> dict:
        return self.client.get(
            f"/servers/{code}", headers=bearer(make_token(subject))
        ).json()

    def names(self, code: str, subject: str) -> list[str]:
        return [p["name"] for p in self.server(code, subject)["seats"]]


class AccountTests(DeletionMixin, ApiTestCase):
    def test_a_player_without_servers_is_gone(self) -> None:
        self.sign_up()
        self.client.put("/me/tutorials/draw", headers=bearer(make_token()))
        self.deleted("auth0|alex")
        self.assertEqual(self.accounts.deleted, ["auth0|alex"])
        self.assertEqual((self.count(Player), self.count(TutorialSeen)), (0, 0))
        me = self.client.get("/me", headers=bearer(make_token()))
        self.assertEqual(me.status_code, 404)

    def test_only_your_own_account_goes(self) -> None:
        self.sign_up()
        self.sign_up("auth0|sam", "Sam")
        self.deleted("auth0|sam")
        self.assertEqual(self.accounts.deleted, ["auth0|sam"])
        me = self.client.get("/me", headers=bearer(make_token()))
        self.assertEqual(me.json()["first_name"], "Alex")

    def test_the_sign_in_goes_without_having_signed_up_and_twice(self) -> None:
        self.deleted("auth0|alex")
        self.deleted("auth0|alex")
        self.assertEqual(len(self.accounts.deleted), 2)

    def test_nothing_is_deleted_if_the_sign_in_cant_be(self) -> None:
        self.sign_up()
        self.accounts.unavailable = True
        with self.assertLogs("app", "ERROR"):
            response = self.delete_me()
        self.assertEqual(response.status_code, 503)
        self.assertIn("Try again", response.json()["detail"])
        self.assertEqual(self.count(Player), 1)

    def test_without_the_settings_nothing_is_deleted(self) -> None:
        self.sign_up()
        del app.dependency_overrides[get_accounts]
        with patch.dict(os.environ, clear=True):
            response = self.delete_me()
        self.assertEqual(response.status_code, 503)
        self.assertEqual(self.count(Player), 1)

    def test_it_needs_a_sign_in(self) -> None:
        self.assertEqual(self.client.delete("/me").status_code, 401)
        self.assertEqual(self.accounts.deleted, [])


class ServerNotStartedTests(DeletionMixin, SetupTestCase):
    def test_a_lobby_nobody_else_joined_is_deleted(self) -> None:
        self.create()
        self.deleted(ADMIN)
        self.assertEqual(
            (self.count(Player), self.count(Server), self.count(ServerSeat)),
            (0, 0, 0),
        )

    def test_a_setup_is_cancelled_for_the_others(self) -> None:
        code = self.create().json()["code"]
        self.join_everyone(code)
        self.start(code)
        self.deleted(FRIEND_SUBJECTS[0])
        server = self.server(code, ADMIN)
        self.assertEqual(server["phase"], "cancelled")
        self.assertEqual(server["cancelled_by"], "Deleted player")
        self.assertEqual(self.names(code, ADMIN)[1], "Deleted player")

    def test_the_last_one_on_a_server_takes_it_along(self) -> None:
        code = self.create().json()["code"]
        self.join_everyone(code)
        for subject in (ADMIN, *FRIEND_SUBJECTS):
            self.deleted(subject)
        self.assertEqual((self.count(Server), self.count(Player)), (0, 0))


class RunningGameTests(DeletionMixin, FightTestCase):
    def test_the_game_goes_on_without_the_players_name(self) -> None:
        drawings, files = self.count(Character), dict(self.files.files)
        before = self.names(self.code, SAM)
        self.deleted(ROBIN)
        names = self.names(self.code, SAM)
        self.assertEqual(names[2], "Deleted player")
        self.assertEqual(names[:2], before[:2])
        self.assertTrue(self.server(self.code, SAM)["seats"][2]["joined"])
        self.assertEqual(self.count(Character), drawings)
        self.assertEqual(self.files.files, files)
        with self.session_factory() as session:
            players = session.scalars(select(Player)).all()
        gone = next(p for p in players if p.first_name == "Deleted player")
        self.assertEqual(gone.auth0_id, f"deleted|{gone.id}")
        for _ in range(4):
            self.assertEqual(self.next_day().status_code, 200)
            for subject in (ADMIN, SAM):
                today = self.get(f"/servers/{self.code}/today", subject)
                self.assertEqual(today.status_code, 200, today.text)

    def test_signing_up_again_starts_anew(self) -> None:
        self.deleted(ROBIN)
        self.sign_up(ROBIN, "Robin")
        mine = self.client.get("/servers/mine", headers=bearer(make_token(ROBIN)))
        self.assertEqual(mine.json(), [])

    def test_the_admins_server_goes_to_the_next_player(self) -> None:
        self.deleted(ADMIN)
        self.assertTrue(self.server(self.code, SAM)["is_admin"])
        self.assertFalse(self.server(self.code, ROBIN)["is_admin"])

    def test_several_deleted_players_have_different_names(self) -> None:
        self.deleted(ADMIN)
        self.deleted(SAM)
        self.assertEqual(
            self.names(self.code, ROBIN)[:3],
            ["Deleted player", "Deleted player 2", "Robin"],
        )
        self.assertTrue(self.server(self.code, ROBIN)["is_admin"])

    def test_the_last_player_takes_the_game_and_its_drawings_along(self) -> None:
        for subject in (SAM, ROBIN, ADMIN):
            self.deleted(subject)
        for model in (Server, ServerSeat, Character, Player):
            self.assertEqual(self.count(model), 0, model.__name__)
        self.assertEqual(self.files.files, {})

    def test_what_the_player_wrote_to_others_is_deleted(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server))
            alex, sam, robin = server.seats[:3]
            theirs = Suggestion(
                server_id=server.id,
                author_seat_id=robin.id,
                kind="idea",
                title="Robin's",
                description="",
            )
            kept = Suggestion(
                server_id=server.id,
                author_seat_id=sam.id,
                kind="idea",
                title="Sam's",
                description="",
            )
            session.add_all([theirs, kept])
            session.flush()
            session.add_all(
                [
                    SuggestionComment(
                        suggestion_id=kept.id, author_seat_id=robin.id, text="Me too"
                    ),
                    Hurry(
                        sender_seat_id=robin.id,
                        target_seat_id=sam.id,
                        day=3,
                        at_fraction=0.5,
                        message="Quick!",
                    ),
                    Gift(
                        message="For you",
                        pulls=1,
                        sender_id=robin.player_id,
                        server_id=server.id,
                        deliveries=[
                            GiftDelivery(seat_id=robin.id),
                            GiftDelivery(seat_id=sam.id),
                        ],
                    ),
                    *(
                        Gift(
                            message=message,
                            pulls=0,
                            server_id=server.id,
                            deliveries=[GiftDelivery(seat_id=alex.id)],
                        )
                        for message in (
                            "Robin cleared world 1/stage 2 with your Sam!",
                            "Sam cleared world 1/stage 2 with your Robin!",
                        )
                    ),
                ]
            )
            session.commit()
        self.deleted(ROBIN)
        with self.session_factory() as session:
            self.assertEqual(session.scalars(select(Suggestion.title)).all(), ["Sam's"])
            self.assertEqual(session.scalars(select(SuggestionComment)).all(), [])
            self.assertEqual(session.scalars(select(Hurry.message)).all(), [None])
            self.assertEqual(
                set(session.scalars(select(Gift.message))),
                {
                    "For you",
                    "Deleted player cleared world 1/stage 2 with your Sam!",
                    "Sam cleared world 1/stage 2 with your Deleted player!",
                },
            )
            self.assertEqual(session.scalars(select(Gift.sender_id)).all(), [None] * 3)
            self.assertEqual(session.scalar(select(func.count(GiftDelivery.id))), 3)


class Auth0AccountsTests(ApiTestCase):
    def setUp(self) -> None:
        super().setUp()
        self.accounts = Auth0Accounts("tenant.example", "id", "secret")
        self.requests: list = []

    def open(self, *answers):
        left = list(answers)

        def urlopen(request, timeout):
            self.requests.append(request)
            answer = left.pop(0)
            if isinstance(answer, Exception):
                raise answer
            return io.BytesIO(answer)

        return patch.object(auth0_management, "urlopen", urlopen)

    def test_it_deletes_the_user_with_a_token_of_its_own(self) -> None:
        with self.open(b'{"access_token": "abc"}', b""):
            self.accounts.delete("google-oauth2|12/3")
        token, deletion = self.requests
        self.assertEqual(token.full_url, "https://tenant.example/oauth/token")
        self.assertEqual(
            json.loads(token.data),
            {
                "grant_type": "client_credentials",
                "client_id": "id",
                "client_secret": "secret",
                "audience": "https://tenant.example/api/v2/",
            },
        )
        self.assertEqual(deletion.get_method(), "DELETE")
        self.assertEqual(
            deletion.full_url,
            "https://tenant.example/api/v2/users/google-oauth2%7C12%2F3",
        )
        self.assertEqual(deletion.get_header("Authorization"), "Bearer abc")

    def test_a_problem_with_auth0_is_told_apart(self) -> None:
        refused = HTTPError("https://tenant.example", 403, "Forbidden", None, None)
        for answers in (
            (refused,),
            (b'{"access_token": "abc"}', refused),
            (OSError("no network"),),
            (b"no json",),
            (b"{}",),
        ):
            with self.open(*answers), self.assertRaises(AccountsUnavailable):
                self.accounts.delete("auth0|alex")
