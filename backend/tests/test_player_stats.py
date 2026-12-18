from unittest.mock import patch

from sqlalchemy import event, select

from app import days, player_stats, randomness, rules
from app.models import BusyStreakDay, Character, Fight, Server, ServerSeat, Trophy
from tests.helpers import bearer, make_token
from tests.test_admin import SERVER_ADMIN
from tests.test_drawing_uploads import SKETCH
from tests.test_fights import ADMIN, PLAYERS
from tests.test_finale import FinaleTestCase
from tests.test_speed import SpeedTestCase


class PlayerStatsTestCase(FinaleTestCase):
    """Day 1 is a Monday; on day 4, everyone drew a challenger on days 2 and
    3, and day 2's are fought. Nobody wrote a title yet."""

    def stats(self, period: str | None = None, subject: str = ADMIN):
        query = "" if period is None else f"?period={period}"
        response = self.get(f"/servers/{self.code}/player-stats{query}", subject)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    @staticmethod
    def stat(stats: dict, key: str) -> list[tuple[int, int | None, int | None]]:
        """A stat's ranking: (position, value, place) per player."""
        entry = next(s for s in stats["stats"] if s["key"] == key)
        return [
            (p["player_position"], p["value"], p["place"]) for p in entry["players"]
        ]

    @staticmethod
    def trophies(stats: dict, key: str) -> dict[int, int]:
        entry = next(s for s in stats["stats"] if s["key"] == key)
        return {p["player_position"]: p["trophies"] for p in entry["players"]}

    def gifts(self, subject: str = ADMIN) -> list[dict]:
        return self.get(f"/servers/{self.code}/gifts", subject).json()

    def do_all(self, subject: str = ADMIN) -> None:
        """Every daily step `subject` can do today."""
        headers = bearer(make_token(subject))
        position = PLAYERS.index(subject)
        today = self.today(subject)
        if today["prompt"] is not None:
            written = self.post(
                "today/prompt",
                subject,
                {"subject_position": (position + 1) % 3, "title": "Busy Bee"},
            )
            self.assertEqual(written.status_code, 200, written.text)
        if today["to_draw"] is not None:
            drawn = self.client.put(
                f"/servers/{self.code}/today/challenger",
                json={"sketch": SKETCH},
                headers=headers,
            )
            self.assertEqual(drawn.status_code, 200, drawn.text)
        if today["boost"] and today["boost"]["targets"]:
            target = today["boost"]["targets"][0]["challenger"]["id"]
            boosted = self.client.put(
                f"/servers/{self.code}/today/boosts",
                json={"boosts": [{"challenger_id": target, "stars": 3}]},
                headers=headers,
            )
            self.assertEqual(boosted.status_code, 200, boosted.text)
        if today["fight"] and today["fight"]["yours"] is None:
            resting = set(today["rest_days"])
            free = [
                c
                for c in self.can_fight(self.owned(subject), subject)
                if c not in resting
            ]
            if free:
                self.assertEqual(self.pick(free[:1], subject).status_code, 200)


