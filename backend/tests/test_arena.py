from types import SimpleNamespace
from unittest.mock import patch

from sqlalchemy import event, func, select

from app import arena, finale, randomness, rules
from app.models import (
    ArenaResult,
    ArenaVote,
    Character,
    Server,
    ServerSeat,
    StarGrant,
)
from tests.helpers import SeededTestCase, bearer, make_token
from tests.test_admin import SERVER_ADMIN
from tests.test_fights import ADMIN, PLAYERS, ROBIN, SAM, LaunchedOnTestCase
from tests.test_finale import FinaleTestCase


class ArenaTestCase(FinaleTestCase):
    """A test session launched on a Monday: everyone draws a challenger on
    days 2 to 5, so week 0 has 12 challengers, all fought that week."""

    def setUp(self) -> None:
        super().setUp()
        self.play_once(self._to_day_five)

    def _to_day_five(self) -> None:
        # Day 4, from `FinaleTestCase`: days 2 and 3 are drawn.
        self.draw_challengers()
        self.next_day()
        self.draw_challengers()

    def arena(self, subject: str = ADMIN):
        response = self.get(f"/servers/{self.code}/arena", subject)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def vote(self, matchup, winner: int | None = 0, subject: str = ADMIN):
        return self.client.post(
            f"/servers/{self.code}/arena/votes",
            json={
                "challenger_ids": [c["id"] for c in matchup],
                "winner_id": None if winner is None else matchup[winner]["id"],
            },
            headers=bearer(make_token(subject)),
        )

    def arena_ranking(self, subject: str = ADMIN):
        response = self.get(f"/servers/{self.code}/arena/ranking", subject)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def stars(self, subject: str = ADMIN) -> int:
        return self.get(f"/servers/{self.code}/gacha", subject).json()["stars"]

    def position(self, subject: str) -> int:
        return PLAYERS.index(subject)

    def vote_all_week(self, prefer: str | None = None) -> None:
        """Everyone votes every day until the Arena's last day, for the
        challenger `prefer` if it's in the matchup, else the first one."""
        while True:
            for subject in PLAYERS:
                while (state := self.arena(subject))["matchup"]:
                    matchup = state["matchup"]
                    ids = [c["id"] for c in matchup]
                    winner = ids.index(prefer) if prefer in ids else 0
                    self.assertEqual(
                        self.vote(matchup, winner, subject).status_code, 200
                    )
            if self.today()["day"] >= 14:
                return
            self.next_day()

    def to_the_first_world(self) -> None:
        """Day 15: the first week's Arena is decided, its world opens."""
        self.play_once(self._play_to_the_first_world)

    def _play_to_the_first_world(self) -> None:
        self.pull_launch_bonus()
        self.go_to_day(8)
        self.vote_all_week()
        self.next_day()


