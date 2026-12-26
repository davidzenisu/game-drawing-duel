import random
import uuid
from collections import Counter
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import patch

from sqlalchemy import delete, func, select

from app import fights, randomness, rules, stars
from app.fights import _chance_fighters, _spread_evenly
from app.models import (
    Boost,
    Character,
    Fight,
    Fighter,
    Server,
    ServerSeat,
    WeeklyHero,
)
from tests.helpers import SeededTestCase, bearer, make_token
from tests.test_drawing_uploads import SKETCH
from tests.test_launch import LaunchTestCase
from tests.test_setup import ADMIN, FRIEND_SUBJECTS, FRIENDS

STARS = {"basic": 1, "adventurer": 2, "hero": 3, "legend": 4}

SAM, ROBIN = FRIEND_SUBJECTS[:2]
PLAYERS = (ADMIN, SAM, ROBIN)


class SpreadEvenlyTests(SeededTestCase):
    """Boost stars a player leaves go evenly across their challengers (#444)."""

    A, B, C = uuid.UUID(int=1), uuid.UUID(int=2), uuid.UUID(int=3)

    def spread(
        self, given: dict[uuid.UUID, int], left: int, cap: int = 3, seed: int = 0
    ) -> dict[uuid.UUID, int]:
        return _spread_evenly(
            random.Random(seed), [self.A, self.B, self.C], given, left, cap
        )

    def test_no_stars_given_go_one_each(self) -> None:
        for seed in range(20):
            self.assertEqual(
                self.spread({}, 3, seed=seed), {self.A: 1, self.B: 1, self.C: 1}
            )

    def test_more_stars_than_challengers_differ_by_one_at_most(self) -> None:
        for seed in range(20):
            chance = self.spread({}, 5, cap=5, seed=seed)
            self.assertEqual(sum(chance.values()), 5)
            self.assertEqual(sorted(chance.values()), [1, 2, 2])

    def test_the_players_own_stars_count(self) -> None:
        for seed in range(20):
            self.assertEqual(self.spread({self.A: 2}, 1, seed=seed).get(self.A), None)
            chance = self.spread({self.A: 1}, 2, seed=seed)
            self.assertEqual(chance, {self.B: 1, self.C: 1})

    def test_remainder_stars_go_by_chance(self) -> None:
        firsts = Counter(
            next(iter(self.spread({}, 1, seed=seed))) for seed in range(60)
        )
        self.assertEqual(set(firsts), {self.A, self.B, self.C})

    def test_same_seed_same_spread(self) -> None:
        self.assertEqual(self.spread({}, 2, seed=7), self.spread({}, 2, seed=7))

    def test_the_cap_holds(self) -> None:
        chance = _spread_evenly(random.Random(0), [self.A], {self.A: 1}, 5, 3)
        self.assertEqual(chance, {self.A: 2})


class ChanceTeamTests(SeededTestCase):
    """Chance sends the strongest team a player has, by rarity (#450)."""

    @staticmethod
    def character(subject: int, rarity: str, n: int = 0) -> SimpleNamespace:
        return SimpleNamespace(
            id=uuid.UUID(int=subject * 100 + n),
            subject_seat_id=uuid.UUID(int=subject),
            rarity=rarity,
        )

    def team(self, owned: list, seed: int = 0) -> list:
        return _chance_fighters(random.Random(seed), owned)

    def test_the_rarest_of_each_player_then_the_rarest_players(self) -> None:
        legend, hero = self.character(1, "legend"), self.character(2, "hero")
        adventurer = self.character(3, "adventurer")
        basic = self.character(4, "basic")
        owned = [
            self.character(1, "basic", 1),
            legend,
            self.character(2, "adventurer", 1),
            hero,
            adventurer,
            basic,
            self.character(5, "basic"),
        ]
        for seed in range(20):
            team = self.team(owned, seed)
            self.assertEqual(len(team), rules.MAX_FIGHTERS, "as many as possible")
            self.assertEqual(team[:3], [legend, hero, adventurer], seed)
            self.assertEqual(team[3].rarity, "basic", "a basic one of 4 or 5")

    def test_as_many_as_there_are_players(self) -> None:
        owned = [self.character(1, "basic"), self.character(1, "legend", 1)]
        self.assertEqual(self.team(owned), [owned[1]])
        self.assertEqual(self.team([]), [])

    def test_ties_go_by_chance_but_stay_the_same_for_the_day(self) -> None:
        owned = [self.character(s, "hero", n) for s in range(1, 7) for n in range(2)]
        teams = {tuple(c.id for c in self.team(owned, seed)) for seed in range(30)}
        self.assertGreater(len(teams), 1, "no favourite among equals")
        self.assertEqual(self.team(owned, 7), self.team(owned, 7))
        for team in teams:
            subjects = {
                owned_by.subject_seat_id for owned_by in owned if owned_by.id in team
            }
            self.assertEqual(len(subjects), rules.MAX_FIGHTERS, "different players")


