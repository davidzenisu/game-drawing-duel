from sqlalchemy import select

from app.models import (
    ArenaVote,
    ChallengerPrompt,
    Character,
    Pull,
    PullGrant,
    Server,
    ServerSeat,
    WeeklyHero,
)
from tests.helpers import bearer, make_token
from tests.test_drawing_uploads import SKETCH
from tests.test_fights import FightTestCase
from tests.test_gifts import SERVER_ADMIN
from tests.test_setup import ADMIN


class AdminDrawingTests(FightTestCase):
    """A launched test session whose three players drew a challenger on
    day 2."""

    def manage(self, path: str, permissions=SERVER_ADMIN):
        return self.client.get(
            f"/manage/{path}",
            headers=bearer(make_token(ADMIN, permissions=permissions)),
        )

    def test_only_server_admins_see_the_drawings(self) -> None:
        drawings = self.manage(f"servers/{self.code}/drawings", ["read:api"])
        self.assertEqual(drawings.status_code, 403)
        some_id = self.manage(f"servers/{self.code}/drawings").json()[0]["id"]
        sketch = self.manage(f"characters/{some_id}/sketch", ["read:api"])
        self.assertEqual(sketch.status_code, 403)

    def test_a_servers_drawings_come_setup_first_then_by_day(self) -> None:
        response = self.manage(f"servers/{self.code}/drawings")
        self.assertEqual(response.status_code, 200, response.text)
        drawings = response.json()
        setup = [d for d in drawings if d["day"] is None]
        challengers = [d for d in drawings if d["day"] is not None]
        self.assertTrue(setup)
        self.assertEqual(drawings, setup + challengers, "setup drawings first")
        self.assertTrue(all(d["date"] is None for d in setup))
        self.assertEqual([d["day"] for d in challengers], [2, 2, 2])
        self.assertEqual([d["artist"] for d in challengers], ["Alex", "Sam", "Robin"])
        self.assertEqual(len({d["date"] for d in challengers}), 1)
        self.assertEqual({d["prompt"] for d in challengers}, {"challenger"})

        self.assertEqual(self.manage("servers/000000/drawings").status_code, 404)

    def test_admins_load_any_drawing(self) -> None:
        drawing = self.manage(f"servers/{self.code}/drawings").json()[-1]
        # From any account with the permission, on the server or not.
        self.sign_up("auth0|stranger", "Pat")
        response = self.client.get(
            f"/manage/characters/{drawing['id']}/sketch",
            headers=bearer(make_token("auth0|stranger", permissions=SERVER_ADMIN)),
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json(), SKETCH)
        missing = self.manage("characters/00000000-0000-0000-0000-000000000000/sketch")
        self.assertEqual(missing.status_code, 404)

    def test_only_server_admins_export_the_drawings(self) -> None:
        export = self.manage(f"servers/{self.code}/drawings/export", ["read:api"])
        self.assertEqual(export.status_code, 403)
        missing = self.manage("servers/000000/drawings/export")
        self.assertEqual(missing.status_code, 404)

    def test_the_export_holds_every_drawing_with_its_details(self) -> None:
        # Day 3: Alex boosts the challenger they may; day 4: Alex fights.
        [target] = self.today()["boost"]["targets"]
        boosted = target["challenger"]["id"]
        self.assertEqual(self.boost({boosted: 2}).status_code, 200)
        self.next_day()
        fought = self.today()["fight"]["challenger"]["id"]
        fighters = self.owned()[:2]
        self.assertEqual(self.pick(fighters).status_code, 200)

        listed = self.manage(f"servers/{self.code}/drawings").json()
        response = self.manage(f"servers/{self.code}/drawings/export")
        self.assertEqual(response.status_code, 200, response.text)
        export = response.json()
        self.assertEqual(export["code"], self.code)
        self.assertTrue(export["is_test"])
        self.assertEqual(
            export["players"][:3],
            [
                {"position": 0, "name": "Alex"},
                {"position": 1, "name": "Sam"},
                {"position": 2, "name": "Robin"},
            ],
        )
        drawings = {d["id"]: d for d in export["drawings"]}
        self.assertEqual(
            [d["id"] for d in export["drawings"]],
            [d["id"] for d in listed],
            "in the order of the list",
        )

        setup = next(d for d in export["drawings"] if d["day"] is None)
        self.assertIsNone(setup["theme"])
        self.assertIsNone(setup["prompt_author"])
        self.assertFalse(setup["premade_prompt"])

        challenger = drawings[boosted]
        self.assertEqual(challenger["day"], 2)
        self.assertIsNotNone(challenger["theme"])
        self.assertIsNotNone(challenger["created_at"])
        self.assertTrue(challenger["premade_prompt"], "nobody wrote a prompt")
        self.assertIsNone(challenger["prompt_author"])
        alex_boosts = [b for b in challenger["boosts"] if not b["by_chance"]]
        self.assertEqual(
            [(b["booster"]["name"], b["day"], b["stars"]) for b in alex_boosts],
            [("Alex", 3, 2)],
        )

        [against] = [
            f for f in drawings[fought]["fights"] if f["owner"]["name"] == "Alex"
        ]
        self.assertEqual(against["role"], "challenger")
        self.assertEqual(against["day"], 4)
        self.assertEqual([f["character_id"] for f in against["fighters"]], fighters)
        self.assertIsNotNone(against["won"], "decided right away")
        for fighter in fighters:
            [fight] = [f for f in drawings[fighter]["fights"] if f["day"] == 4]
            self.assertEqual(fight["role"], "fighter")
            self.assertEqual(fight["challenger_id"], fought)
            self.assertEqual(fight["won"], not against["won"])

        self.assertNotIn("auth0", response.text, "no account details")
        self.assertNotIn("player_id", response.text)

    def test_the_export_names_who_wrote_the_prompt(self) -> None:
        with self.session_factory() as session:
            prompt = session.scalars(select(ChallengerPrompt)).first()
            prompt.premade = False
            prompt.hint = "Who would win a staring contest"
            session.commit()
            drawn = session.scalar(
                select(Character.id).where(Character.prompt_id == prompt.id)
            )
            author = prompt.author_seat_id
        export = self.manage(f"servers/{self.code}/drawings/export").json()
        [drawing] = [d for d in export["drawings"] if d["id"] == str(drawn)]
        self.assertFalse(drawing["premade_prompt"])
        self.assertEqual(drawing["hint"], "Who would win a staring contest")
        with self.session_factory() as session:
            position = session.get(ServerSeat, author).position
        self.assertEqual(drawing["prompt_author"]["position"], position)

    def test_the_export_holds_arena_votes(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            first, second = sorted(
                session.scalars(select(Character.id).where(Character.day == 2)).all()[
                    :2
                ]
            )
            session.add(
                ArenaVote(
                    server_id=server.id,
                    voter_seat_id=server.seats[2].id,
                    week=7,
                    day=8,
                    first_id=first,
                    second_id=second,
                    winner_id=second,
                )
            )
            session.commit()
        export = self.manage(f"servers/{self.code}/drawings/export").json()
        drawings = {d["id"]: d for d in export["drawings"]}
        [lost] = drawings[str(first)]["arena_votes"]
        [won] = drawings[str(second)]["arena_votes"]
        self.assertEqual((lost["result"], won["result"]), ("lost", "won"))
        self.assertEqual(lost["opponent_id"], str(second))
        self.assertEqual(lost["voter"], {"position": 2, "name": "Robin"})
        self.assertIsNone(drawings[str(first)]["arena_hero"])
        self.assertIsNone(drawings[str(first)]["weekly_hero"])


class PromptAuthorTests(FightTestCase):
    """The pool and your collection say who wrote a challenger's prompt."""

    def test_owned_challengers_say_who_wrote_their_prompt(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            seat = server.seats[0]
            challenger = session.scalars(
                select(Character).where(Character.day == 2)
            ).first()
            prompt = session.get(ChallengerPrompt, challenger.prompt_id)
            prompt.premade = False
            author = next(
                s.position for s in server.seats if s.id == prompt.author_seat_id
            )
            grant = PullGrant(seat_id=seat.id, reason="test")
            session.add(grant)
            session.flush()
            session.add(
                Pull(
                    seat_id=seat.id,
                    grant_id=grant.id,
                    character_id=challenger.id,
                    number=1,
                    rarity=challenger.rarity,
                )
            )
            # Crowned, so it's in the pool too.
            session.add(
                WeeklyHero(
                    server_id=server.id,
                    day=7,
                    character_id=challenger.id,
                    stars=9,
                    place=1,
                    rarity="legend",
                )
            )
            session.commit()
            challenger_id = str(challenger.id)
        collection = self.get(f"/servers/{self.code}/collection").json()
        owned = {o["character"]["id"]: o["character"] for o in collection}
        self.assertEqual(owned[challenger_id]["prompt_author_position"], author)
        self.assertFalse(owned[challenger_id]["default_prompt"])
        pool = {c["id"]: c for c in self.get(f"/servers/{self.code}/pool").json()}
        self.assertEqual(pool[challenger_id]["prompt_author_position"], author)
        self.assertFalse(pool[challenger_id]["default_prompt"])
        export = self.client.get(
            f"/manage/servers/{self.code}/drawings/export",
            headers=bearer(make_token(ADMIN, permissions=SERVER_ADMIN)),
        ).json()
        [drawing] = [d for d in export["drawings"] if d["id"] == challenger_id]
        self.assertEqual(
            {k: drawing["weekly_hero"][k] for k in ("day", "place", "stars", "rarity")},
            {"day": 7, "place": 1, "stars": 9, "rarity": "legend"},
        )
        setup = [c for c in owned.values() if c["day"] is None]
        self.assertTrue(setup)
        for drawing in setup:
            self.assertIsNone(drawing["prompt_author_position"])
            self.assertFalse(drawing["default_prompt"])
