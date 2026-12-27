from unittest.mock import patch

from sqlalchemy import func, select

from app import campaign, campaign_worlds, player_stats, rules
from app.models import (
    Boost,
    Character,
    Fight,
    Fighter,
    Server,
    ServerSeat,
    Trophy,
    WeeklyHero,
)
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, PLAYERS


class SeasonRecapTests(ArenaTestCase):
    """A season's recap, see `app/season_recap.py`. Playing to a real season's
    end takes 50 days: these tests make seasons a week long
    (`rules.SEASON_WEEKS`) around the request instead, so season 1 is weeks
    0 and 1 and its recap opens on day 15, the first world's day."""

    def setUp(self) -> None:
        super().setUp()
        self.to_the_first_world()

    def recap(self, season: int, subject: str = ADMIN, weeks: int = 1):
        with patch.object(rules, "SEASON_WEEKS", weeks):
            return self.get(f"/servers/{self.code}/seasons/{season}/recap", subject)

    def test_it_opens_once_the_next_season_starts(self) -> None:
        refused = self.recap(1, weeks=6)
        self.assertEqual(refused.status_code, 409, "season 1 is weeks 0 to 6")
        self.assertIn("when season 2 starts", refused.json()["detail"])
        self.assertEqual(self.recap(2).status_code, 409, "season 2 is going on")
        self.assertEqual(self.recap(0).status_code, 409, "no season 0")
        response = self.recap(1)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["season"], 1)
        self.assertEqual(
            self.recap(1, PLAYERS[1]).json(), response.json(), "everyone's"
        )

    def test_its_weeks_crowned_heroes_and_bosses_fill_in_as_they_come(self) -> None:
        recap = self.recap(1).json()
        week_0, week_1 = recap["weeks"]
        self.assertEqual((week_0["week"], week_0["day"]), (0, 7))
        self.assertEqual((week_1["week"], week_1["day"]), (1, 14))

        def ids(cards):
            return [c["character"]["id"] for c in cards]

        # Week 0: its weekly hero, its Arena's winners and its world's bosses.
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            world = campaign_worlds.world_of(session, server, 7)
            bosses = [
                id
                for id, role in campaign.roles(world.data).items()
                if role is campaign.Role.BOSS
            ]
            stage_bosses = [
                s.fights[-1][0] for s in campaign_worlds.stages_of(world) if s.fights
            ]
            names = [s.name for s in campaign_worlds.stages_of(world) if s.fights]
            self.assertEqual(week_0["world"], world.name)
            heroes = [
                str(h.character_id)
                for h in session.scalars(
                    select(WeeklyHero).where(
                        WeeklyHero.server_id == server.id,
                        WeeklyHero.character_id.is_not(None),
                    )
                )
            ]
        self.assertEqual(ids(week_0["heroes"]), heroes, "week 1 crowned nobody")
        self.assertEqual([h["place"] for h in week_0["heroes"]], [1])
        arena = self.arena_ranking()
        winners = [
            c["character"]["id"] for c in arena["challengers"] if c["hero_rarity"]
        ]
        self.assertEqual(ids(week_0["arena"]), winners)
        self.assertEqual([h["place"] for h in week_0["arena"]], [1, 2, 3])
        self.assertEqual(ids(week_0["bosses"]), stage_bosses)
        self.assertEqual(set(ids(week_0["bosses"])), set(bosses))
        self.assertEqual([b["stage"] for b in week_0["bosses"]], names)
        self.assertTrue(all(b["stars"] for b in week_0["bosses"]))
        # Week 1 had no challengers in this game; its Arena and world are to
        # come anyway.
        self.assertEqual(
            (week_1["heroes"], week_1["arena"], week_1["world"], week_1["bosses"]),
            ([], [], None, []),
        )
        # Cards show who wrote their prompt, as everywhere.
        hero = week_0["heroes"][0]["character"]
        self.assertEqual(hero["prompt"], "challenger")
        self.assertIn("prompt_author_position", hero)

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

    def test_its_highlights(self) -> None:
        recap = self.recap(1).json()
        with self.session_factory() as session:
            server = session.scalar(select(Server).where(Server.code == self.code))
            boosts = session.execute(
                select(Character.id, func.sum(Boost.stars))
                .join(Boost, Boost.challenger_id == Character.id)
                .where(Character.server_id == server.id, Character.day <= 12)
                .group_by(Character.id)
            ).all()
            wins = session.execute(
                select(Fighter.character_id, func.count())
                .join(Fight, Fight.id == Fighter.fight_id)
                .join(ServerSeat, ServerSeat.id == Fight.owner_seat_id)
                .where(
                    ServerSeat.server_id == server.id,
                    Fight.day <= 14,
                    Fight.fighters_win.is_(True),
                )
                .group_by(Fighter.character_id)
            ).all()
        boosted = recap["most_boosted"]
        self.assertEqual(boosted["value"], max(s for _, s in boosts))
        self.assertIn(
            boosted["card"]["character"]["id"],
            {str(id) for id, s in boosts if s == boosted["value"]},
        )
        hero = recap["most_wins"]
        self.assertEqual(hero["value"], max(n for _, n in wins))
        self.assertIn(
            hero["card"]["character"]["id"],
            {str(id) for id, n in wins if n == hero["value"]},
        )