class FightTestCase(LaunchTestCase):
    def setUp(self) -> None:
        super().setUp()
        self.code = self.play_once(self._launch)

    def _launch(self) -> str:
        # A test session with Alex (seat 0), Sam (1) and Robin (2).
        self.code = self.create(is_test=True).json()["code"]
        for position, subject in enumerate((SAM, ROBIN), 1):
            self.sign_up(subject, FRIENDS[position - 1])
            self.claim(self.code, position, subject)
        self.start(self.code)
        for subject in PLAYERS:
            self.draw_all(self.code, subject)
            self.finish(self.code, subject)
        # Day 2: everyone draws a challenger from a premade prompt.
        self.next_day()
        for subject in PLAYERS:
            self.client.put(
                f"/servers/{self.code}/today/challenger",
                json={"sketch": SKETCH},
                headers=bearer(make_token(subject)),
            )
        # Day 3: they're boosted; tomorrow they're fought.
        self.next_day()
        return self.code

    def next_day(self):
        return self.post("days/next")

    def pull_launch_bonus(self) -> None:
        """Everyone pulls their launch pulls, for a bigger roster."""
        for subject in PLAYERS:
            response = self.client.post(
                f"/servers/{self.code}/pulls",
                json={"count": 10},
                headers=bearer(make_token(subject)),
            )
            assert response.status_code == 200, response.text

    def without_rest(self):
        """No rest after fights, so chance always finds fighters: every
        challenger gets its fight, whatever chance picked before."""
        return patch.dict(rules.REST_DAYS, dict.fromkeys(rules.REST_DAYS, 0))

    def today(self, subject: str = ADMIN):
        return self.get(f"/servers/{self.code}/today", subject).json()

    def post(self, path: str, subject: str = ADMIN, json=None):
        return self.client.post(
            f"/servers/{self.code}/{path}",
            json=json,
            headers=bearer(make_token(subject)),
        )

    def pick(self, ids: list[str], subject: str = ADMIN):
        return self.client.put(
            f"/servers/{self.code}/today/fighters",
            json={"character_ids": ids},
            headers=bearer(make_token(subject)),
        )

    def boost(self, stars: dict[str, int], subject: str = ADMIN):
        return self.client.put(
            f"/servers/{self.code}/today/boosts",
            json={
                "boosts": [{"challenger_id": c, "stars": n} for c, n in stars.items()]
            },
            headers=bearer(make_token(subject)),
        )

    def owned(self, subject: str = ADMIN) -> list[str]:
        collection = self.get(f"/servers/{self.code}/collection", subject).json()
        return [o["character"]["id"] for o in collection]

    def subjects(self, subject: str = ADMIN) -> dict[str, int]:
        """Your characters, with the position of the player they portray."""
        collection = self.get(f"/servers/{self.code}/collection", subject).json()
        return {
            o["character"]["id"]: o["character"]["subject_position"] for o in collection
        }

    def can_fight(self, ids: list[str], subject: str = ADMIN) -> list[str]:
        """The characters of `ids` that don't portray today's challenger's
        player, who can't fight it."""
        against = self.today(subject)["fight"]["challenger"]["subject_position"]
        subjects = self.subjects(subject)
        return [i for i in ids if subjects[i] != against]

    def team(self, size: int, subject: str = ADMIN) -> list[str]:
        """Up to `size` of your characters that may fight today's challenger
        together: of different players, none of them the challenger's."""
        subjects = self.subjects(subject)
        seen: set[int] = set()
        picks = []
        for character in self.can_fight(self.owned(subject), subject):
            if subjects[character] not in seen:
                seen.add(subjects[character])
                picks.append(character)
        self.assertTrue(picks, "no character that may fight today's challenger")
        return picks[:size]

    def boost_stars(self, challenger_id: str) -> int:
        with self.session_factory() as session:
            return sum(
                session.scalars(
                    select(Boost.stars).where(
                        Boost.challenger_id == uuid.UUID(challenger_id)
                    )
                )
            )


class LaunchedOnTestCase(FightTestCase):
    """Servers launched on other weekdays."""

    def launched(self, date: int, day: int) -> None:
        """`day` of a server launched on `date` October 2026 (the 8th is a
        Thursday)."""
        self.play_once(self._play_launched, date, day)

    def _play_launched(self, date: int, day: int) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.launched_at = datetime(2026, 10, date, 9, tzinfo=UTC)
            # Finales decided while the launch date was a different weekday.
            session.execute(delete(WeeklyHero).where(WeeklyHero.server_id == server.id))
            session.commit()
        self._play_to(day)

    def _play_to(self, day: int) -> None:
        while self.today()["day"] < day:
            self.next_day()