class PlayerStatsTests(PlayerStatsTestCase):
    """The player stats of the week ranking and their trophies, see
    `app/player_stats.py`."""

    def test_every_category_ranks_every_player_and_boosts_are_secret(self) -> None:
        stats = self.stats()
        self.assertEqual(
            (stats["period"], stats["from_day"], stats["to_day"]), ("week", 1, 4)
        )
        self.assertEqual(stats["trophy_stars"], 3)
        self.assertEqual([s["key"] for s in stats["stats"]], list(player_stats.STATS))
        self.assertEqual(
            self.stat(stats, "most-wins"), [(0, 0, 1), (1, 0, 1), (2, 0, 1)]
        )
        boosted = next(s for s in stats["stats"] if s["key"] == "most-boosted")
        self.assertTrue(boosted["secret"], "it would tell how strong a drawing is")
        self.assertEqual(
            self.stat(stats, "most-boosted"),
            [(0, None, None), (1, None, None), (2, None, None)],
        )
        # Nobody wrote a title yet; today isn't over, so it doesn't break it.
        self.assertEqual(
            self.stat(stats, "busy-streak"), [(0, 0, 1), (1, 0, 1), (2, 0, 1)]
        )
        self.do_all()
        stats = self.stats()
        self.assertEqual(self.stat(stats, "busy-streak")[0], (0, 1, 1))
        self.assertEqual(self.stat(stats, "busy-streak")[1][1:], (0, 2))
        for subject in PLAYERS:
            self.assertEqual(self.stats(subject=subject), stats)

    def test_server_admins_reveal_the_secret_stats_of_this_week(self) -> None:
        refused = self.get(f"/servers/{self.code}/player-stats?reveal=true")
        self.assertEqual(refused.status_code, 403, "only for server admins")
        self.assertEqual(refused.json()["detail"], "Missing permission manage:servers")
        response = self.client.get(
            f"/servers/{self.code}/player-stats?reveal=true",
            headers=bearer(
                make_token(ADMIN, permissions=["read:api", "manage:servers"])
            ),
        )
        self.assertEqual(response.status_code, 200, response.text)
        revealed = response.json()
        for key in player_stats.SECRET:
            stat = next(s for s in revealed["stats"] if s["key"] == key)
            self.assertFalse(stat["secret"])
            self.assertTrue(all(v is not None for _, v, _ in self.stat(revealed, key)))
        # Day 2's challengers were fought this week with chance's 3 stars each.
        self.assertEqual(
            [v for _, v, _ in self.stat(revealed, "most-boosted")], [3, 3, 3]
        )
        # The others are the same as everyone sees them.
        hidden = self.stats()
        for key in set(player_stats.STATS) - player_stats.SECRET:
            self.assertEqual(self.stat(revealed, key), self.stat(hidden, key))

    def test_a_busy_streak_runs_across_weeks_and_wins_a_trophy(self) -> None:
        with self.without_rest():
            for _ in range(4, 8):
                self.do_all()
                self.next_day()
            # Day 8, a Monday: the week of days 1 to 7 is over.
            last = self.stats("last-week")
            self.assertEqual((last["from_day"], last["to_day"]), (1, 7))
            self.assertEqual(self.stat(last, "busy-streak")[0], (0, 4, 1))
            self.assertEqual(self.trophies(last, "busy-streak"), {0: 1, 1: 0, 2: 0})
            # Last week's boosts aren't secret anymore: the challengers it
            # counts were all fought by Sunday.
            boosted = next(s for s in last["stats"] if s["key"] == "most-boosted")
            self.assertFalse(boosted["secret"])
            self.assertTrue(
                all(v is not None for _, v, _ in self.stat(last, "most-boosted"))
            )

            mine = [
                g for g in self.gifts() if g["message"].startswith("Trophy: Addict")
            ]
            self.assertEqual(len(mine), 1)
            self.assertEqual((mine[0]["stars"], mine[0]["pulls"]), (3, 0))
            self.assertEqual(mine[0]["message"], "Trophy: Addict in week 1!")
            for subject in PLAYERS[1:]:
                self.assertFalse(
                    [g for g in self.gifts(subject) if "Addict" in g["message"]]
                )

            self.do_all()
            self.next_day()
            self.do_all()
            week = self.stats()
            self.assertEqual((week["from_day"], week["to_day"]), (8, 9))
            self.assertEqual(
                self.stat(week, "busy-streak")[0], (0, 6, 1), "days 4 to 9"
            )
        # Awarded only once.
        self.today()
        trophy_gifts = [
            g for g in self.gifts() if g["message"].startswith("Trophy: Addict")
        ]
        self.assertEqual(len(trophy_gifts), 1)
        with self.session_factory() as session:
            won = session.scalars(select(Trophy).where(Trophy.stat == "busy-streak"))
            self.assertEqual(len(won.all()), 1)

    def test_ties_share_the_trophy_and_nothing_for_zero(self) -> None:
        with self.without_rest():
            self.go_to_day(8)
        last = self.stats("last-week")
        # Every player's challengers got as many boost stars: a tie.
        boosted = self.stat(last, "most-boosted")
        self.assertEqual({place for _, _, place in boosted}, {1}, boosted)
        for subject in PLAYERS:
            gifts = self.gifts(subject)
            self.assertEqual(
                sum(g["message"].startswith("Trophy: Grand Artist") for g in gifts), 1
            )
            # Nobody picked fighters themselves: no trophy.
            self.assertFalse([g for g in gifts if "Giant Slayer" in g["message"]])
        self.assertEqual(
            self.trophies(self.stats(), "most-boosted"), {0: 1, 1: 1, 2: 1}
        )

    def test_most_fights_won_counts_only_the_ones_you_picked(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            seat = session.scalar(
                select(ServerSeat).where(
                    ServerSeat.server_id == server.id, ServerSeat.position == 0
                )
            )
            challenger = session.scalar(
                select(Character).where(
                    Character.server_id == server.id, Character.assignment_id.is_(None)
                )
            )
            results = [True, True, False, True]
            chance = [False, False, False, True]
            for day, (won, by_chance) in enumerate(
                zip(results, chance, strict=True), 10
            ):
                session.add(
                    Fight(
                        id=randomness.new_id(),
                        owner_seat_id=seat.id,
                        day=day,
                        challenger_id=challenger.id,
                        by_chance=by_chance,
                        boosts=2,
                        fighter_stars=6,
                        challenger_stars=5,
                        fighters_win=won,
                    )
                )
            session.commit()
            wins = player_stats.values(session, server, 10, 16)["most-wins"]
            self.assertEqual(wins[seat.id], 2)
            wins = player_stats.values(session, server, 11, 16)["most-wins"]
            self.assertEqual(wins[seat.id], 1)

    def test_giant_slayer_counts_giving_up_against_an_unwinnable_challenger(
        self,
    ) -> None:
        """Only against 16 stars or more: a give-up below that is a loss."""
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            seat = session.scalar(
                select(ServerSeat).where(
                    ServerSeat.server_id == server.id, ServerSeat.position == 0
                )
            )
            challenger = session.scalar(
                select(Character).where(
                    Character.server_id == server.id, Character.assignment_id.is_(None)
                )
            )
            for day, boosts in ((10, 13), (11, 12), (12, 20)):
                session.add(
                    Fight(
                        id=randomness.new_id(),
                        owner_seat_id=seat.id,
                        day=day,
                        challenger_id=challenger.id,
                        surrendered=True,
                        boosts=boosts,
                        fighter_stars=0,
                        challenger_stars=3 + boosts,
                        fighters_win=False,
                    )
                )
            session.commit()
            wins = player_stats.values(session, server, 10, 16)["most-wins"]
            self.assertEqual(wins[seat.id], 2, "16 and 23 stars, not 15")

    def test_who_the_weeks_challengers_portray_without_their_stars(self) -> None:
        stats = self.stats()
        portrayed = {p["player_position"]: p["challengers"] for p in stats["portrayed"]}
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            self.assertEqual(
                sorted(portrayed), sorted(s.position for s in server.seats)
            )
        # Days 2 and 3's challengers, fought on days 4 and 5.
        self.assertEqual(sum(portrayed.values()), 6)
        self.assertNotIn("stars", stats["portrayed"][0])

    def test_this_weeks_stats_take_few_queries(self) -> None:
        """Every query is a round trip to the database: the count stays
        small and doesn't grow with the days played."""

        def queries() -> int:
            count = 0

            def hook(*_) -> None:
                nonlocal count
                count += 1

            event.listen(self.engine, "before_cursor_execute", hook)
            try:
                self.stats()
            finally:
                event.remove(self.engine, "before_cursor_execute", hook)
            return count

        # The first time after a day is over also stores the busy streaks
        # through it (`BusyStreakDay`): a savepoint and one insert.
        early_first = queries()
        early = queries()
        with self.without_rest():
            for _ in range(4, 12):
                for subject in PLAYERS:
                    self.do_all(subject)
                self.next_day()
            self.today()
        later_first = queries()
        later = queries()
        self.assertLessEqual(early, 17)
        self.assertLessEqual(early_first, early + 3)
        self.assertLessEqual(later, early + 2, "not more with the days played")
        self.assertLessEqual(later_first, later + 3)

    def draw_today(self, subject: str) -> None:
        drawn = self.client.put(
            f"/servers/{self.code}/today/challenger",
            json={"sketch": SKETCH},
            headers=bearer(make_token(subject)),
        )
        self.assertEqual(drawn.status_code, 200, drawn.text)

    def test_hurry_crew_counts_every_hurry_received_once_it_hits(
        self,
    ) -> None:
        for sender in (ADMIN, PLAYERS[1]):
            sent = self.post("today/hurry", sender, {"target_position": 2})
            self.assertEqual(sent.status_code, 200, sent.text)
        sent = self.post("today/hurry", PLAYERS[2], {"target_position": 0})
        self.assertEqual(sent.status_code, 200, sent.text)
        # Sent on day 4, they hit on day 5.
        self.assertEqual(
            self.stat(self.stats(), "most-hurried"), [(0, 0, 1), (1, 0, 1), (2, 0, 1)]
        )
        with self.without_rest():
            self.next_day()
            # Day 5: they hit while drawing, so they don't count before.
            stats = self.stats(subject=PLAYERS[2])
            hurried = next(s for s in stats["stats"] if s["key"] == "most-hurried")
            self.assertFalse(hurried["secret"])
            self.assertEqual(
                self.stat(stats, "most-hurried"), [(0, 0, 1), (1, 0, 1), (2, 0, 1)]
            )
            self.draw_today(PLAYERS[2])
            self.assertEqual(
                self.stat(self.stats(), "most-hurried"),
                [(2, 2, 1), (0, 0, 2), (1, 0, 2)],
            )
            # The admin doesn't draw today: theirs counts from tomorrow.
            self.next_day()
            self.assertEqual(
                self.stat(self.stats(), "most-hurried"),
                [(2, 2, 1), (0, 1, 2), (1, 0, 3)],
            )
            self.go_to_day(8)
        self.assertEqual(
            self.stat(self.stats("last-week"), "most-hurried")[0], (2, 2, 1)
        )
        self.assertEqual(self.stat(self.stats(), "most-hurried")[0][1:], (0, 1))
        gifts = self.gifts(PLAYERS[2])
        self.assertEqual(
            [g["message"] for g in gifts if "Hurry Crew" in g["message"]],
            ["Trophy: Hurry Crew in week 1!"],
        )
        self.assertFalse([g for g in self.gifts() if "Hurry Crew" in g["message"]])

    def test_prompt_engineer_counts_the_boosts_of_challengers_from_your_titles(
        self,
    ) -> None:
        # Only the admin writes a title on day 4: drawn on day 5, fought on
        # day 7, a Sunday, so it's ranked in week 1. Day 2 and 3's
        # challengers were drawn from premade titles.
        written = self.post(
            "today/prompt", ADMIN, {"subject_position": 1, "title": "Prompt Bard"}
        )
        self.assertEqual(written.status_code, 200, written.text)
        with self.without_rest():
            self.next_day()
            self.draw_challengers()
            stats = self.stats()
            prompted = next(s for s in stats["stats"] if s["key"] == "most-prompted")
            self.assertTrue(prompted["secret"], "it would tell how strong it is")
            self.assertEqual(
                self.stat(stats, "most-prompted"),
                [(0, None, None), (1, None, None), (2, None, None)],
            )
            self.go_to_day(8)
        ranking = self.get(f"/servers/{self.code}/ranking").json()
        mine = [
            c
            for c in ranking["challengers"]
            if c["prompt_author_position"] == 0 and not c["default_prompt"]
        ]
        self.assertEqual(len(mine), 1)
        self.assertEqual(mine[0]["character"]["title"], "Prompt Bard")
        stars = sum(b["stars"] for b in mine[0]["boosts"])
        self.assertGreater(stars, 0, "chance boosts it at least")
        last = self.stats("last-week")
        self.assertEqual(
            self.stat(last, "most-prompted"), [(0, stars, 1), (1, 0, 2), (2, 0, 2)]
        )
        self.assertEqual(
            [g["message"] for g in self.gifts() if "Prompt Engineer" in g["message"]],
            ["Trophy: Prompt Engineer in week 1!"],
        )

    def test_grand_artist_counts_the_boosts_of_the_ranked_challengers_you_drew(
        self,
    ) -> None:
        # The admin boosts a challenger each day; chance boosts the others.
        with self.without_rest():
            for _ in range(4, 8):
                self.do_all()
                self.next_day()
        ranking = self.get(f"/servers/{self.code}/ranking").json()
        by_artist = dict.fromkeys(range(3), 0)
        for challenger in ranking["challengers"]:
            by_artist[challenger["character"]["artist_position"]] += sum(
                b["stars"] for b in challenger["boosts"]
            )
        self.assertTrue(all(by_artist.values()), by_artist)
        boosted = self.stat(self.stats("last-week"), "most-boosted")
        self.assertEqual({p: v for p, v, _ in boosted}, by_artist)
        # And as the ranking shows it on each challenger.
        for challenger in ranking["challengers"]:
            self.assertEqual(
                challenger["artist_boost_stars"],
                by_artist[challenger["character"]["artist_position"]],
            )

    def player_week(self, position: int, subject: str = ADMIN):
        response = self.get(
            f"/servers/{self.code}/player-stats/last-week/{position}", subject
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def test_last_weeks_hurries_show_who_sent_them_not_their_messages(
        self,
    ) -> None:
        for sender, message in ((ADMIN, "Secret words"), (PLAYERS[1], None)):
            body = {"target_position": 2}
            if message:
                body["message"] = message
            sent = self.post("today/hurry", sender, body)
            self.assertEqual(sent.status_code, 200, sent.text)
        with self.without_rest():
            self.next_day()
            self.draw_today(PLAYERS[2])
            # The ongoing week stays the players' own.
            self.assertIsNone(self.player_week(2))
            self.go_to_day(8)
        week = self.player_week(2, PLAYERS[1])
        self.assertEqual((week["from_day"], week["to_day"]), (1, 7))
        self.assertEqual(week["player_position"], 2)
        self.assertEqual(
            [(h["day"], h["sender_position"]) for h in week["hurries"]],
            [(5, 0), (5, 1)],
        )
        self.assertNotIn("Secret words", str(week))
        self.assertEqual(
            len(week["hurries"]),
            self.stat(self.stats("last-week"), "most-hurried")[0][1],
        )
        self.assertEqual(self.player_week(0)["hurries"], [])

    def test_last_weeks_fights_are_all_of_them_won_or_lost(self) -> None:
        with self.without_rest():
            self.go_to_day(8)
        # Chance fought for everyone. Make it the admin's own first fight, a
        # win, and their second a win by chance; player 1 picks theirs and
        # loses.
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))

            def fights_of(position: int) -> list[Fight]:
                seat = next(s for s in server.seats if s.position == position)
                return list(
                    session.scalars(
                        select(Fight)
                        .where(Fight.owner_seat_id == seat.id, Fight.day <= 7)
                        .order_by(Fight.day)
                    )
                )

            mine, theirs = fights_of(0), fights_of(1)
            self.assertGreaterEqual(len(mine), 2)
            mine[0].by_chance, mine[0].fighters_win = False, True
            mine[1].by_chance, mine[1].fighters_win = True, True
            theirs[0].by_chance, theirs[0].fighters_win = False, False
            expected = {
                position: [(f.day, f.by_chance, f.fighters_win) for f in fights]
                for position, fights in ((0, mine), (1, theirs))
            }
            session.commit()
        wins = {p: v for p, v, _ in self.stat(self.stats("last-week"), "most-wins")}
        self.assertEqual(wins, {0: 1, 1: 0, 2: 0})
        for position, subject in ((0, PLAYERS[1]), (1, ADMIN)):
            fights = self.player_week(position, subject)["fights"]
            # Every fight of the week, by day, picked or by chance, won or lost.
            self.assertEqual(
                [
                    (f["day"], f["by_chance"], f["outcome"]["fighters_win"])
                    for f in fights
                ],
                expected[position],
            )
            self.assertTrue(all(f["owner_position"] == position for f in fights))
            self.assertTrue(all(f["fighters"] for f in fights), "to replay")
            counted = [
                f for f in fights if not f["by_chance"] and f["outcome"]["fighters_win"]
            ]
            self.assertEqual(len(counted), wins[position])

    def test_an_unknown_player_has_no_week(self) -> None:
        response = self.get(f"/servers/{self.code}/player-stats/last-week/9")
        self.assertEqual(response.status_code, 404)

    def test_no_last_week_before_the_first_is_over(self) -> None:
        self.assertIsNone(self.stats("last-week"))

    def test_an_unknown_period_is_refused(self) -> None:
        response = self.get(f"/servers/{self.code}/player-stats?period=all")
        self.assertEqual(response.status_code, 422)


