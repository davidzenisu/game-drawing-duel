from collections import Counter
from fractions import Fraction
from unittest.mock import patch

from sqlalchemy import func, select
from sqlalchemy.orm import selectinload

from app import boost_balance, days, player_stats, rules, season_recap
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
            most = {
                c.id: max(
                    stars[str(c.id)],
                    season_recap.possible_boost_stars(session, seat.server, c),
                )
                for c in drawn
                if stars[str(c.id)] > 0
            }
            # By their share of the most they could have got, the earliest
            # first on a tie.
            top = sorted(
                (c for c in drawn if c.id in most),
                key=lambda c: (-Fraction(stars[str(c.id)], most[c.id]), c.day),
            )[:3]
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
        self.assertEqual([b["possible"] for b in you["top"]], [most[c.id] for c in top])
        shares = [Fraction(b["stars"], b["possible"]) for b in you["top"]]
        self.assertEqual(shares, sorted(shares, reverse=True), "by share")
        self.assertTrue(all(b["possible"] >= b["stars"] for b in you["top"]))
        # Its three boosters, each giving it all of their day's stars.
        with self.session_factory() as session:
            server = self.seat(session).server
            for c in top:
                day = c.day + days.FIGHT_AFTER_DRAWING - 1
                self.assertEqual(
                    season_recap.possible_boost_stars(session, server, c),
                    rules.BOOST_CHALLENGERS * boost_balance.stars(session, server, day),
                )

    def test_the_entire_servers_challengers(self) -> None:
        with self.session_factory() as session:
            seats = {s: self.seat(session, s).id for s in PLAYERS}
            # As if it were the next season's: not counted.
            session.scalars(
                select(Character)
                .where(
                    Character.artist_seat_id == seats[PLAYERS[1]],
                    Character.assignment_id.is_(None),
                )
                .limit(1)
            ).one().day = 13
            session.commit()
            # Fought on days 1 to 14: drawn on days -1 to 12.
            drawn = session.execute(
                select(Character.id, Character.artist_seat_id, Character.day).where(
                    Character.assignment_id.is_(None), Character.day <= 12
                )
            ).all()
        day_of = {str(id): day for id, _, day in drawn}
        for subject in PLAYERS:
            recap = self.recap(1, subject).json()
            others = recap["others"]
            self.assertTrue(others)
            self.assertEqual(
                Counter(others),
                Counter(str(id) for id, artist, _ in drawn if artist != seats[subject]),
            )
            self.assertEqual(
                [day_of[id] for id in others], sorted(day_of[id] for id in others)
            )
            mine = [c["id"] for c in recap["you"]["drawings"]]
            self.assertEqual({*mine, *others}, set(day_of), "everyone's together")

    def test_your_best_win_and_your_nemesis(self) -> None:
        you = self.recap(1).json()["you"]
        with self.session_factory() as session:
            seat = self.seat(session)
            fights = list(
                session.scalars(
                    select(Fight)
                    .where(
                        Fight.owner_seat_id == seat.id,
                        Fight.day <= 14,
                        Fight.challenger_stars.is_not(None),
                    )
                    .options(selectinload(Fight.fighters))
                )
            )

        def total(f: Fight) -> int:
            return f.challenger_stars + f.challenger_extra_stars

        for key, won in (("best_win", True), ("nemesis", False)):
            mine = [f for f in fights if f.fighters_win is won]
            if not mine:
                self.assertIsNone(you[key], key)
                continue
            strongest = max(total(f) for f in mine)
            fight = you[key]
            self.assertEqual(fight["stars"], strongest, key)
            match = next(
                f
                for f in sorted(mine, key=lambda f: (f.day, f.one_more))
                if total(f) == strongest
            )
            self.assertEqual(fight["character"]["id"], str(match.challenger_id), key)
            extra = sum(f.extra_stars for f in match.fighters)
            self.assertEqual(
                (fight["day"], fight["your_stars"], fight["your_extra_stars"]),
                (match.day, match.fighter_stars + extra, extra),
                key,
            )
            self.assertEqual(fight["surrendered"], match.surrendered, key)
        self.assertIsNotNone(you["best_win"] or you["nemesis"])

    def test_a_given_up_fight_and_win_rate_extra_stars_count(self) -> None:
        with self.session_factory() as session:
            seat = self.seat(session)
            fights = list(
                session.scalars(
                    select(Fight)
                    .where(
                        Fight.owner_seat_id == seat.id,
                        Fight.day <= 14,
                        Fight.challenger_stars.is_not(None),
                    )
                    .options(selectinload(Fight.fighters))
                    .order_by(Fight.day, Fight.one_more)
                )
            )
            strongest = max(
                f.challenger_stars + f.challenger_extra_stars for f in fights
            )
            # A win at even stars, thanks to a fighter's win rate extra star.
            won, given_up = fights[0], fights[1]
            won.fighters_win, won.surrendered = True, False
            won.challenger_stars, won.challenger_extra_stars = strongest + 1, 1
            won.fighter_stars = strongest + 1
            for i, fighter in enumerate(won.fighters):
                fighter.extra_stars = 2 if i == 0 else 0
            # Given up against the strongest challenger of all.
            given_up.fighters_win, given_up.surrendered = False, True
            given_up.challenger_stars, given_up.challenger_extra_stars = (
                strongest + 5,
                0,
            )
            given_up.fighter_stars = 0
            session.commit()
            won_id, given_up_id = won.challenger_id, given_up.challenger_id
        you = self.recap(1).json()["you"]
        best = you["best_win"]
        self.assertEqual(best["character"]["id"], str(won_id))
        self.assertEqual(
            (best["your_stars"], best["your_extra_stars"]), (strongest + 3, 2)
        )
        self.assertEqual((best["stars"], best["extra_stars"]), (strongest + 2, 1))
        self.assertFalse(best["surrendered"])
        nemesis = you["nemesis"]
        self.assertEqual(nemesis["character"]["id"], str(given_up_id))
        self.assertEqual((nemesis["stars"], nemesis["your_stars"]), (strongest + 5, 0))
        self.assertTrue(nemesis["surrendered"], "given up, it counts")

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