class FightTests(FightTestCase):
    def test_day_three_boosts_the_challengers_day_four_fights_them(self) -> None:
        today = self.today()
        self.assertIsNone(today["fight"], "no fights before day 4")
        # Three players: everyone boosts the one challenger they neither drew
        # nor fight tomorrow.
        boosted = {}
        for position, subject in enumerate(PLAYERS):
            step = self.today(subject)["boost"]
            self.assertEqual((step["stars"], step["max_per_challenger"]), (3, 3))
            [target] = step["targets"]
            self.assertEqual(target["challenger"]["day"], 2)
            self.assertNotEqual(target["challenger"]["artist_position"], position)
            self.assertEqual(target["stars"], 0)
            boosted[subject] = target["challenger"]["id"]
        self.assertEqual(len(set(boosted.values())), 3, "each one boosted once")
        self.next_day()

        for position, subject in enumerate(PLAYERS):
            today = self.today(subject)
            self.assertIsNone(today["boost"], "nobody drew on day 3")
            challenger = today["fight"]["challenger"]
            self.assertEqual(challenger["day"], 2)
            self.assertNotEqual(challenger["artist_position"], position)
            self.assertNotEqual(challenger["id"], boosted[subject])
            self.assertIsNone(today["fight"]["yours"])

    def test_boost_stars_change_all_day_within_the_limits(self) -> None:
        [target] = self.today()["boost"]["targets"]
        challenger = target["challenger"]["id"]
        response = self.boost({challenger: 2})
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["boost"]["targets"][0]["stars"], 2)
        response = self.boost({challenger: 3})
        self.assertEqual(response.json()["boost"]["targets"][0]["stars"], 3)
        self.assertEqual(self.boost_stars(challenger), 3, "replaced, not added")

        self.assertEqual(self.boost({challenger: 4}).status_code, 409)
        self.assertEqual(self.boost({challenger: 7}).status_code, 422)
        self.assertEqual(self.boost({challenger: -1}).status_code, 422)
        unknown = self.boost({str(randomness.new_id()): 1})
        self.assertEqual(unknown.status_code, 409)
        twice = self.client.put(
            f"/servers/{self.code}/today/boosts",
            json={
                "boosts": [
                    {"challenger_id": challenger, "stars": 1},
                    {"challenger_id": challenger, "stars": 1},
                ]
            },
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(twice.status_code, 422)
        self.assertEqual(self.boost_stars(challenger), 3)

        cleared = self.boost({})
        self.assertEqual(cleared.json()["boost"]["targets"][0]["stars"], 0)
        self.assertEqual(self.boost_stars(challenger), 0)

    def test_left_stars_are_spread_by_chance_and_the_stars_decide_right_away(
        self,
    ) -> None:
        # Day 1 is a Monday, so no week ends (and its finale crowns no
        # challenger, changing its rarity) before the fight shows again.
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.launched_at = datetime(2026, 10, 5, 9, tzinfo=UTC)
            session.commit()
        [target] = self.today()["boost"]["targets"]
        self.assertEqual(self.boost({target["challenger"]["id"]: 2}).status_code, 200)
        self.next_day()

        # Day 4: every challenger got 3 boost stars, the ones Alex left and
        # everyone else's spread by chance.
        with self.session_factory() as session:
            chance = session.execute(
                select(ServerSeat.position, Boost.stars)
                .join(Boost, Boost.booster_seat_id == ServerSeat.id)
                .where(Boost.by_chance.is_(True))
                .order_by(ServerSeat.position)
            ).all()
        self.assertEqual([tuple(c) for c in chance], [(0, 1), (1, 3), (2, 3)])

        fight = self.today()["fight"]
        self.assertNotIn("stars", fight["challenger"], "secret until you picked")
        response = self.pick(self.team(2))
        self.assertEqual(response.status_code, 200, response.text)
        yours = response.json()["fight"]["yours"]
        self.assertEqual(len(yours["fighters"]), 2)
        self.assertFalse(yours["by_chance"])
        stars = self.stars(yours)
        self.assertEqual(
            yours["outcome"],
            {
                "fighter_stars": stars,
                "boost_stars": 3,
                "challenger_stars": 6,
                # No win rates in the first week.
                "fighter_extra_stars": 0,
                "challenger_extra_stars": 0,
                "fighters_win": stars > 6,
                "victory_stars": min(5, abs(stars - 6)),
            },
        )
        self.assertEqual(self.pick(self.team(1)).status_code, 409, "once a day")

        # The others picked nobody, so chance does once the day is over. The
        # next day, everyone sees the fights they fought and their
        # challenger's.
        self.next_day()
        with self.session_factory() as session:
            chance = session.scalars(
                select(Fight.by_chance).where(Fight.day == 4)
            ).all()
        self.assertEqual(sorted(chance), [False, True, True])
        for position, subject in enumerate(PLAYERS):
            results = self.today(subject)["results"]
            self.assertEqual(len(results), 2, subject)
            self.assertEqual(
                {r["owner_position"] == position for r in results}, {True, False}
            )
            for result in results:
                self.assertEqual(result["outcome"]["challenger_stars"], 6)
        self.assertIn(yours, self.today()["results"])

    def test_chance_sends_the_strongest_team_by_rarity(self) -> None:
        self.pull_launch_bonus()
        self.next_day()
        against = self.today()["fight"]["challenger"]["subject_position"]
        best: dict[int, int] = {}
        stars = {r.value: r.stars for r in rules.Rarity}
        collection = self.get(f"/servers/{self.code}/collection").json()
        for o in collection:
            position = o["character"]["subject_position"]
            if position != against:
                best[position] = max(
                    best.get(position, 0), stars[o["character"]["rarity"]]
                )
        self.assertTrue(best, "no character that may fight today's challenger")
        # Alex picks nobody, so chance does once the day is over.
        self.next_day()
        with self.session_factory() as session:
            fighters = session.scalars(
                select(Fighter.character_id)
                .join(Fight, Fight.id == Fighter.fight_id)
                .join(ServerSeat, ServerSeat.id == Fight.owner_seat_id)
                .where(
                    ServerSeat.position == 0, Fight.day == 4, Fight.by_chance.is_(True)
                )
            ).all()
        by_id = {o["character"]["id"]: o["character"] for o in collection}
        sent = [by_id[str(f)] for f in fighters]
        self.assertEqual(
            len(sent), min(rules.MAX_FIGHTERS, len(best)), "as many as possible"
        )
        positions = [c["subject_position"] for c in sent]
        self.assertEqual(len(set(positions)), len(positions), "different players")
        for character in sent:
            self.assertEqual(
                stars[character["rarity"]],
                best[character["subject_position"]],
                "the rarest of each player",
            )
        self.assertEqual(
            sorted((stars[c["rarity"]] for c in sent), reverse=True),
            sorted(best.values(), reverse=True)[: rules.MAX_FIGHTERS],
            "the rarest players",
        )

    def stars(self, fight: dict) -> int:
        return sum(STARS[f["character"]["rarity"]] for f in fight["fighters"])

    def test_fighters_must_be_yours_and_distinct(self) -> None:
        self.next_day()
        mine = self.owned()
        sams = self.owned(SAM)
        self.assertEqual(self.pick([sams[0]]).status_code, 409)
        self.assertEqual(self.pick([mine[0], mine[0]]).status_code, 422)
        self.assertEqual(self.pick([]).status_code, 422)
        self.assertEqual(self.pick(mine * 2).status_code, 422, "four at most")

    def test_fighters_must_portray_different_players(self) -> None:
        self.pull_launch_bonus()
        self.next_day()
        by_subject: dict[int, list[str]] = {}
        for character, position in self.subjects().items():
            by_subject.setdefault(position, []).append(character)
        twins = self.first(
            (c for c in by_subject.values() if len(c) > 1),
            "two characters portraying the same player",
        )
        response = self.pick(twins[:2])
        self.assertEqual(response.status_code, 422)
        self.assertEqual(
            response.json()["detail"], "Pick fighters of different players"
        )
        # Nor one of the challenger's player, as in the campaign: whoever owns
        # one tries.
        for player in PLAYERS:
            against = self.today(player)["fight"]["challenger"]["subject_position"]
            theirs = [c for c, s in self.subjects(player).items() if s == against]
            if theirs:
                break
        self.assertTrue(theirs, "someone owns a portrait of their challenger's player")
        response = self.pick(theirs[:1], player)
        self.assertEqual(response.status_code, 422)
        self.assertEqual(
            response.json()["detail"],
            "Pick fighters of other players than the challenger's",
        )
        # One per other player is fine.
        self.assertEqual(self.pick(self.team(4)).status_code, 200)

    def test_chance_picks_fighters_of_different_players_not_the_challengers(
        self,
    ) -> None:
        self.pull_launch_bonus()
        with self.without_rest():
            for _ in range(6):
                self.next_day()
                self.today()
        subjects = {
            character: position
            for player in PLAYERS
            for character, position in self.subjects(player).items()
        }
        with self.session_factory() as session:
            teams: dict[uuid.UUID, list[str]] = {}
            against = {
                fight_id: position
                for fight_id, position in session.execute(
                    select(Fight.id, ServerSeat.position)
                    .join(Character, Character.id == Fight.challenger_id)
                    .join(ServerSeat, ServerSeat.id == Character.subject_seat_id)
                    .where(Fight.by_chance.is_(True))
                )
            }
            for fight_id, character in session.execute(
                select(Fighter.fight_id, Fighter.character_id)
                .join(Fight, Fight.id == Fighter.fight_id)
                .where(Fight.by_chance.is_(True))
            ):
                teams.setdefault(fight_id, []).append(str(character))
        self.assertTrue(teams)
        for fight_id, team in teams.items():
            portrayed = [subjects[c] for c in team]
            self.assertEqual(len(set(portrayed)), len(portrayed), team)
            self.assertNotIn(against[fight_id], portrayed, "not the challenger's")

    def test_a_win_earns_a_pull_and_its_victory_stars(self) -> None:
        self.next_day()
        gacha = self.get(f"/servers/{self.code}/gacha").json()
        with patch.object(rules, "team_stars", lambda team: 8):
            picked = self.pick(self.team(1)).json()
        won = picked["fight"]["yours"]["outcome"]
        self.assertTrue(won["fighters_win"])
        # 8 stars against the challenger's 6: won by 2.
        self.assertEqual((won["challenger_stars"], won["victory_stars"]), (6, 2))
        # Held while One more is offered, paid once it's declined.
        self.assertEqual(picked["gacha"], gacha, "held")
        declined = self.post("today/one-more/decline").json()
        after = self.get(f"/servers/{self.code}/gacha").json()
        self.assertEqual(
            declined["gacha"], after, "the pull and stars come with the answer"
        )
        self.assertEqual(after["tickets"], gacha["tickets"] + 1, "a pull")
        self.assertEqual(after["stars"], gacha["stars"] + 2)
        self.assertEqual(after["victory_stars"], after["stars"], "for older apps")

        # A loss earns nothing.
        before = self.get(f"/servers/{self.code}/gacha", SAM).json()
        with patch.object(rules, "team_stars", lambda team: 0):
            lost = self.pick(self.team(1, SAM), SAM).json()["fight"]["yours"]
        self.assertFalse(lost["outcome"]["fighters_win"])
        self.assertEqual(self.get(f"/servers/{self.code}/gacha", SAM).json(), before)

        # Neither does a win chance picked the fighters for. (Only the pulls
        # and stars: the next day may be a Monday, with a new rate-up.)
        def rewards(subject: str) -> tuple[int, int]:
            gacha = self.get(f"/servers/{self.code}/gacha", subject).json()
            return gacha["tickets"], gacha["stars"]

        before = rewards(ROBIN)
        with patch.object(rules, "team_stars", lambda team: 99):
            self.next_day()
        [chance] = [r for r in self.today(ROBIN)["results"] if r["owner_position"] == 2]
        self.assertTrue(chance["by_chance"] and chance["outcome"]["fighters_win"])
        self.assertEqual(rewards(ROBIN), before)

    def test_ties_go_to_the_challenger(self) -> None:
        self.next_day()
        challenger = self.today()["fight"]["challenger"]["id"]
        # Nobody boosted, so chance spread every star: 3 + 3 + 3 in all, 3
        # on each challenger.
        self.assertEqual(self.boost_stars(challenger), 3)
        with patch.object(rules, "team_stars", lambda team: 6):
            outcome = self.pick(self.team(1)).json()["fight"]["yours"]["outcome"]
        self.assertEqual(
            (outcome["fighter_stars"], outcome["challenger_stars"]), (6, 6)
        )
        self.assertFalse(outcome["fighters_win"])

    def test_a_decided_fight_keeps_its_result_when_the_rules_change(self) -> None:
        self.next_day()
        alex_fight = self.pick(self.team(1)).json()["fight"]["yours"]
        with self.session_factory() as session:
            stored = session.get(Fight, uuid.UUID(alex_fight["id"]))
            self.assertEqual(
                {
                    "fighter_stars": stored.fighter_stars,
                    "boost_stars": stored.boosts,
                    "challenger_stars": stored.challenger_stars,
                    "fighter_extra_stars": 0,
                    "challenger_extra_stars": stored.challenger_extra_stars,
                    "fighters_win": stored.fighters_win,
                    "victory_stars": stored.victory_stars,
                },
                alex_fight["outcome"],
            )

        # Neither new rules nor a late boost rewrite it.
        with (
            patch.object(rules, "team_stars", lambda team: 99),
            patch.object(rules, "challenger_stars", lambda boost_stars: 0),
        ):
            with self.session_factory() as session:
                seat = session.scalar(
                    select(ServerSeat.id)
                    .join(Server, Server.id == ServerSeat.server_id)
                    .where(Server.code == self.code, ServerSeat.position == 0)
                )
                session.add(
                    Boost(
                        booster_seat_id=seat,
                        challenger_id=uuid.UUID(alex_fight["challenger"]["id"]),
                        day=3,
                        stars=3,
                    )
                )
                session.commit()
            again = self.today()["fight"]["yours"]
        self.assertEqual(again["outcome"], alex_fight["outcome"])

    def test_fights_picked_before_results_were_stored_are_decided(self) -> None:
        self.next_day()
        alex_fight = self.pick(self.team(1)).json()["fight"]["yours"]
        with self.session_factory() as session:
            stored = session.get(Fight, uuid.UUID(alex_fight["id"]))
            stored.boosts = stored.fighter_stars = stored.challenger_stars = None
            stored.fighters_win = None
            session.commit()
        self.assertEqual(self.today()["fight"]["yours"], alex_fight)
        with self.session_factory() as session:
            stored = session.get(Fight, uuid.UUID(alex_fight["id"]))
            self.assertIsNotNone(stored.fighters_win)

    def test_no_fight_before_day_four_and_no_boost_before_day_three(self) -> None:
        code = self.create(is_test=True).json()["code"]
        self.start(code)
        self.draw_all(code, ADMIN)
        self.finish(code)
        today = self.get(f"/servers/{code}/today").json()
        self.assertIsNone(today["fight"])
        self.assertIsNone(today["boost"])
        response = self.client.put(
            f"/servers/{code}/today/fighters",
            json={"character_ids": self.owned()[:1]},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 409)
        response = self.client.put(
            f"/servers/{code}/today/boosts",
            json={"boosts": []},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 409)


class ChallengerListTests(FightTestCase):
    def challengers(self, subject: str = ADMIN) -> dict[str, dict]:
        listed = self.get(f"/servers/{self.code}/challengers", subject).json()
        return {c["character"]["id"]: c for c in listed}

    def test_only_the_challengers_you_drew_with_their_record(self) -> None:
        drawn = {
            subject: self.client.get(
                f"/servers/{self.code}/challengers", headers=bearer(make_token(subject))
            ).json()[0]["character"]["id"]
            for subject in PLAYERS
        }
        # Day 3: not the challengers a player boosts.
        [target] = self.today()["boost"]["targets"]
        self.assertEqual(self.boost({target["challenger"]["id"]: 1}).status_code, 200)
        self.assertEqual(set(self.challengers()), {drawn[ADMIN]})
        self.next_day()

        # Day 4: nor the one they fight. Theirs is fought too, and its record
        # counts from tomorrow.
        self.pick(self.team(2))
        self.assertEqual(set(self.challengers()), {drawn[ADMIN]})
        self.assertEqual(self.challengers()[drawn[ADMIN]]["fights"], 0)
        self.next_day()
        self.assertEqual(self.challengers()[drawn[ADMIN]]["fights"], 1)

    def test_pulls_never_return_challengers(self) -> None:
        challengers = set()
        for subject in PLAYERS:
            challengers |= set(self.challengers(subject))
        self.assertTrue(challengers)
        response = self.post("pulls", json={"count": 10})
        self.assertEqual(response.status_code, 200, response.text)
        pulled = {o["character"]["id"] for o in response.json()["outcomes"]}
        self.assertFalse(pulled & challengers)
        pool = {c["id"] for c in self.get(f"/servers/{self.code}/pool").json()}
        self.assertFalse(pool & challengers)


class RestTests(FightTestCase):
    """After a fight, a character rests a few days, by its rarity."""

    def setUp(self) -> None:
        super().setUp()
        # Day 1 is a Monday: days 1 to 7 are a week, day 8 starts the next.
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            server.launched_at = datetime(2026, 10, 5, 9, tzinfo=UTC)
            session.commit()

    def next_day(self):
        # Everyone draws a challenger, so there's one to fight tomorrow.
        for subject in PLAYERS:
            self.client.put(
                f"/servers/{self.code}/today/challenger",
                json={"sketch": SKETCH},
                headers=bearer(make_token(subject)),
            )
        return super().next_day()

    def fighters_of(self, subject: str, day: int) -> set[str]:
        with self.session_factory() as session:
            return {
                str(c)
                for c in session.scalars(
                    select(Fighter.character_id)
                    .join(Fight, Fight.id == Fighter.fight_id)
                    .join(ServerSeat, ServerSeat.id == Fight.owner_seat_id)
                    .join(Server, Server.id == ServerSeat.server_id)
                    .where(
                        Server.code == self.code,
                        ServerSeat.position == PLAYERS.index(subject),
                        Fight.day == day,
                    )
                )
            }

    def rarities(self, subject: str = ADMIN) -> dict[str, str]:
        collection = self.get(f"/servers/{self.code}/collection", subject).json()
        return {o["character"]["id"]: o["character"]["rarity"] for o in collection}

    def test_characters_rest_after_a_fight_by_rarity(self) -> None:
        self.pull_launch_bonus()
        rarities = self.rarities()
        self.next_day()
        # Of other players than today's challenger's, and of two players.
        ready = self.can_fight(list(rarities))
        subjects = self.subjects()
        rare = self.first(
            (c for c in ready if rarities[c] != "basic"), "rarer character to fight"
        )
        basic = self.first(
            (
                c
                for c in ready
                if rarities[c] == "basic" and subjects[c] != subjects[rare]
            ),
            "basic character portraying another player than the rarer one",
        )
        rest = rules.REST_DAYS[rules.Rarity(rarities[rare])]
        self.assertEqual(self.today()["rest_days"], {})
        picked = self.pick([rare, basic])
        self.assertEqual(picked.status_code, 200)
        # Today's fighters rest from tomorrow on: a day more from today.
        self.assertEqual(picked.json()["rest_days"], {rare: rest + 1, basic: 2})
        self.next_day()

        # Day 5: both rest, the basic one for today only.
        self.assertEqual(self.today()["rest_days"], {rare: rest, basic: 1})
        # Sent on days without a challenger to fight too.
        with patch("app.routers.today.fights.fight_challenger", return_value=None):
            today = self.today()
        self.assertIsNone(today["fight"])
        self.assertEqual(today["rest_days"], {rare: rest, basic: 1})
        other = self.first(
            (c for c in self.can_fight(list(rarities)) if c not in (rare, basic)),
            "third character to fight",
        )
        again = self.pick([other, basic])
        self.assertEqual(again.status_code, 409)
        self.assertEqual(
            again.json()["detail"], "A character rests for a few days after a fight"
        )
        self.assertEqual(self.pick([other]).status_code, 200)
        self.next_day()

        # Day 6: the basic one is back, the rarer one rests a day less.
        rest_days = self.today()["rest_days"]
        self.assertNotIn(basic, rest_days)
        self.assertEqual(rest_days.get(rare, 0), rest - 1)
        if self.can_fight([basic]):
            self.assertEqual(self.pick([basic]).status_code, 200)

    def test_rest_carries_over_into_the_next_week(self) -> None:
        self.pull_launch_bonus()
        rarities = self.rarities()
        # Alex sends one fighter a day, so there's always one left.
        while True:
            self.next_day()
            rest_days = self.today()["rest_days"]
            fighter = self.first(
                (c for c in self.can_fight(list(rarities)) if c not in rest_days),
                "rested character to fight",
            )
            if self.today()["day"] == 7:
                break
            self.assertEqual(self.pick([fighter]).status_code, 200)
        self.assertEqual(self.pick([fighter]).status_code, 200)
        self.next_day()
        # Day 8 is a Monday, and the character that fought on Sunday rests.
        rest = rules.REST_DAYS[rules.Rarity(rarities[fighter])]
        self.assertEqual(self.today()["rest_days"][fighter], rest)

    def test_fighters_picked_by_chance_rest_too(self) -> None:
        # Sam picks nobody all week, so chance does, from the characters
        # that don't rest.
        rarities = self.rarities(SAM)
        self.next_day()
        fought: dict[str, int] = {}
        for day in range(4, 9):
            # A day's missing fighters are picked once the next day starts.
            self.next_day()
            self.today(SAM)
            for character in self.fighters_of(SAM, day):
                if character in fought:
                    rest = rules.REST_DAYS[rules.Rarity(rarities[character])]
                    self.assertGreater(day, fought[character] + rest, character)
                fought[character] = day
        self.assertTrue(fought)


class StackedHurryTests(FightTestCase):
    def test_every_hurry_a_player_receives_counts(self) -> None:
        for sender in (ADMIN, SAM):
            response = self.post("today/hurry", sender, json={"target_position": 2})
            self.assertEqual(response.status_code, 200, response.text)
        self.next_day()
        hurries = self.today(ROBIN)["incoming_hurries"]
        self.assertEqual({h["by_position"] for h in hurries}, {0, 1})
        self.assertEqual([h["by_position"] for h in hurries], [0, 1], "as sent")
        left = [h["left_seconds"] for h in hurries]
        self.assertEqual(left, sorted(left, reverse=True), "in the order they hit")
        self.assertTrue(all(15 <= s <= 55 for s in left))


class FightPairingTests(FightTestCase):
    """With everyone drawing, every challenger has exactly one fight."""

    def setUp(self) -> None:
        LaunchTestCase.setUp(self)
        self.players = (ADMIN, *FRIEND_SUBJECTS)
        self.code = self.play_once(self._launch_with_everyone)

    def _launch_with_everyone(self) -> str:
        # A test session with all five players.
        self.code = self.create(is_test=True).json()["code"]
        for position, subject in enumerate(FRIEND_SUBJECTS, 1):
            self.sign_up(subject, FRIENDS[position - 1])
            self.claim(self.code, position, subject)
        self.start(self.code)
        for subject in self.players:
            self.draw_all(self.code, subject)
            self.finish(self.code, subject)
        self.next_day()
        return self.code

    def draw_challengers(self) -> None:
        for subject in self.players:
            self.client.put(
                f"/servers/{self.code}/today/challenger",
                json={"sketch": SKETCH},
                headers=bearer(make_token(subject)),
            )

    def test_every_challenger_is_fought_once_and_boosted_fairly(self) -> None:
        self.draw_challengers()
        self.next_day()
        for day in range(3, 7):  # Each day with other pairs and boosters.
            self.draw_challengers()
            # Everyone boosts three of yesterday's challengers, never their
            # own or the one they fight tomorrow; each challenger is boosted
            # by three players and comes first for one of them.
            boosts = {
                subject: [
                    t["challenger"] for t in self.today(subject)["boost"]["targets"]
                ]
                for subject in self.players
            }
            for i, subject in enumerate(self.players):
                self.assertEqual(len(boosts[subject]), 3, (day, subject))
                for challenger in boosts[subject]:
                    self.assertEqual(challenger["day"], day - 1)
                    self.assertNotEqual(challenger["artist_position"], i)
            counts = Counter(c["id"] for b in boosts.values() for c in b)
            self.assertEqual(sorted(counts.values()), [3] * 5, day)
            firsts = {b[0]["id"] for b in boosts.values()}
            self.assertEqual(len(firsts), 5, day)
            self.next_day()

            fought = {
                subject: self.today(subject)["fight"]["challenger"]
                for subject in self.players
            }
            positions = [c["artist_position"] for c in fought.values()]
            self.assertEqual(sorted(positions), list(range(5)), "each one once")
            for i, subject in enumerate(self.players):
                self.assertNotEqual(fought[subject]["artist_position"], i)
                boosted = {c["id"] for c in boosts[subject]}
                self.assertNotIn(fought[subject]["id"], boosted, subject)

    def test_a_missing_challenger_is_made_up_for_by_the_next_one(self) -> None:
        # Day 2: everyone but Robin (seat 2) draws a challenger.
        for subject in self.players:
            if subject != self.players[2]:
                self.client.put(
                    f"/servers/{self.code}/today/challenger",
                    json={"sketch": SKETCH},
                    headers=bearer(make_token(subject)),
                )
        self.next_day()
        # Day 3: still three to boost for everyone, never Robin's. Robin
        # skipped the drawing, so Robin can't boost.
        robin = self.today(self.players[2])
        self.assertIsNone(robin["boost"])
        self.assertTrue(robin["boost_forfeited"])
        refused = self.boost({}, self.players[2])
        self.assertEqual(refused.status_code, 409, refused.text)
        self.assertEqual(
            refused.json()["detail"],
            "You didn't draw yesterday, so you can't boost today",
        )
        boosted = {}
        for i, subject in enumerate(self.players):
            if i == 2:
                boosted[subject] = set()
                continue
            today = self.today(subject)
            self.assertFalse(today["boost_forfeited"])
            targets = today["boost"]["targets"]
            positions = [t["challenger"]["artist_position"] for t in targets]
            self.assertEqual(len(set(positions)), len(positions))
            self.assertLessEqual(len(positions), 3)
            self.assertGreaterEqual(len(positions), 2)
            self.assertNotIn(i, positions)
            self.assertNotIn(2, positions)
            boosted[subject] = {t["challenger"]["id"] for t in targets}
        self.next_day()
        # Chance spread everyone's boost stars but Robin's.
        with self.session_factory() as session:
            boosters = set(
                session.scalars(
                    select(ServerSeat.position)
                    .join(Boost, Boost.booster_seat_id == ServerSeat.id)
                    .where(Boost.day == 3)
                )
            )
        self.assertEqual(boosters, set(range(len(self.players))) - {2})
        # So the challengers share as many stars as on a day everyone drew:
        # 3 per challenger, from as many boosters as challengers.
        with self.session_factory() as session:
            total = session.scalar(select(func.sum(Boost.stars)).where(Boost.day == 3))
        drawn = len(self.players) - 1
        self.assertEqual(total, rules.BOOST_STARS * drawn)
        # Day 4: still a challenger for everyone, never their own or Robin's.
        for i, subject in enumerate(self.players):
            challenger = self.today(subject)["fight"]["challenger"]
            self.assertNotIn(challenger["artist_position"], (i, 2), subject)
            self.assertNotIn(challenger["id"], boosted[subject])


class FightReplayTests(FightTestCase):
    def test_your_fights_of_a_past_day_replay(self) -> None:
        # Day 4: Alex picks fighters, the others leave it to chance.
        self.next_day()
        picked = self.pick(self.team(1))
        self.assertEqual(picked.status_code, 200, picked.text)
        fights_url = f"/servers/{self.code}/fights"
        self.assertEqual(self.get(fights_url).json(), [], "only past days")
        self.assertEqual(self.get(f"{fights_url}/4").status_code, 409)

        self.next_day()
        launched = datetime.now(UTC).date()
        self.assertEqual(
            self.get(fights_url, SAM).json(),
            [{"day": 4, "date": (launched + timedelta(days=3)).isoformat()}],
        )
        # Sam left it to chance: only the fight against Sam's challenger.
        [sams] = self.get(f"{fights_url}/4", SAM).json()
        self.assertEqual(sams["challenger"]["artist_position"], 1)
        # Alex: the fight Alex picked the fighters for, and the one against
        # Alex's challenger.
        fights = self.get(f"{fights_url}/4").json()
        self.assertEqual(len(fights), 2)
        [alex] = [f for f in fights if f["owner_position"] == 0]
        self.assertFalse(alex["by_chance"])
        self.assertEqual(alex["id"], picked.json()["fight"]["yours"]["id"])
        [against] = [f for f in fights if f["owner_position"] != 0]
        self.assertEqual(against["challenger"]["artist_position"], 0)


class SurrenderTests(FightTestCase):
    """Giving up today's fight instead of picking fighters (#489)."""

    def setUp(self) -> None:
        super().setUp()
        self.next_day()
        # Nobody boosted: chance gave every challenger 3 boost stars.
        self.challenger = self.today()["fight"]["challenger"]

    def boost_to(self, boosts: int) -> None:
        """Alex's challenger gets `boosts` boost stars in all: its artist
        never boosts it, so the stars they add are on top of chance's."""
        with self.session_factory() as session:
            challenger = session.get(Character, uuid.UUID(self.challenger["id"]))
            session.add(
                Boost(
                    booster_seat_id=challenger.artist_seat_id,
                    challenger_id=challenger.id,
                    day=3,
                    stars=boosts - 3,
                )
            )
            session.commit()
        self.assertEqual(self.boost_stars(self.challenger["id"]), boosts)

    def gacha(self, subject: str = ADMIN) -> dict:
        return self.get(f"/servers/{self.code}/gacha", subject).json()

    def test_against_an_unwinnable_challenger_it_earns_the_pull_not_the_stars(
        self,
    ) -> None:
        self.boost_to(rules.UNWINNABLE_STARS - rules.CHALLENGER_STARS)
        before = self.gacha()
        response = self.post("today/surrender")
        self.assertEqual(response.status_code, 200, response.text)
        given_up = response.json()["fight"]["yours"]
        self.assertTrue(given_up["surrendered"] and given_up["unwinnable"])
        self.assertEqual(given_up["fighters"], [])
        self.assertEqual(given_up["challenger"]["id"], self.challenger["id"])
        outcome = given_up["outcome"]
        self.assertFalse(outcome["fighters_win"], "the challenger wins")
        self.assertEqual(
            (outcome["fighter_stars"], outcome["challenger_stars"]), (0, 16)
        )
        after = self.gacha()
        self.assertEqual(response.json()["gacha"], after, "with the answer")
        self.assertEqual(after["tickets"], before["tickets"] + 1, "the pull")
        self.assertEqual(after["stars"], before["stars"], "no stars")

    def test_against_a_weaker_challenger_it_is_a_plain_loss(self) -> None:
        self.boost_to(rules.UNWINNABLE_STARS - rules.CHALLENGER_STARS - 1)
        before = self.gacha()
        given_up = self.post("today/surrender").json()["fight"]["yours"]
        self.assertTrue(given_up["surrendered"])
        self.assertFalse(given_up["unwinnable"], "15 stars")
        self.assertFalse(given_up["outcome"]["fighters_win"])
        self.assertEqual(self.gacha(), before, "nothing")

        # Like any fight the challenger won, its artist gets its victory
        # stars: its own stars against no fighters, at most 5.
        with self.session_factory() as session:
            challenger = session.get(Character, uuid.UUID(self.challenger["id"]))
            artist = challenger.artist_seat_id
            server = session.get(Server, challenger.server_id)
            seat = session.get(ServerSeat, artist)
            self.next_day()
            session.expire_all()
            [record] = [
                r
                for r in fights.encountered_challengers(session, server, seat)
                if r.challenger.id == challenger.id
            ]
            self.assertEqual((record.fights, record.wins), (1, 1))
            self.assertEqual(
                [s for _, s in stars.challenger_stars(record, artist)], [5]
            )

    def test_the_challengers_stars_stay_secret_until_then(self) -> None:
        fight = self.today()["fight"]
        self.assertIsNone(fight["yours"])
        self.assertNotIn("stars", fight["challenger"])
        self.assertNotIn("boosts", fight["challenger"])

    def test_once_a_day_instead_of_picking_fighters(self) -> None:
        self.assertEqual(self.post("today/surrender").status_code, 200)
        self.assertEqual(self.post("today/surrender").status_code, 409)
        self.assertEqual(self.pick(self.team(1)).status_code, 409)
        # And no giving up once the fighters are picked.
        self.assertEqual(self.pick(self.team(1, SAM), SAM).status_code, 200)
        self.assertEqual(self.post("today/surrender", SAM).status_code, 409)


class SurrenderBeforeFightsTests(FightTestCase):
    def test_no_challenger_no_giving_up(self) -> None:
        self.assertIsNone(self.today()["fight"], "day 3: no fights yet")
        response = self.post("today/surrender")
        self.assertEqual(response.status_code, 409, response.text)


class OneMoreTests(FightTestCase):
    """After winning their fight, a player may risk it on One more (#474)."""

    def setUp(self) -> None:
        super().setUp()
        self.play_once(self.pull_launch_bonus)
        self.play_once(self.next_day)

    def gacha(self, subject: str = ADMIN) -> tuple[int, int]:
        gacha = self.get(f"/servers/{self.code}/gacha", subject).json()
        return gacha["tickets"], gacha["stars"]

    def win(self, path: str = "fighters", size: int = 1, against=None):
        with patch.object(rules, "team_stars", lambda team: 99):
            return self.fight(path, size, against)

    def lose(self, path: str = "fighters", size: int = 1, against=None):
        with patch.object(rules, "team_stars", lambda team: 0):
            return self.fight(path, size, against)

    def fight(self, path: str, size: int, against):
        team = self.team(size) if against is None else self.team_against(against, size)
        if path == "one-more":
            accepted = self.post("today/one-more/accept")
            self.assertEqual(accepted.status_code, 200, accepted.text)
        response = self.client.put(
            f"/servers/{self.code}/today/{path}",
            json={"character_ids": team},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def team_against(self, challenger: dict, size: int = 1) -> list[str]:
        """Up to `size` of Alex's characters that may fight `challenger`
        now: of different players, not the challenger's, not resting."""
        subjects = self.subjects()
        resting = self.today()["rest_days"]
        seen = {challenger["subject_position"]}
        picks = []
        for character, subject in subjects.items():
            if subject not in seen and character not in resting:
                seen.add(subject)
                picks.append(character)
        self.assertTrue(picks, "no character that may fight the challenger")
        return picks[:size]

    def test_a_win_offers_one_more_and_holds_its_rewards(self) -> None:
        before = self.gacha()
        step = self.win()["fight"]
        self.assertTrue(step["held"] and step["yours"]["held"])
        offered = step["one_more"]
        self.assertIsNotNone(offered)
        self.assertNotIn(offered["id"], {step["challenger"]["id"]})
        self.assertNotEqual(offered["artist_position"], 0, "not the one Alex drew")
        self.assertNotIn("stars", offered, "its stars stay secret")
        self.assertEqual(self.gacha(), before, "held")

        declined = self.post("today/one-more/decline").json()
        tickets, stars_ = self.gacha()
        self.assertEqual(tickets, before[0] + 1)
        self.assertEqual(stars_, before[1] + step["yours"]["outcome"]["victory_stars"])
        self.assertIsNone(declined["fight"]["one_more"], "gone for the day")
        self.assertFalse(declined["fight"]["held"])
        response = self.client.put(
            f"/servers/{self.code}/today/one-more",
            json={"character_ids": self.team_against(offered)},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 409, response.text)
        # Declining again changes nothing.
        self.post("today/one-more/decline")
        self.assertEqual(self.gacha(), (tickets, stars_))

    def test_a_won_one_more_pays_both_once_no_challenger_is_left(self) -> None:
        before = self.gacha()
        first = self.win()["fight"]
        offered = first["one_more"]
        step = self.win("one-more", against=offered)["fight"]
        [more] = step["one_more_fights"]
        self.assertEqual(more["one_more"], 1)
        self.assertEqual(more["challenger"]["id"], offered["id"])
        self.assertTrue(more["outcome"]["fighters_win"])
        # Three players: the one Alex drew and the two fought are all.
        self.assertIsNone(step["one_more"])
        self.assertFalse(step["held"], "paid at once")
        won_stars = (
            first["yours"]["outcome"]["victory_stars"]
            + more["outcome"]["victory_stars"]
        )
        self.assertEqual(self.gacha(), (before[0] + 2, before[1] + won_stars))

        # Both count, and both replay.
        self.next_day()
        days = self.get(f"/servers/{self.code}/fights").json()
        replays = self.get(f"/servers/{self.code}/fights/{days[0]['day']}").json()
        mine = [f for f in replays if f["owner_position"] == 0]
        self.assertEqual([f["one_more"] for f in mine], [0, 1])

    def test_a_lost_one_more_loses_everything(self) -> None:
        before = self.gacha()
        first = self.win()["fight"]
        step = self.lose("one-more", against=first["one_more"])["fight"]
        yours = step["yours"]
        self.assertTrue(yours["forfeited"])
        self.assertFalse(yours["held"])
        self.assertFalse(yours["outcome"]["fighters_win"], "lost too")
        [more] = step["one_more_fights"]
        self.assertFalse(more["outcome"]["fighters_win"] or more["forfeited"])
        self.assertIsNone(step["one_more"])
        self.assertEqual(self.gacha(), before, "nothing paid")
        self.post("today/one-more/decline")
        self.assertEqual(self.gacha(), before, "nothing to pay")

        # The challengers' artists get their stars, as from any fight lost.
        self.next_day()
        with self.session_factory() as session:
            for fight in (yours, more):
                challenger = session.get(
                    Character, uuid.UUID(fight["challenger"]["id"])
                )
                server = session.get(Server, challenger.server_id)
                artist = session.get(ServerSeat, challenger.artist_seat_id)
                [record] = [
                    r
                    for r in fights.encountered_challengers(session, server, artist)
                    if r.challenger.id == challenger.id
                ]
                self.assertEqual(record.wins, 1)

    def test_fighters_sent_today_rest(self) -> None:
        first = self.win()["fight"]
        sent = [f["character"]["id"] for f in first["yours"]["fighters"]]
        offered = first["one_more"]
        response = self.client.put(
            f"/servers/{self.code}/today/one-more",
            json={"character_ids": sent},
            headers=bearer(make_token(ADMIN)),
        )
        if offered["subject_position"] != self.subjects()[sent[0]]:
            self.assertEqual(response.status_code, 409, response.text)
            self.assertIn("rests", response.json()["detail"])

    def test_no_one_more_after_a_loss_or_giving_up(self) -> None:
        self.assertIsNone(self.lose()["fight"]["one_more"])
        self.assertIsNone(self.post("today/surrender", SAM).json()["fight"]["one_more"])
        response = self.client.put(
            f"/servers/{self.code}/today/one-more",
            json={"character_ids": self.owned()[:1]},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 409, response.text)

    def test_a_chain_left_open_is_paid_once_the_day_is_over(self) -> None:
        before = self.gacha()
        self.win()
        self.next_day()
        self.today()
        self.assertEqual(self.gacha()[0], before[0] + 1)
        with self.session_factory() as session:
            self.assertFalse(
                session.scalar(
                    select(func.count()).where(
                        Fight.chain_status.in_(("held", "accepted"))
                    )
                )
            )

    def test_held_wins_count_for_achievements_once_paid(self) -> None:
        def wins() -> int:
            achievements = self.get(f"/servers/{self.code}/achievements").json()
            return next(a for a in achievements if a["key"] == "wins:1")["progress"]

        first = self.win()["fight"]
        self.assertEqual(wins(), 0, "held")
        self.lose("one-more", against=first["one_more"])
        self.assertEqual(wins(), 0, "forfeited")

    def test_one_more_is_accepted_before_it_is_fought(self) -> None:
        offered = self.win()["fight"]["one_more"]
        response = self.client.put(
            f"/servers/{self.code}/today/one-more",
            json={"character_ids": self.team_against(offered)},
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 409, response.text)
        self.assertIn("Accept", response.json()["detail"])
        accepted = self.post("today/one-more/accept").json()["fight"]
        self.assertTrue(accepted["one_more_accepted"])
        self.assertEqual(accepted["one_more"], offered, "the same challenger")
        self.assertEqual(self.post("today/one-more/accept").status_code, 200, "again")

    def test_once_accepted_it_must_be_fought(self) -> None:
        before = self.gacha()
        self.win()
        self.post("today/one-more/accept")
        declined = self.post("today/one-more/decline")
        self.assertEqual(declined.status_code, 409, declined.text)
        self.assertEqual(self.gacha(), before, "still held")

    def test_leaving_an_accepted_one_more_loses_the_rewards(self) -> None:
        before = self.gacha()
        self.win()
        self.post("today/one-more/accept")
        step = self.post("today/one-more/abandon").json()["fight"]
        self.assertEqual(step["one_more_fights"], [], "no fight")
        self.assertTrue(step["yours"]["outcome"]["fighters_win"], "still a win")
        self.assertFalse(step["held"] or step["one_more_accepted"])
        self.assertIsNone(step["one_more"])
        self.assertEqual(self.gacha(), before, "no rewards")

    def test_an_accepted_one_more_left_open_is_abandoned_once_the_day_is_over(
        self,
    ) -> None:
        before = self.gacha()
        self.win()
        self.post("today/one-more/accept")
        self.next_day()
        self.today()
        self.assertEqual(self.gacha(), before, "no rewards")
        with self.session_factory() as session:
            chain = session.scalars(select(Fight).where(Fight.day == 4)).all()
            self.assertFalse(any(f.held for f in chain))

    def test_at_most_max_one_more_a_day(self) -> None:
        self.assertEqual(rules.MAX_ONE_MORE, 2)
        with patch.object(rules, "MAX_ONE_MORE", 0):
            before = self.gacha()
            step = self.win()["fight"]
            self.assertIsNone(step["one_more"])
            self.assertFalse(step["held"], "paid at once")
            self.assertEqual(self.gacha()[0], before[0] + 1)
