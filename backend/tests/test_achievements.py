from sqlalchemy import event, select

from app import rules
from app.models import Character, Fight, Fighter, Pull, PullGrant, Server, ServerSeat
from tests.test_fights import PLAYERS, FightTestCase
from tests.test_setup import ADMIN


class AchievementTests(FightTestCase):
    """See `app/achievements.py`."""

    def achievements(self, subject: str = ADMIN) -> dict[str, dict]:
        response = self.get(f"/servers/{self.code}/achievements", subject)
        self.assertEqual(response.status_code, 200, response.text)
        return {a["key"]: a for a in response.json()}

    def collect(self, key: str, subject: str = ADMIN):
        return self.post(f"achievements/{key}/collect", subject)

    def stars(self, subject: str = ADMIN) -> int:
        return self.get(f"/servers/{self.code}/gacha", subject).json()["stars"]

    def seat(self, session, position: int) -> ServerSeat:
        return session.scalar(
            select(ServerSeat)
            .join(Server, Server.id == ServerSeat.server_id)
            .where(Server.code == self.code, ServerSeat.position == position)
        )

    def starters(self) -> list[Character]:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            return list(
                session.scalars(
                    select(Character).where(
                        Character.server_id == server.id,
                        Character.assignment_id.is_not(None),
                    )
                )
            )

    def own(self, characters: list[Character], position: int = 0) -> None:
        """Alex pulled these, with launch pulls."""
        with self.session_factory() as session:
            seat = self.seat(session, position)
            used = session.scalars(select(Pull).where(Pull.seat_id == seat.id)).all()
            grants = [
                g
                for g in session.scalars(
                    select(PullGrant).where(PullGrant.seat_id == seat.id)
                )
                if g.id not in {p.grant_id for p in used}
            ]
            pairs = zip(grants, characters, strict=False)
            for n, (grant, character) in enumerate(pairs, len(used) + 1):
                session.add(
                    Pull(
                        seat_id=seat.id,
                        grant_id=grant.id,
                        character_id=character.id,
                        number=n,
                        rarity=character.rarity,
                    )
                )
            session.commit()

    def fought(
        self,
        results: list[bool],
        by_chance: bool = False,
        fighter_stars: int | None = None,
        challenger_extra_stars: int = 0,
        first_day: int = 4,
        challenger_stars: int = 3,
    ) -> None:
        """Alex's fights on days `first_day`, the day after, … with these
        outcomes, against a 3 star challenger unless `challenger_stars` says
        otherwise: won by 2 stars unless `fighter_stars` says otherwise."""
        challenger = self.starters()[0]
        with self.session_factory() as session:
            seat = self.seat(session, 0)
            for day, won in enumerate(results, first_day):
                session.add(
                    Fight(
                        owner_seat_id=seat.id,
                        day=day,
                        challenger_id=challenger.id,
                        by_chance=by_chance,
                        boosts=challenger_stars - 3,
                        fighter_stars=fighter_stars
                        or (challenger_stars + 2 if won else 1),
                        challenger_stars=challenger_stars,
                        challenger_extra_stars=challenger_extra_stars,
                        fighters_win=won,
                    )
                )
            session.commit()

    def test_the_achievements_and_their_rewards(self) -> None:
        achievements = self.achievements()
        starters = self.starters()
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            positions = {s.id: s.position for s in server.seats}
            players = len(server.seats)
        artists = sorted({positions[c.artist_seat_id] for c in starters} - {0})
        subjects = sorted({positions[c.subject_seat_id] for c in starters})
        self.assertEqual(
            list(achievements),
            [f"artist:{p}" for p in artists]
            + [f"portrait:{p}" for p in subjects]
            + ["rarity:basic", "rarity:adventurer", "rarity:legend"]
            + [f"wins:{n}" for n in (1, 3, 5, 10, 25, 50)]
            + [f"streak:{n}" for n in range(3, 26)]
            + [f"close:{n}" for n in (1, 3, 5, 10, 25, 50)]
            + [f"slayer:{n}" for n in range(10, 19)],
            "your own drawings are yours from the start",
        )
        reward = rules.ACHIEVEMENT_PLAYER_STARS[min(max(players, 5), 10)]
        artist = achievements[f"artist:{artists[0]}"]
        self.assertEqual(artist["kind"], "artist")
        self.assertEqual(artist["player_position"], artists[0])
        self.assertEqual(
            artist["goal"],
            sum(positions[c.artist_seat_id] == artists[0] for c in starters),
        )
        self.assertEqual((artist["progress"], artist["stars"]), (0, reward))
        self.assertEqual(achievements["rarity:legend"]["stars"], 20)
        self.assertEqual(achievements["rarity:legend"]["rarity"], "legend")
        self.assertEqual(achievements["wins:10"]["stars"], 5)
        self.assertEqual(achievements["streak:25"]["stars"], 5)
        self.assertEqual(achievements["close:50"]["stars"], 5)
        self.assertEqual(achievements["slayer:18"]["stars"], 5)
        self.assertFalse(any(a["collected"] for a in achievements.values()))

    def test_owning_an_artists_starter_heroes_earns_their_stars_once(self) -> None:
        starters = self.starters()
        with self.session_factory() as session:
            sam = self.seat(session, 1).id
        drawn = [c for c in starters if c.artist_seat_id == sam]
        self.assertTrue(drawn)
        self.own(drawn[:-1])
        self.assertEqual(self.achievements()["artist:1"]["progress"], len(drawn) - 1)
        refused = self.collect("artist:1")
        self.assertEqual(refused.status_code, 409)
        self.assertEqual(refused.json()["detail"], "Not achieved yet")

        self.own(drawn)
        artist = self.achievements()["artist:1"]
        self.assertTrue(artist["done"])
        before = self.stars()
        collected = self.collect("artist:1")
        self.assertEqual(collected.status_code, 200, collected.text)
        self.assertTrue(
            {a["key"]: a for a in collected.json()["items"]}["artist:1"]["collected"]
        )
        self.assertEqual(self.stars(), before + artist["stars"])
        self.assertEqual(
            collected.json()["gacha"]["stars"],
            before + artist["stars"],
            "no need to ask again",
        )
        self.assertEqual(self.collect("artist:1").status_code, 200)
        self.assertEqual(self.stars(), before + artist["stars"], "only once")
        # Everyone has their own.
        self.assertFalse(self.achievements(PLAYERS[1]).get("artist:1"))

    def test_wins_and_streaks_count_the_fights_you_picked(self) -> None:
        self.fought([True, True, False, True, True, True])
        achievements = self.achievements()
        self.assertEqual(achievements["wins:3"]["progress"], 3)
        self.assertTrue(achievements["wins:3"]["done"])
        self.assertEqual(achievements["wins:10"]["progress"], 5)
        self.assertTrue(achievements["streak:3"]["done"])
        self.assertEqual(achievements["streak:5"]["progress"], 3, "a loss starts over")

        before = self.stars()
        for key in ("wins:1", "wins:3", "streak:3"):
            self.assertEqual(self.collect(key).status_code, 200)
        self.assertEqual(self.stars(), before + 3 * rules.ACHIEVEMENT_FIGHT_STARS)
        self.assertEqual(self.collect("streak:5").status_code, 409)
        self.assertEqual(self.collect("nope:1").status_code, 409)

    def test_giving_up_breaks_a_streak_unless_the_challenger_was_unwinnable(
        self,
    ) -> None:
        """An unwinnable give-up counts for nothing: neither a win nor a
        loss, and no King Slayer level; any other give-up is a loss."""
        self.fought([True, True])
        challenger = self.starters()[0]
        with self.session_factory() as session:
            seat = self.seat(session, 0)
            for day, boosts in ((6, 13), (7, 30)):
                session.add(
                    Fight(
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
        self.fought([True], first_day=8)
        achievements = self.achievements()
        self.assertEqual(achievements["wins:3"]["progress"], 3, "no win")
        self.assertTrue(achievements["streak:3"]["done"], "no loss either")
        self.assertEqual(achievements["slayer:10"]["progress"], 3, "not beaten")

        with self.session_factory() as session:
            seat = self.seat(session, 0)
            session.add(
                Fight(
                    owner_seat_id=seat.id,
                    day=9,
                    challenger_id=challenger.id,
                    surrendered=True,
                    boosts=12,
                    fighter_stars=0,
                    challenger_stars=15,
                    fighters_win=False,
                )
            )
            session.commit()
        self.fought([True], first_day=10)
        achievements = self.achievements()
        self.assertEqual(achievements["streak:4"]["progress"], 3, "15 stars: a loss")

    def test_wins_by_chance_dont_count(self) -> None:
        self.fought([True] * 3, by_chance=True)
        self.assertEqual(self.achievements()["wins:1"]["progress"], 0)

    def test_close_calls_are_wins_by_exactly_one_star(self) -> None:
        self.fought([True], fighter_stars=4)  # 4 against 3
        self.fought([True], fighter_stars=5, first_day=5)  # 5 against 3
        self.assertEqual(self.achievements()["close:1"]["progress"], 1)
        # 5 against 3 with 1 extra star, and a loss by one star.
        self.fought([True], fighter_stars=5, challenger_extra_stars=1, first_day=6)
        self.fought([False], fighter_stars=3, first_day=7)
        achievements = self.achievements()
        self.assertEqual(achievements["close:3"]["progress"], 2, "extra stars count")
        self.assertEqual(achievements["wins:3"]["progress"], 3)

        before = self.stars()
        self.assertEqual(self.collect("close:1").status_code, 200)
        self.assertEqual(self.stars(), before + rules.ACHIEVEMENT_FIGHT_STARS)
        self.assertEqual(self.collect("close:3").status_code, 409)

    def test_close_calls_by_chance_dont_count(self) -> None:
        self.fought([True], by_chance=True, fighter_stars=4)
        self.assertEqual(self.achievements()["close:1"]["progress"], 0)

    def test_speed_mode_lists_no_levels_out_of_reach(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.mode = "speed"
            session.commit()
        self.fought([True] * 5)
        achievements = self.achievements()
        fights = [
            k
            for k in achievements
            if k.split(":")[0] in ("wins", "streak", "close", "slayer")
        ]
        self.assertEqual(
            fights,
            ["wins:1", "wins:3", "streak:3"] + ["close:1", "close:3"],
        )
        self.assertEqual(self.collect("wins:5").status_code, 409)
        self.assertEqual(self.collect("slayer:10").status_code, 409, "hidden")

    def test_king_slayer_counts_the_strongest_challenger_beaten(self) -> None:
        self.fought([True], challenger_stars=9)
        self.fought([False], challenger_stars=14, first_day=5)
        achievements = self.achievements()
        self.assertEqual(achievements["slayer:10"]["progress"], 9)
        self.assertFalse(achievements["slayer:10"]["done"], "a loss doesn't count")

        # 11 stars and 1 extra star: one fight reaches 10, 11 and 12.
        self.fought([True], challenger_stars=11, challenger_extra_stars=1, first_day=6)
        achievements = self.achievements()
        for n in (10, 11, 12):
            self.assertTrue(achievements[f"slayer:{n}"]["done"], n)
        self.assertEqual(achievements["slayer:13"]["progress"], 12)
        self.assertFalse(achievements["slayer:13"]["done"])

        before = self.stars()
        for key in ("slayer:10", "slayer:11", "slayer:12"):
            self.assertEqual(self.collect(key).status_code, 200)
        self.assertEqual(self.stars(), before + 3 * rules.ACHIEVEMENT_FIGHT_STARS)
        self.assertEqual(self.collect("slayer:13").status_code, 409)

    def test_king_slayer_by_chance_doesnt_count(self) -> None:
        self.fought([True], by_chance=True, challenger_stars=15)
        self.assertEqual(self.achievements()["slayer:10"]["progress"], 0)

    def test_fighters_extra_stars_count_without_loading_the_fighters(self) -> None:
        self.fought([True], fighter_stars=3)  # 3 and 1 extra against 3: close.
        self.fought([True], fighter_stars=4, first_day=5)  # 4 and 2 extra: not.
        characters = self.starters()
        with self.session_factory() as session:
            seat = self.seat(session, 0)
            for day, extras in ((4, (1, 0)), (5, (1, 1))):
                fight = session.scalar(
                    select(Fight).where(
                        Fight.owner_seat_id == seat.id, Fight.day == day
                    )
                )
                for position, extra in enumerate(extras):
                    session.add(
                        Fighter(
                            fight_id=fight.id,
                            position=position,
                            character_id=characters[position].id,
                            extra_stars=extra,
                        )
                    )
            session.commit()
        loaded: list[Fighter] = []

        def count(fighter, _context) -> None:
            loaded.append(fighter)

        event.listen(Fighter, "load", count)
        try:
            achievements = self.achievements()
        finally:
            event.remove(Fighter, "load", count)
        self.assertEqual(achievements["close:1"]["progress"], 1)
        self.assertEqual(achievements["close:3"]["progress"], 1)
        self.assertEqual(loaded, [])
