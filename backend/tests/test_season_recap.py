from collections import Counter
from unittest.mock import patch

from sqlalchemy import func, select

from app import player_stats, rules, season_recap
from app.models import (
    Boost,
    Character,
    Fight,
    Hurry,
    Player,
    Server,
    ServerSeat,
    Trophy,
)
from tests.helpers import bearer, make_token
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, PLAYERS


class SeasonRecapTests(ArenaTestCase):
    """A season's recap, see `app/season_recap.py`. Playing to a real season's
    end takes 50 days: these tests make seasons a week long
    (`rules.SEASON_WEEKS`) around the request instead, so season 1 is weeks
    0 and 1 and its recap opens on day 15."""

    def setUp(self) -> None:
        super().setUp()
        self.to_the_first_world()

    def recap(self, season: int, subject: str = ADMIN, weeks: int = 1):
        with patch.object(rules, "SEASON_WEEKS", weeks):
            return self.get(f"/servers/{self.code}/seasons/{season}/recap", subject)

    def seat(self, session, subject: str = ADMIN) -> ServerSeat:
        return session.scalar(
            select(ServerSeat)
            .join(Player, Player.id == ServerSeat.player_id)
            .join(Server, Server.id == ServerSeat.server_id)
            .where(Server.code == self.code, Player.auth0_id == subject)
        )

    def test_it_opens_once_the_next_season_starts(self) -> None:
        refused = self.recap(1, weeks=6)
        self.assertEqual(refused.status_code, 409, "season 1 is weeks 0 to 6")
        self.assertIn("when season 2 starts", refused.json()["detail"])
        self.assertEqual(self.recap(2).status_code, 409, "season 2 is going on")
        self.assertEqual(self.recap(0).status_code, 409, "no season 0")
        response = self.recap(1)
        self.assertEqual(response.status_code, 200, response.text)
        mine, theirs = response.json(), self.recap(1, PLAYERS[1]).json()
        self.assertEqual(mine["season"], 1)
        self.assertEqual(mine["players"], theirs["players"], "everyone's")
        self.assertNotEqual(mine["you"], theirs["you"], "each their own")

    def test_closing_it_the_first_time_earns_pulls(self) -> None:
        def unseen(subject: str = ADMIN, weeks: int = 1):
            with patch.object(rules, "SEASON_WEEKS", weeks):
                return self.get(f"/servers/{self.code}/today", subject).json()[
                    "unseen_recaps"
                ]

        def seen(season: int, weeks: int = 1):
            with patch.object(rules, "SEASON_WEEKS", weeks):
                return self.post(f"seasons/{season}/recap/seen")

        self.assertEqual(unseen(weeks=6), [], "season 1 isn't over")
        self.assertEqual(seen(1, weeks=6).status_code, 409)
        self.assertEqual(unseen(), [1])
        before = self.get(f"/servers/{self.code}/gacha").json()["tickets"]
        response = seen(1)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["tickets"], before + rules.SEASON_RECAP_PULLS)
        self.assertEqual(unseen(), [], "seen")
        self.assertEqual(unseen(PLAYERS[1]), [1], "each their own")
        again = seen(1).json()
        self.assertEqual(again["tickets"], before + rules.SEASON_RECAP_PULLS, "once")

    def test_admins_can_preview_it_with_the_numbers_so_far(self) -> None:
        def preview(season: int, permissions: list[str], weeks: int = 6):
            with patch.object(rules, "SEASON_WEEKS", weeks):
                return self.client.get(
                    f"/servers/{self.code}/seasons/{season}/recap?preview=true",
                    headers=bearer(make_token(ADMIN, permissions=permissions)),
                )

        admin = ["read:api", "manage:servers"]
        self.assertEqual(preview(1, ["read:api"]).status_code, 403, "admins only")
        response = preview(1, admin)
        self.assertEqual(response.status_code, 200, "season 1 is going on")
        so_far = response.json()["you"]
        self.assertTrue(so_far["drawings"], "the drawings so far")
        self.assertEqual(preview(2, admin).status_code, 409, "season 2 hasn't started")
        self.assertEqual(preview(0, admin).status_code, 409)
        # Once it's over, the preview is the recap.
        self.assertEqual(preview(1, admin, weeks=1).json(), self.recap(1).json())
        # A preview never counts as seeing it.
        with patch.object(rules, "SEASON_WEEKS", 1):
            today = self.get(f"/servers/{self.code}/today").json()
        self.assertEqual(today["unseen_recaps"], [1])

    def test_your_drawings_and_their_boosts(self) -> None:
        you = self.recap(1).json()["you"]
        with self.session_factory() as session:
            seat = self.seat(session)
            # Fought on days 1 to 14: drawn on days -1 to 12.
            drawn = list(
                session.scalars(
                    select(Character)
                    .where(
                        Character.artist_seat_id == seat.id,
                        Character.assignment_id.is_(None),
                        Character.day <= 12,
                    )
                    .order_by(Character.day)
                )
            )
            boosts = session.execute(
                select(Boost.booster_seat_id, Boost.challenger_id, Boost.stars).where(
                    Boost.challenger_id.in_([c.id for c in drawn])
                )
            ).all()
            stars, fans = Counter(), Counter()
            for booster, challenger, given in boosts:
                stars[str(challenger)] += given
                fans[booster] += given
            positions = {s.id: s.position for s in seat.server.seats}
            top = sorted(drawn, key=lambda c: (-stars[str(c.id)], c.day))[:3]
            possible = [
                season_recap.possible_boost_stars(session, seat.server, c) for c in top
            ]
        self.assertTrue(drawn)
        self.assertEqual([c["id"] for c in you["drawings"]], [str(c.id) for c in drawn])
        self.assertEqual(you["boost_stars"], sum(stars.values()))
        self.assertGreater(you["boost_stars"], 0)
        best = max(fans.values())
        self.assertEqual(you["fan"]["value"], best)
        self.assertIn(
            you["fan"]["position"],
            {positions[s] for s, n in fans.items() if n == best},
        )
        self.assertEqual(
            [(b["character"]["id"], b["stars"]) for b in you["top"]],
            [(str(c.id), stars[str(c.id)]) for c in top],
        )
        # The ones you gave, to whose challengers most.
        with self.session_factory() as session:
            seat = self.seat(session)
            given = Counter()
            for artist, stars_given in session.execute(
                select(Character.artist_seat_id, Boost.stars)
                .join(Boost, Boost.challenger_id == Character.id)
                .where(Boost.booster_seat_id == seat.id, Character.day <= 12)
            ):
                given[positions[artist]] += stars_given
        self.assertGreater(you["boosts_given"], 0)
        self.assertEqual(you["boosts_given"], sum(given.values()))
        self.assertEqual(you["favourite"]["value"], max(given.values()))
        self.assertEqual(
            you["favourite"]["position"],
            min(p for p, n in given.items() if n == max(given.values())),
            "the first in the roster on a tie",
        )
        for b, most in zip(you["top"], possible, strict=True):
            self.assertEqual(b["possible"], max(most, b["stars"]))
            self.assertGreaterEqual(b["possible"], b["stars"])
        # Every player boosting it but its artist and the one fighting it,
        # giving it all of their day's stars.
        self.assertTrue(all(p % rules.BOOST_STARS == 0 for p in possible))

    def test_your_best_win_and_your_nemesis(self) -> None:
        you = self.recap(1).json()["you"]
        with self.session_factory() as session:
            seat = self.seat(session)
            fights = list(
                session.scalars(
                    select(Fight).where(
                        Fight.owner_seat_id == seat.id,
                        Fight.day <= 14,
                        Fight.surrendered.is_(False),
                        Fight.challenger_stars.is_not(None),
                    )
                )
            )
        for key, won in (("best_win", True), ("nemesis", False)):
            mine = [f for f in fights if f.fighters_win is won]
            if not mine:
                self.assertIsNone(you[key], key)
                continue
            strongest = max(f.challenger_stars for f in mine)
            fight = you[key]
            self.assertEqual(fight["stars"], strongest, key)
            match = next(
                f
                for f in sorted(mine, key=lambda f: f.day)
                if f.challenger_stars == strongest
            )
            self.assertEqual(fight["character"]["id"], str(match.challenger_id), key)
            self.assertEqual(
                (fight["day"], fight["your_stars"]),
                (match.day, match.fighter_stars),
                key,
            )
        self.assertIsNotNone(you["best_win"] or you["nemesis"])

    def test_your_hurrier_and_their_messages(self) -> None:
        self.assertIsNone(self.recap(1).json()["you"]["hurrier"], "no hurries yet")
        with self.session_factory() as session:
            seat = self.seat(session)
            sam, robin = (self.seat(session, s) for s in PLAYERS[1:])
            for sender, day, message in (
                (sam, 3, "Draw faster!"),
                (robin, 4, None),
                (robin, 6, "Tick tock"),
                (robin, 8, "Tick tock"),
                (robin, 9, "Hurry up!"),
                (sam, 10, None),
                # The next season's: not counted.
                (sam, 15, "Season 2!"),
            ):
                session.add(
                    Hurry(
                        sender_seat_id=sender.id,
                        target_seat_id=seat.id,
                        day=day,
                        at_fraction=0.5,
                        message=message,
                    )
                )
            session.commit()
            robin_position = robin.position
        hurrier = self.recap(1).json()["you"]["hurrier"]
        self.assertEqual(
            hurrier,
            {
                "position": robin_position,
                "value": 4,
                # Newest first, each once.
                "messages": ["Hurry up!", "Tick tock"],
            },
        )

    def test_every_players_season_totals_trophies_and_champions(self) -> None:
        recap = self.recap(1).json()
        players = recap["players"]
        self.assertEqual([p["position"] for p in players], list(range(len(PLAYERS))))
        for p in players:
            self.assertEqual([s["stat"] for s in p["stats"]], list(player_stats.STATS))
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            values = player_stats.values(session, server, 1, 14)
            trophies = dict(
                session.execute(
                    select(ServerSeat.position, func.count())
                    .join(Trophy, Trophy.seat_id == ServerSeat.id)
                    .where(ServerSeat.server_id == server.id, Trophy.day <= 14)
                    .group_by(ServerSeat.position)
                ).all()
            )
            positions = {s.id: s.position for s in server.seats}
        for stat in player_stats.STATS:
            by_position = {positions[id]: v for id, v in values[stat].items()}
            column = {
                p["position"]: next(s for s in p["stats"] if s["stat"] == stat)
                for p in players
            }
            if stat != "busy-streak":
                self.assertEqual(
                    {k: c["value"] for k, c in column.items()}, by_position, stat
                )
            else:
                # The longest streak in the season, at least the one it ends with.
                for k, c in column.items():
                    self.assertGreaterEqual(c["value"], by_position[k])
            best = max(c["value"] for c in column.values())
            self.assertEqual(
                {k for k, c in column.items() if c["champion"]},
                {k for k, c in column.items() if best and c["value"] == best},
                stat,
            )
        self.assertEqual(
            {p["position"]: sum(s["trophies"] for s in p["stats"]) for p in players},
            {p["position"]: trophies.get(p["position"], 0) for p in players},
        )
        self.assertTrue(any(s["trophies"] for p in players for s in p["stats"]))

    def test_a_player_with_nothing_to_show(self) -> None:
        """A player who drew nothing in the season gets an empty story."""
        with self.session_factory() as session:
            seat = self.seat(session)
            # As if they were the next season's.
            for i, c in enumerate(
                session.scalars(
                    select(Character).where(
                        Character.artist_seat_id == seat.id,
                        Character.assignment_id.is_(None),
                    )
                )
            ):
                c.day = 30 + i
            session.commit()
        you = self.recap(1).json()["you"]
        self.assertEqual(
            (you["drawings"], you["boost_stars"], you["fan"], you["top"]),
            ([], 0, None, []),
        )