class ArenaTests(ArenaTestCase):
    """The Arena, see `app/arena.py`."""

    def test_the_arena_opens_in_the_second_week_with_last_weeks_challengers(
        self,
    ) -> None:
        self.go_to_day(7)
        self.assertIsNone(self.today()["arena"], "not in the first week")
        closed = self.arena()
        self.assertEqual((closed["status"], closed["matchup"]), (None, None))

        self.next_day()
        heroes = {h["character"]["id"] for h in self.today()["weekly_heroes"]}
        self.assertEqual(len(heroes), rules.FINALE_MAX_HEROES)
        status = self.today()["arena"]
        self.assertEqual((status["week"], status["ends_on"]), (7, 14))
        self.assertEqual(status["challengers"], 12 - 1, "all but the weekly hero")
        self.assertEqual((status["votes_today"], status["pack"]), (0, rules.ARENA_PACK))
        state = self.arena()
        matchup = state["matchup"]
        self.assertEqual(len(matchup), 2)
        self.assertFalse({c["id"] for c in matchup} & heroes)
        self.assertNotIn(
            self.position(ADMIN),
            [c["artist_position"] for c in matchup],
            "never your own drawings",
        )
        self.assertEqual(self.arena(), state, "the same matchup until you vote")

    def test_server_admins_reveal_the_open_arena_ranked_by_its_votes(self) -> None:
        admin = bearer(make_token(ADMIN, permissions=["read:api", "manage:servers"]))
        path = f"/servers/{self.code}/arena/ranking?reveal=true"
        self.assertIsNone(self.client.get(path, headers=admin).json(), "no Arena yet")
        self.go_to_day(8)
        refused = self.get(path)
        self.assertEqual(refused.status_code, 403, "only for server admins")
        self.assertIsNone(self.arena_ranking(), "none decided yet")
        matchup = self.arena()["matchup"]
        self.assertEqual(self.vote(matchup, 1).status_code, 200)

        response = self.client.get(path, headers=admin)
        self.assertEqual(response.status_code, 200, response.text)
        revealed = response.json()
        self.assertEqual((revealed["week"], revealed["ends_on"]), (7, 14))
        ranked = revealed["challengers"]
        self.assertEqual(len(ranked), 11, "all but the weekly hero")
        self.assertTrue(all(r["hero_rarity"] is None for r in ranked))
        self.assertEqual(ranked[0]["character"]["id"], matchup[1]["id"], "it won")
        self.assertEqual((ranked[0]["score"], ranked[0]["matchups"]), (1, 1))
        # Who wrote each one's prompt, as the week ranking says.
        week = {c["character"]["id"]: c for c in self.ranking()["challengers"]}
        for r in ranked:
            written = week[r["character"]["id"]]
            self.assertEqual(
                (r["prompt_author_position"], r["default_prompt"]),
                (written["prompt_author_position"], written["default_prompt"]),
            )
        self.assertTrue(
            any(r["prompt_author_position"] is not None for r in ranked),
            "drawn from prompts",
        )

    def my_arena_ranking(self, subject: str = ADMIN, this_week: bool = False):
        path = f"/servers/{self.code}/arena/ranking?mine=true"
        response = self.get(path + ("&this_week=true" if this_week else ""), subject)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def test_your_own_ranking_of_the_open_arena_comes_from_your_votes(self) -> None:
        self.go_to_day(8)
        refused = self.get(f"/servers/{self.code}/arena/ranking?this_week=true")
        self.assertEqual(refused.status_code, 403, "everyone's stays secret")
        self.assertIsNone(self.my_arena_ranking(), "none decided yet")
        before = self.my_arena_ranking(this_week=True)
        self.assertEqual((before["mine"], before["week"]), (True, 7))
        self.assertEqual(before["min_matchups"], 1)
        mine = self.position(ADMIN)
        drawn = sum(
            1
            for c in self.ranking()["challengers"]
            if c["character"]["artist_position"] == mine and not c["hero_rarity"]
        )
        self.assertGreater(drawn, 0)
        self.assertEqual(
            len(before["challengers"]), 11 - drawn, "your own drawings left out"
        )
        self.assertNotIn(
            mine, [r["character"]["artist_position"] for r in before["challengers"]]
        )
        self.assertFalse(any(r["qualified"] for r in before["challengers"]))

        matchup = self.arena()["matchup"]
        self.assertEqual(self.vote(matchup, 1).status_code, 200)
        # Someone else's votes don't count in yours.
        theirs = self.arena(SAM)["matchup"]
        self.assertEqual(self.vote(theirs, 0, SAM).status_code, 200)
        ranked = self.my_arena_ranking(this_week=True)["challengers"]
        self.assertEqual(
            [
                (r["character"]["id"], r["place"], r["score"], r["matchups"])
                for r in ranked[:2]
            ],
            [(matchup[1]["id"], 1, 1, 1), (matchup[0]["id"], 2, 0, 1)],
        )
        self.assertEqual(
            [r["qualified"] for r in ranked],
            [True, True] + [False] * (len(ranked) - 2),
            "every challenger you voted on is ranked",
        )
        self.assertTrue(
            all(r["everyone"] is None and r["mine"] is None for r in ranked),
            "everyone's stays secret",
        )

        # Server admins see everyone's standings with theirs.
        admin = bearer(make_token(ADMIN, permissions=["read:api", "manage:servers"]))
        path = f"/servers/{self.code}/arena/ranking?mine=true&this_week=true"
        revealed = self.client.get(path + "&reveal=true", headers=admin).json()
        self.assertTrue(all(r["everyone"] for r in revealed["challengers"]))
        everyone = self.client.get(
            f"/servers/{self.code}/arena/ranking?reveal=true", headers=admin
        ).json()
        self.assertEqual(
            {
                r["character"]["id"]: r["mine"]["place"]
                for r in everyone["challengers"]
                if r["mine"]
            },
            {r["character"]["id"]: r["place"] for r in revealed["challengers"]},
        )

    def test_a_decided_arena_compares_your_ranking_with_everyones(self) -> None:
        self.go_to_day(8)
        self.vote_all_week()
        self.next_day()
        everyone = self.arena_ranking()
        mine = self.my_arena_ranking()
        self.assertEqual((mine["mine"], mine["week"]), (True, 7))
        self.assertFalse(everyone["mine"])
        places = {r["character"]["id"]: r for r in everyone["challengers"]}
        position = self.position(ADMIN)
        for r in mine["challengers"]:
            server = places[r["character"]["id"]]
            self.assertEqual(r["everyone"]["place"], server["place"])
            self.assertEqual(r["everyone"]["matchups"], server["matchups"])
            self.assertEqual(r["hero_rarity"], server["hero_rarity"])
            self.assertEqual(server["mine"]["place"], r["place"])
            self.assertEqual(server["mine"]["score"], r["score"])
            self.assertFalse(server["own"])
        self.assertTrue(all(r["qualified"] for r in mine["challengers"]))
        drawn = [
            r
            for r in everyone["challengers"]
            if r["character"]["artist_position"] == position
        ]
        self.assertTrue(drawn)
        self.assertTrue(all(r["own"] and r["mine"] is None for r in drawn))
        self.assertEqual(
            len(mine["challengers"]) + len(drawn), len(everyone["challengers"])
        )

    def test_votes_earn_the_pack_stars_once_and_stop_at_the_cap(self) -> None:
        self.go_to_day(8)
        before = self.stars()
        # 11 challengers, 4 of them Alex's: 21 pairs to vote on in 7 days,
        # so today's cap is the pack.
        self.assertEqual(self.arena()["status"]["cap"], 10)
        seen = set()
        for n in range(1, 11):
            matchup = self.arena()["matchup"]
            pair = frozenset(c["id"] for c in matchup)
            self.assertNotIn(pair, seen, "each pair once")
            seen.add(pair)
            response = self.vote(matchup, None if n == 1 else 0)
            self.assertEqual(response.status_code, 200, response.text)
            status = response.json()["status"]
            self.assertEqual(status["votes_today"], n)
            self.assertEqual(status["rewarded"], n == 10)
            self.assertEqual(
                self.stars(), before + (rules.ARENA_PACK_STARS if n == 10 else 0)
            )
        state = self.arena()
        self.assertIsNone(state["matchup"], "that's all for today")
        self.assertEqual(state["stars"], before + rules.ARENA_PACK_STARS)
        [a, b] = next(iter(seen))
        response = self.client.post(
            f"/servers/{self.code}/arena/votes",
            json={"challenger_ids": [a, b], "winner_id": a},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 409)

        # Tomorrow: 11 pairs left over 6 days, a pack of them today.
        self.next_day()
        status = self.arena()["status"]
        self.assertEqual(
            (status["cap"], status["pack"], status["votes_today"]), (10, 10, 0)
        )

    def test_the_next_matchup_comes_along_to_show_below(self) -> None:
        self.go_to_day(8)
        state = self.arena()
        current = {c["id"] for c in state["matchup"]}
        upcoming = state["next_matchup"]
        self.assertEqual(len(upcoming), 2)
        self.assertNotEqual({c["id"] for c in upcoming}, current, "another pair")
        self.assertNotIn(self.position(ADMIN), [c["artist_position"] for c in upcoming])
        self.assertEqual(self.vote(state["matchup"]).status_code, 200)
        # The app shows the one it had below next, and votes on it.
        response = self.vote(upcoming, None)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["status"]["votes_today"], 2)

    def test_no_next_matchup_below_the_days_last(self) -> None:
        self.go_to_day(8)
        for _ in range(9):
            self.vote(self.arena()["matchup"])
        state = self.arena()
        self.assertEqual(state["status"]["cap"] - state["status"]["votes_today"], 1)
        self.assertIsNotNone(state["matchup"])
        self.assertIsNone(state["next_matchup"])

    def test_votes_must_be_on_the_arena_and_not_your_own(self) -> None:
        self.go_to_day(8)
        matchup = self.arena()["matchup"]
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            entries = arena.challengers(session, server, 7)
            own = self.first(
                (
                    str(c.id)
                    for c in entries
                    if c.artist.position == self.position(ADMIN)
                ),
                "Arena challenger by Alex",
            )
            other = self.first(
                (
                    str(c.id)
                    for c in entries
                    if c.artist.position != self.position(ADMIN)
                ),
                "Arena challenger by someone else",
            )
        hero = self.today()["weekly_heroes"][0]["character"]["id"]
        for ids, winner in (
            ([own, other], other),
            ([hero, other], other),
            ([other, other], other),
            ([c["id"] for c in matchup], str(randomness.new_id())),
        ):
            response = self.client.post(
                f"/servers/{self.code}/arena/votes",
                json={"challenger_ids": ids, "winner_id": winner},
                headers=bearer(make_token(ADMIN)),
            )
            self.assertEqual(response.status_code, 409, (ids, response.text))
        self.assertEqual(self.vote(matchup).status_code, 200)
        self.assertEqual(self.vote(matchup).status_code, 409, "once per pair")

    def test_matchups_spread_the_votes(self) -> None:
        self.go_to_day(8)
        # Sam and Robin each vote 4 times: every challenger they can vote on
        # gets votes before any gets many.
        for subject in (SAM, ROBIN):
            for _ in range(4):
                self.assertEqual(
                    self.vote(self.arena(subject)["matchup"], 0, subject).status_code,
                    200,
                )
        with self.session_factory() as session:
            votes = session.scalars(select(ArenaVote)).all()
        counts = {}
        for v in votes:
            for c in (v.first_id, v.second_id):
                counts[c] = counts.get(c, 0) + 1
        self.assertEqual(len(counts), 11, "every challenger met one already")
        # Nobody votes on their own drawings, so it can't always be even.
        self.assertLessEqual(max(counts.values()) - min(counts.values()), 2)

    def test_the_top_three_become_arena_winners_for_the_arena_banner(self) -> None:
        self.go_to_day(8)
        heroes = {h["character"]["id"] for h in self.today()["weekly_heroes"]}
        favourite = next(
            c["id"] for c in (self.arena(s)["matchup"] for s in PLAYERS) for c in c
        )
        self.assertEqual(self.today()["arena_heroes"], [])
        closed = self.client.post(
            f"/servers/{self.code}/pulls",
            json={"count": 1, "banner": "arena"},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(closed.status_code, 409)
        self.assertIn("Arena", closed.json()["detail"])
        self.assertIsNone(self.arena_ranking(), "secret until it's decided")

        self.vote_all_week(prefer=favourite)
        self.assertEqual(self.today()["day"], 14)
        self.assertEqual(self.today()["arena_heroes"], [], "voting ends on Sunday")

        self.next_day()
        winners = self.today()["arena_heroes"]
        self.assertEqual(
            [(w["place"], w["character"]["rarity"], w["week"]) for w in winners],
            [(1, "legend", 7), (2, "hero", 7), (3, "adventurer", 7)],
        )
        self.assertEqual(winners[0]["character"]["id"], favourite)
        self.assertFalse({w["character"]["id"] for w in winners} & heroes)
        pool = {
            c["id"]: c["rarity"] for c in self.get(f"/servers/{self.code}/pool").json()
        }
        self.assertEqual(
            [pool.get(w["character"]["id"]) for w in winners],
            ["legend", "hero", "adventurer"],
        )
        gacha = self.get(f"/servers/{self.code}/gacha").json()
        self.assertEqual(
            set(gacha["arena_rate_up"]), {w["character"]["id"] for w in winners}
        )
        ranking = self.arena_ranking()
        self.assertEqual((ranking["week"], ranking["ends_on"]), (7, 14))
        self.assertEqual(len(ranking["challengers"]), 11)
        self.assertEqual(
            [(r["place"], r["hero_rarity"]) for r in ranking["challengers"][:4]],
            [(1, "legend"), (2, "hero"), (3, "adventurer"), (4, None)],
        )
        top = ranking["challengers"][0]
        self.assertEqual(top["score"], top["matchups"], "won every matchup")
        for r in ranking["challengers"]:
            self.assertGreaterEqual(r["opponents"], 0)
            self.assertLessEqual(r["opponents"], 1)
        # Nobody drew in week 1, so it has no Arena.
        self.assertIsNone(self.today()["arena"])

        self.pull_launch_bonus_on_arena()

    def pull_launch_bonus_on_arena(self) -> None:
        response = self.client.post(
            f"/servers/{self.code}/pulls",
            json={"count": 10, "banner": "arena"},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(len(response.json()["outcomes"]), 10)

    def test_an_arena_without_challengers_crowns_nobody(self) -> None:
        # Nobody draws in week 1, so week 1's Arena is empty.
        self.go_to_day(22)
        self.assertEqual(self.today()["arena_heroes"], [])
        self.assertEqual(self.arena_ranking()["challengers"], [])
        self.assertEqual(self.arena_ranking()["week"], 14)

    def test_without_enough_votes_nobody_is_crowned_and_the_banner_stays_closed(
        self,
    ) -> None:
        # Only two votes all week: nobody reaches the matchups it takes.
        self.go_to_day(8)
        self.vote(self.arena()["matchup"])
        self.vote(self.arena(SAM)["matchup"], 0, SAM)
        self.go_to_day(15)
        self.assertEqual(self.today()["arena_heroes"], [])
        ranking = self.arena_ranking()
        self.assertEqual(ranking["min_matchups"], rules.ARENA_MIN_MATCHUPS)
        self.assertEqual(len(ranking["challengers"]), 11)
        self.assertFalse(any(r["qualified"] for r in ranking["challengers"]))
        self.assertFalse(any(r["hero_rarity"] for r in ranking["challengers"]))
        gacha = self.get(f"/servers/{self.code}/gacha").json()
        self.assertEqual(gacha["arena_rate_up"], [])
        closed = self.client.post(
            f"/servers/{self.code}/pulls",
            json={"count": 1, "banner": "arena"},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(closed.status_code, 409, "the Arena banner stays closed")

    def test_only_challengers_with_enough_matchups_are_crowned(self) -> None:
        self.go_to_day(8)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            first, second, third = arena.challengers(session, server, 7)[:3]
            seats = session.scalars(
                select(ServerSeat.id).where(ServerSeat.server_id == server.id)
            ).all()

            def votes(a, b, winner, voters):
                for voter in voters:
                    x, y = arena._pair(a.id, b.id)
                    session.add(
                        ArenaVote(
                            server_id=server.id,
                            voter_seat_id=voter,
                            week=7,
                            day=8,
                            first_id=x,
                            second_id=y,
                            winner_id=winner.id,
                        )
                    )

            # The first two meet three times and the third twice each: 5
            # matchups for the first two, 4 for the third, though it won all
            # of its own and has the best rating.
            votes(first, second, first, seats[:3])
            votes(third, first, third, seats[:2])
            votes(third, second, third, seats[:2])
            session.commit()
            ids = (str(first.id), str(second.id), str(third.id))
        self.go_to_day(15)
        winners = self.today()["arena_heroes"]
        self.assertEqual(
            [
                (w["character"]["id"], w["place"], w["character"]["rarity"])
                for w in winners
            ],
            [(ids[0], 1, "legend"), (ids[1], 2, "hero")],
            "as many as took part in enough matchups",
        )
        ranking = {r["character"]["id"]: r for r in self.arena_ranking()["challengers"]}
        self.assertEqual(
            [(ranking[i]["matchups"], ranking[i]["qualified"]) for i in ids],
            [(5, True), (5, True), (4, False)],
        )
        third_entry = ranking[ids[2]]
        self.assertGreater(third_entry["rating"], ranking[ids[0]]["rating"])
        self.assertIsNone(third_entry["hero_rarity"])

    def count_queries(self, call) -> int:
        """How many statements `call` sends to the database."""
        statements = []

        def count(*_) -> None:
            statements.append(1)

        event.listen(self.engine, "before_cursor_execute", count)
        try:
            call()
        finally:
            event.remove(self.engine, "before_cursor_execute", count)
        return len(statements)

    def test_matchups_and_votes_take_a_few_queries_whatever_the_arena(
        self,
    ) -> None:
        # Each is a round trip to the database: they must not grow with the
        # Arena's challengers (#315). Loading the player, the server and
        # settling the finales count too.
        self.go_to_day(8)
        self.assertLessEqual(self.count_queries(self.arena), 11)
        matchup = self.arena()["matchup"]
        self.assertLessEqual(self.count_queries(lambda: self.vote(matchup)), 12)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            self.assertLessEqual(
                self.count_queries(lambda: finale.ranking(session, server, 7)),
                5,
                "the challengers, their fights and their boosts",
            )

    def test_votes_and_today_never_load_everyones_votes(self) -> None:
        # Each vote used to load every vote of the week, and so did every
        # `/today`: most of the database's egress (#609).
        self.go_to_day(8)
        loaded: list[ArenaVote] = []

        def count(vote, _context) -> None:
            loaded.append(vote)

        rows: list[int] = []

        def rows_of(call) -> int:
            """How many rows of votes `call` reads, counted or not."""
            rows.clear()
            call()
            return sum(rows)

        def executed(conn, cursor, statement, *args) -> None:
            if "arena_vote" in statement and statement.startswith("SELECT"):
                # SQLite doesn't say how many rows there are: ask again.
                again = conn.connection.cursor()
                again.execute(statement, args[0])
                rows.append(len(again.fetchall()))

        event.listen(ArenaVote, "load", count)
        event.listen(self.engine, "after_cursor_execute", executed)
        try:
            before = rows_of(self.today)
            for subject in (SAM, ROBIN):
                while matchup := self.arena(subject)["matchup"]:
                    self.assertEqual(self.vote(matchup, 0, subject).status_code, 200)
            self.assertEqual(rows_of(self.today), before, "others' votes: no rows")
            matchup = self.arena()["matchup"]
            self.assertEqual(self.vote(matchup).status_code, 200)
            self.assertEqual(rows_of(self.today), before + 1, "a count per day")
        finally:
            event.remove(ArenaVote, "load", count)
            event.remove(self.engine, "after_cursor_execute", executed)
        self.assertEqual(loaded, [])


class ArenaUnitTests(ArenaTestCase):
    def test_the_database_tallies_votes_like_counting_them(self) -> None:
        self.go_to_day(8)
        for subject in PLAYERS:
            for winner in (0, 1, None, 0, 1, None):
                matchup = self.arena(subject)["matchup"]
                self.assertEqual(self.vote(matchup, winner, subject).status_code, 200)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            votes = arena.votes_of(session, server, 7)
            counted = arena.Tally.of(arena.challengers(session, server, 7), votes)
            tally = arena.tally(session, server, 7)
            self.assertEqual(tally, counted)
            self.assertEqual(tally.votes, 6 * len(PLAYERS))
            seat = next(s for s in server.seats if s.position == self.position(SAM))
            self.assertEqual(
                arena._voted_pairs(session, seat, 7),
                {(v.first_id, v.second_id): 8 for v in arena._mine(votes, seat)},
            )
            self.assertEqual(arena._votes_by_day(session, seat, 7), {8: 6})
            self.assertEqual(arena.tally(session, server, 14).votes, 0, "its week's")

    def test_the_pack_reward_is_granted_once(self) -> None:
        self.go_to_day(8)
        for _ in range(10):
            self.vote(self.arena()["matchup"])
        with self.session_factory() as session:
            grants = session.scalars(
                select(StarGrant)
                .join(ServerSeat, ServerSeat.id == StarGrant.seat_id)
                .where(StarGrant.reason == "arena-pack:8")
            ).all()
        self.assertEqual([g.stars for g in grants], [rules.ARENA_PACK_STARS])

    def test_challengers_come_in_the_order_of_their_weeks_ranking(self) -> None:
        self.go_to_day(8)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            ranked = [r.challenger.id for r in arena.finale.ranking(session, server, 7)]
            entries = [c.id for c in arena.challengers(session, server, 7)]
            self.assertEqual(entries, ranked[rules.FINALE_MAX_HEROES :])
            self.assertTrue(
                all(
                    session.get(Character, c).rarity == rules.CHALLENGER
                    for c in entries
                ),
                "not crowned (yet)",
            )


class StandingsTests(SeededTestCase):
    """`arena.standings` without a database."""

    def test_a_voter_weighs_the_cap_at_most_in_the_ratings(self) -> None:
        a, b = (SimpleNamespace(id=randomness.new_id()) for _ in range(2))
        grinder, voter = randomness.new_id(), randomness.new_id()
        cap = rules.ARENA_VOTER_WEIGHT_CAP

        def votes(seat, winner, count):
            return [
                SimpleNamespace(
                    voter_seat_id=seat,
                    first_id=a.id,
                    second_id=b.id,
                    winner_id=winner.id,
                )
                for _ in range(count)
            ]

        # 10 times as many votes for b as for a, but each voter weighs the cap.
        ranked = arena.standings(
            [a, b], votes(grinder, b, cap * 10) + votes(voter, a, cap)
        )
        ratings = {s.challenger.id: s.rating for s in ranked}
        self.assertAlmostEqual(ratings[a.id], ratings[b.id], places=6)
        # The record counts every vote.
        scores = {s.challenger.id: (s.score, s.matchups) for s in ranked}
        self.assertEqual(scores[b.id], (cap * 10, cap * 11))
        # Below the cap, every vote weighs one.
        ranked = arena.standings([a, b], votes(grinder, b, 2) + votes(voter, a, 1))
        self.assertEqual(ranked[0].challenger, b)


class StoredResultTests(ArenaTestCase):
    """A decided Arena's rankings are stored (`ArenaResult`)."""

    def setUp(self) -> None:
        super().setUp()
        self.go_to_day(8)
        self.play_once(self._vote)

    def _vote(self) -> None:
        for subject in PLAYERS:
            for winner in (0, 1, None, 0):
                self.vote(self.arena(subject)["matchup"], winner, subject)

    def rankings(self) -> list[dict]:
        return [
            self.get(f"/servers/{self.code}/arena/ranking{query}", subject).json()
            for subject in PLAYERS
            for query in ("", "?mine=true")
        ]

    def stored(self) -> int:
        with self.session_factory() as session:
            return session.scalar(select(func.count()).select_from(ArenaResult))

    def rankings_stored(self) -> set:
        """Whose rankings are stored, None for everyone's."""
        with self.session_factory() as session:
            return set(session.scalars(select(ArenaResult.seat_id)))

    def votes_loaded(self, call) -> int:
        loaded: list[ArenaVote] = []

        def count(vote, _context) -> None:
            loaded.append(vote)

        event.listen(ArenaVote, "load", count)
        try:
            call()
        finally:
            event.remove(ArenaVote, "load", count)
        return len(loaded)

    def recalculate(self) -> None:
        response = self.client.post(
            f"/manage/servers/{self.code}/recalculate",
            headers=bearer(make_token(ADMIN, permissions=SERVER_ADMIN)),
        )
        self.assertEqual(response.status_code, 200, response.text)

    def test_a_decided_arenas_votes_are_loaded_once(self) -> None:
        # The album loaded every vote of every decided Arena each time (#628).
        self.go_to_day(15)
        self.assertEqual(self.stored(), 0)
        self.assertEqual(self.votes_loaded(self.arena_ranking), 4 * len(PLAYERS))
        with self.session_factory() as session:
            seats = set(session.scalars(select(ServerSeat.id)))
        self.assertEqual(self.rankings_stored(), {None, *seats})
        self.assertEqual(self.votes_loaded(self.rankings), 0)

    def test_the_stored_rankings_are_the_computed_ones(self) -> None:
        self.go_to_day(15)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            entries = arena.challengers(session, server, 7)
            votes = arena.votes_of(session, server, 7)
            seat = server.seats[1]
            computed = (
                arena.ranking(session, server, 7),
                arena.personal_standings(entries, votes, seat),
            )
            arena.results(session, server, seat, [7])
            session.commit()
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            read = arena.decided_rankings(session, server, server.seats[1], 7)
        for stored, expected in zip(read, computed, strict=True):
            self.assertEqual(
                [(s.challenger.id, s.qualified) for s in stored],
                [(s.challenger.id, s.qualified) for s in expected],
            )
            for a, b in zip(stored, expected, strict=True):
                self.assertEqual(
                    (a.rating, a.score, a.matchups, a.opponents),
                    (b.rating, b.score, b.matchups, b.opponents),
                )

    def test_the_open_arenas_ranking_is_never_stored(self) -> None:
        path = f"/servers/{self.code}/arena/ranking?mine=true&this_week=true"
        self.assertEqual(self.get(path).status_code, 200)
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            arena.results(session, server, server.seats[0], [7])
            session.commit()
        self.assertEqual(self.stored(), 0)

    def test_the_admin_clears_the_stored_rankings_by_recalculating(self) -> None:
        self.go_to_day(15)
        before = self.rankings()
        self.recalculate()
        self.assertEqual(self.stored(), 0)
        self.assertEqual(self.rankings(), before)
        self.assertGreater(self.stored(), 0)


class WeekWithoutArenaTests(LaunchedOnTestCase):
    """A week that leaves fewer than two challengers has no Arena."""

    def arena(self, subject: str = ADMIN) -> dict:
        response = self.get(f"/servers/{self.code}/arena", subject)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def assert_no_arena(self) -> None:
        self.assertIsNone(self.today()["arena"])
        state = self.arena()
        self.assertEqual((state["status"], state["matchup"]), (None, None))
        for query in ("mine=true&this_week=true", "reveal=true"):
            response = self.client.get(
                f"/servers/{self.code}/arena/ranking?{query}",
                headers=bearer(make_token(ADMIN, permissions=SERVER_ADMIN)),
            )
            self.assertEqual(response.status_code, 200, response.text)
            self.assertIsNone(response.json(), query)

    def test_none_after_a_first_week_without_fights(self) -> None:
        # Launched on a Friday: week 0 ends on day 3, before any fight.
        self.launched(9, 3)
        self.assertIsNone(self.today()["arena"])
        self.next_day()
        self.assert_no_arena()
        # Day 2's challengers were fought today, on Monday, so the next
        # Arena opens as usual.
        self._play_to(11)
        status = self.today()["arena"]
        self.assertEqual((status["week"], status["challengers"]), (10, 2))
        self.assertIsNotNone(self.arena()["status"])

    def test_open_with_two_and_closed_with_one(self) -> None:
        # Launched on a Thursday: week 0 has day 2's 3 challengers, fought
        # on day 4, one of them crowned the weekly hero.
        self.launched(8, 5)
        states = [self.arena(subject) for subject in PLAYERS]
        for state in states:
            self.assertEqual(state["status"]["challengers"], 2)
        # Only the weekly hero's artist drew neither.
        open_for = [s for s in states if s["matchup"]]
        self.assertEqual(len(open_for), 1)
        self.assertEqual(sorted(s["status"]["cap"] for s in states), [0, 0, 1])
        ids = [c["id"] for c in open_for[0]["matchup"]]
        with patch.object(arena, "MIN_CHALLENGERS", 3):
            self.assert_no_arena()
            subject = PLAYERS[states.index(open_for[0])]
            response = self.client.post(
                f"/servers/{self.code}/arena/votes",
                json={"challenger_ids": ids, "winner_id": None},
                headers=bearer(make_token(subject)),
            )
            self.assertEqual(response.status_code, 409)
            self.assertIn("isn't open", response.json()["detail"])

        # Nobody drew in week 1.
        self._play_to(12)
        self.assert_no_arena()