class SpeedPlayerStatsTests(SpeedTestCase):
    def test_speed_mode_has_none(self) -> None:
        self.launch()
        response = self.get(f"/servers/{self.code}/player-stats")
        self.assertEqual(response.status_code, 404)
        response = self.get(f"/servers/{self.code}/player-stats/last-week/0")
        self.assertEqual(response.status_code, 404)
        response = self.get(f"/servers/{self.code}/player-stats/streak")
        self.assertEqual(response.status_code, 404)


class StoredBusyStreakTests(PlayerStatsTestCase):
    """The busy streaks through the days that are over are stored
    (`BusyStreakDay`)."""

    def streak(self, stats: dict) -> list[int]:
        return [value for _, value, _ in self.stat(stats, "busy-streak")]

    def stored(self) -> dict[tuple[int, int], int]:
        """The stored streaks, by (roster position, day)."""
        with self.session_factory() as session:
            return {
                (position, day): streak
                for position, day, streak in session.execute(
                    select(
                        ServerSeat.position, BusyStreakDay.day, BusyStreakDay.streak
                    ).join(BusyStreakDay, BusyStreakDay.seat_id == ServerSeat.id)
                )
            }

    def recalculate(self) -> None:
        response = self.client.post(
            f"/manage/servers/{self.code}/recalculate",
            headers=bearer(make_token(ADMIN, permissions=SERVER_ADMIN)),
        )
        self.assertEqual(response.status_code, 200, response.text)

    def play(self, until: int) -> None:
        """Alex does everything every day up to `until`, Sam every other
        day."""
        with self.without_rest():
            while (day := self.today()["day"]) < until:
                self.do_all()
                if day % 2:
                    self.do_all(PLAYERS[1])
                self.next_day()

    def test_the_stored_streak_matches_a_full_recomputation(self) -> None:
        self.play(until=7)
        stored_once = self.streak(self.stats())
        self.assertTrue(self.stored(), "stored through the days that are over")
        self.assertTrue(all(day < 7 for _, day in self.stored()))
        self.assertEqual(self.streak(self.stats()), stored_once, "read back")

        self.play(until=10)
        extended = self.streak(self.stats())
        last_week = self.streak(self.stats("last-week"))
        self.recalculate()
        self.assertEqual(self.stored(), {})
        self.assertEqual(self.streak(self.stats()), extended, "worked out afresh")
        self.assertEqual(self.streak(self.stats("last-week")), last_week)
        self.assertGreater(extended[0], extended[1])

    def test_a_stored_day_is_not_checked_again(self) -> None:
        self.play(until=9)
        self.stats()
        with patch.object(
            player_stats, "_did_all", wraps=player_stats._did_all
        ) as did_all:
            self.stats()
        # Only today, once for each player: the days before are stored.
        self.assertEqual({call.args[3] for call in did_all.call_args_list}, {9})


class AddictRoundTests(PlayerStatsTestCase):
    """The Addict streak starts over every `rules.ADDICT_ROUND_WEEKS` weeks;
    your longest one ever shows in the account menu
    (`GET /servers/{code}/player-stats/streak`)."""

    def streak(self, subject: str = ADMIN) -> dict:
        response = self.get(f"/servers/{self.code}/player-stats/streak", subject)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def date_of(self, day: int) -> str:
        with self.session_factory() as session:
            server = session.scalars(
                select(Server).where(Server.code == self.code)
            ).one()
            return days.calendar_date(server, day).isoformat()

    def test_rounds_follow_the_week_numbers(self) -> None:
        with self.session_factory() as session:
            server = session.scalars(
                select(Server).where(Server.code == self.code)
            ).one()
            # Day 1 is a Monday: weeks 1 to 4 are days 1 to 28.
            starts = {
                day: player_stats.round_start(server, day)
                for day in (1, 28, 29, 56, 57)
            }
        self.assertEqual(starts, {1: 1, 28: 1, 29: 29, 56: 29, 57: 57})

    def test_it_starts_over_with_each_round_and_the_longest_stays(self) -> None:
        self.assertEqual(
            self.streak(),
            {"current": 0, "longest": 0, "starts_over_on": self.date_of(29)},
        )
        # Weekly rounds, so a new one starts on day 8, a Monday.
        with patch.object(rules, "ADDICT_ROUND_WEEKS", 1), self.without_rest():
            for _ in range(4, 8):
                self.do_all()
                self.next_day()
            self.assertEqual(
                self.streak(),
                {"current": 0, "longest": 4, "starts_over_on": self.date_of(15)},
                "days 4 to 7, then it starts over on Monday",
            )
            last = self.stats("last-week")
            self.assertEqual(self.stat(last, "busy-streak")[0], (0, 4, 1))
            self.do_all()
            self.next_day()
            self.do_all()
            week = self.stats()
            self.assertEqual(
                self.stat(week, "busy-streak")[0], (0, 2, 1), "days 8 and 9"
            )
            self.assertEqual(self.streak()["current"], 2)
            self.assertEqual(self.streak()["longest"], 4)
            # Someone who never did all their steps has neither.
            self.assertEqual(self.streak(PLAYERS[1])["longest"], 0)
