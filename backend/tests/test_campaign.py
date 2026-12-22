import json
import unittest
import uuid
from datetime import timedelta
from itertools import permutations
from pathlib import Path
from unittest.mock import patch

from sqlalchemy import select

from app import arena, campaign, campaign_worlds, finale, responses, rules
from app.campaign import Ability, Foe, Hero, Medal, Role, Twist, WinRate
from app.models import (
    CampaignProgress,
    CampaignWorld,
    Card,
    Character,
    Gift,
    Server,
)
from tests.helpers import SeededTestCase, bearer, make_token
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, ROBIN, SAM

PLAYERS = ["alex", "sam", "robin", "kim", "jo"]


def foe(
    id: str,
    theme: str,
    subject: str = "sam",
    boost: int = 0,
    rating: float | None = None,
    arena: int = 0,
) -> Foe:
    return Foe(
        id=id,
        subject=subject,
        theme=theme,
        stars=rules.challenger_stars(boost),
        rating=rating,
        arena_stars=arena,
    )


def hero(id: str, subject: str, rarity: rules.Rarity) -> Hero:
    return Hero(id=id, subject=subject, rarity=rarity)


# Sam's portraits clearly beat Robin's.
RATES = [WinRate(player="sam", against="robin", matchups=4, wins=4, voters=3)]


class CampaignRuleTests(SeededTestCase):
    """The campaign's rules, see `app/campaign.py`."""

    def test_stages_get_more_fights_and_stars(self) -> None:
        self.assertEqual(campaign.fight_counts(7), [3, 4, 4, 5, 6, 6, 7])
        self.assertEqual(campaign.fight_counts(1), [3])
        self.assertEqual(
            [campaign.stage_stars(i, 7) for i in range(7)], [10, 17, 23, 30, 37, 43, 50]
        )
        self.assertEqual(campaign.MAX_STARS, 15, "four legends win it")

    def test_crowd_favourites_get_arena_stars_by_rank(self) -> None:
        twelve = [float(r) for r in range(12, 0, -1)]
        self.assertEqual(
            campaign.arena_stars(twelve),
            [2, 1, 1, 1, *[0] * 8],
            "top 10% +2, top 30% +1",
        )
        self.assertEqual(
            campaign.arena_stars([None, 3.0, 1.0, 5.0, None]),
            [0, 0, 0, 1, 0],
            "unrated ones get none",
        )
        self.assertEqual(
            campaign.arena_stars([2.0] * 5), [2, 1, 0, 0, 0], "ties in their order"
        )
        self.assertEqual(campaign.arena_stars([]), [])
        self.assertTrue(
            all(s >= 0 for s in campaign.arena_stars([0.1, 0.2, 0.3])), "never fewer"
        )

    def test_a_world_s_arena_stars_are_the_frozen_ones(self) -> None:
        world = CampaignWorld(
            data={
                "foes": {
                    "s": {
                        "subject": "sam",
                        "theme": "forest",
                        "stars": 5,
                        "rating": 17 / 3,
                        "arena_stars": 1,
                    },
                    "k": {
                        "subject": "kim",
                        "theme": "forest",
                        "stars": 3,
                        "rating": None,
                        "arena_stars": 0,
                    },
                }
            }
        )
        foes = campaign_worlds.foes_of(world)
        self.assertEqual(
            {id: f.arena_stars for id, f in foes.items()},
            {"s": 1, "k": 0},
            "not worked out again",
        )

    def test_a_fight_every_hero_meets_every_challenger(self) -> None:
        sam = foe("s", "forest", "sam", boost=1, rating=7 / 3, arena=1)
        kim = foe("k", "forest", "kim")
        heroes = [
            hero("r", "robin", rules.Rarity.LEGEND),
            hero("a", "alex", rules.Rarity.LEGEND),
        ]
        result = campaign.fight([sam, kim, sam], heroes, RATES)
        self.assertEqual(result.challenger_stars, 5 + 3 + 5)
        self.assertEqual(result.challenger_extra, 2, "both Sams beat Robin's portraits")
        self.assertEqual(result.fighter_total, 8)
        self.assertFalse(result.fighters_win)

    def test_boss_abilities(self) -> None:
        sam = foe("s", "forest", "sam", boost=1)
        legend = hero("l", "alex", rules.Rarity.LEGEND)
        adventurer = hero("a", "kim", rules.Rarity.ADVENTURER)
        basic = hero("b", "jo", rules.Rarity.BASIC)
        robin = hero("r", "robin", rules.Rarity.LEGEND)
        slain = campaign.fight(
            [sam], [adventurer, legend, robin], RATES, Ability.GIANT_SLAYER
        )
        self.assertEqual(
            slain.fighter_ability, [0, -4, 0], "the first legend is ignored"
        )
        self.assertEqual(slain.fighter_total, 2 + 4)
        self.assertEqual(slain.challenger_extra, 1)
        team = [legend, adventurer, basic]
        self.assertEqual(
            campaign.fight([sam], team, RATES, Ability.MIMIC).boss_ability, 1
        )
        self.assertEqual(
            campaign.fight([sam], team, RATES, Ability.CROWD).boss_ability, 3
        )
        self.assertEqual(
            campaign.fight(
                [sam], [legend, robin], RATES, Ability.LEGEND_HUNTER
            ).boss_ability,
            4,
        )
        rival = campaign.fight([sam], [robin, basic], RATES, Ability.RIVAL)
        self.assertEqual(
            (rival.challenger_extra, rival.boss_ability),
            (1, 1),
            "its win-rate stars twice",
        )
        self.assertEqual(
            campaign.fight([sam], [basic], RATES, Ability.RIVAL).boss_ability, 0
        )
        shielded = campaign.fight([sam], [robin], RATES, Ability.SHIELD)
        self.assertEqual((shielded.fighter_extra, shielded.challenger_extra), ([0], 1))
        self.assertEqual(campaign.fight([sam], team, RATES).boss_ability, 0)

    def test_a_team_and_the_heroes_of_an_attempt(self) -> None:
        stage = campaign.Stage(
            1, "forest", "Test", [["s"], ["s"]], [], Ability.SHIELD, Twist.LONE_WOLF, 4
        )
        legend = hero("l", "alex", rules.Rarity.LEGEND)
        twin = hero("b", "alex", rules.Rarity.BASIC)
        self.assertEqual(
            campaign.problem(stage, [], set(), [legend, twin], {"sam"}),
            "Pick fighters of different players.",
        )
        self.assertIsNone(campaign.problem(stage, [], set(), [legend], {"sam"}))
        self.assertEqual(
            campaign.problem(stage, [], {"l"}, [legend], {"sam"}),
            "Each hero fights once per stage.",
        )
        lost = [{"heroes": ["l"], "won": False}]
        self.assertEqual(
            campaign.problem(stage, lost, {"l"}, [twin], {"sam"}),
            "This attempt is over: try the stage again.",
        )
        done = [{"heroes": ["l"], "won": True}] * 2
        self.assertEqual(
            campaign.problem(stage, done, set(), [twin], {"sam"}),
            "Every fight of this stage is won.",
        )
        self.assertEqual(
            campaign.problem(
                stage, [], set(), [hero("s", "sam", rules.Rarity.LEGEND)], {"sam"}
            ),
            "Pick fighters of other players than the challengers'.",
        )

    def test_medals(self) -> None:
        sam = foe("s", "forest", "sam", boost=1)
        stage = campaign.Stage(
            1, "forest", "Test", [["s"], ["s"]], [], Ability.SHIELD, Twist.LONE_WOLF, 4
        )
        exact_team = [
            hero("a", "alex", rules.Rarity.ADVENTURER),
            hero("k", "kim", rules.Rarity.HERO),
        ]
        exact = ([sam], exact_team, campaign.fight([sam], exact_team, RATES))
        self.assertEqual(exact[2].fighter_total, exact[2].challenger_total + 1)
        self.assertEqual(
            campaign.medals(stage, [exact, exact]), {Medal.PHOTO_FINISH, Medal.THRIFTY}
        )
        lone_team = [hero("l", "alex", rules.Rarity.LEGEND)]
        lone = ([sam], lone_team, campaign.fight([sam], lone_team, RATES))
        self.assertIn(Medal.TWIST, campaign.medals(stage, [exact, lone]))
        self.assertEqual([m.stars for m in Medal], [1, 2, 3])

    def test_the_rainbow_twist(self) -> None:
        sam = foe("s", "forest", "sam", boost=1)
        two = [
            hero("l", "alex", rules.Rarity.LEGEND),
            hero("h", "kim", rules.Rarity.HERO),
        ]
        others = [
            hero("a", "jo", rules.Rarity.ADVENTURER),
            hero("b", "robin", rules.Rarity.BASIC),
        ]
        played = [
            ([sam], two, campaign.fight([sam], two, RATES)),
            ([sam], others, campaign.fight([sam], others, RATES)),
        ]
        self.assertTrue(
            campaign.twist_met(Twist.RAINBOW, played),
            "all four rarities over the stage",
        )
        self.assertFalse(campaign.twist_met(Twist.RAINBOW, played[:1]))
        self.assertTrue(campaign.reachable(Twist.RAINBOW, [[sam]], []))

    def test_twists_count_the_boss_ability(self) -> None:
        def boss(stars: int, subject: str = "robin") -> Foe:
            return Foe(
                id="b", subject=subject, theme="forest", stars=stars, rating=None
            )

        eight = [[boss(8)]]
        self.assertTrue(
            campaign.reachable(Twist.NO_LEGENDS, eight, []), "four heroes win 12 to 8"
        )
        self.assertFalse(
            campaign.reachable(Twist.NO_LEGENDS, eight, [], Ability.CROWD),
            "but not 12 to 12",
        )
        self.assertTrue(campaign.reachable(Twist.NO_LEGENDS, eight, [], Ability.SHIELD))
        self.assertFalse(
            campaign.reachable(Twist.NO_LEGENDS, [[boss(9)]], [], Ability.GIANT_SLAYER)
        )
        self.assertFalse(
            campaign.reachable(Twist.HUMBLE_BEGINNINGS, [[boss(3)]], [], Ability.MIMIC)
        )
        self.assertTrue(campaign.reachable(Twist.HUMBLE_BEGINNINGS, [[boss(3)]], []))
        self.assertTrue(
            campaign.reachable(Twist.LONE_WOLF, [[boss(2)]], [], Ability.LEGEND_HUNTER),
            "a hero beats it",
        )
        self.assertFalse(
            campaign.reachable(Twist.LONE_WOLF, [[boss(3)]], [], Ability.LEGEND_HUNTER)
        )
        self.assertTrue(
            campaign.reachable(
                Twist.LONE_WOLF, [[boss(3)], [boss(3)]], [], Ability.LEGEND_HUNTER
            )
        )

        rates = [
            WinRate(player=p, against="robin", matchups=4, wins=4, voters=3)
            for p in ("sam", "kim")
        ]
        self.assertTrue(campaign.reachable(Twist.WIN_RATE_WIZARD, eight, rates))
        self.assertFalse(
            campaign.reachable(Twist.WIN_RATE_WIZARD, eight, rates, Ability.SHIELD)
        )
        self.assertTrue(
            campaign.reachable(
                Twist.WIN_RATE_WIZARD, [[boss(3)], [boss(8)]], rates, Ability.SHIELD
            )
        )
        self.assertFalse(
            campaign.reachable(
                Twist.WIN_RATE_WIZARD, [[boss(8), boss(1, "sam")]], rates
            ),
            "the challengers' players can't fight",
        )
        self.assertTrue(
            campaign.reachable(Twist.NO_LEGENDS, [[boss(12)]], rates), "win rates help"
        )

    def test_worlds_from_before_keep_working(self) -> None:
        stage = campaign.Stage(
            1, "forest", "Test", [["s"]], [], Ability.RIVAL, Twist.RAINBOW, 4
        )
        old = campaign.stage_data(stage) | {
            "ability": "home_turf",
            "twist": "mirror_match",
        }
        self.assertEqual(
            campaign.stage_from(old), stage, "Home turf and Mirror Match are replaced"
        )

    def generate(self) -> campaign.World:
        foes = [
            *(foe(f"forest{i}", "forest", PLAYERS[i % 5], boost=4) for i in range(6)),
            *(foe(f"beach{i}", "beach", PLAYERS[i]) for i in range(3)),
            foe("snow0", "snow", boost=1),
        ]
        ratings = {"forest1": 4.0, "forest2": 2.0, "forest4": 9.0}
        foes = [Foe(f.id, f.subject, f.theme, f.stars, ratings.get(f.id)) for f in foes]
        stars = campaign.arena_stars([f.rating for f in foes])
        foes = [
            Foe(f.id, f.subject, f.theme, f.stars, f.rating, s)
            for f, s in zip(foes, stars)
        ]
        return campaign.generate(foes, [], seed="world")

    def test_a_world_every_theme_easiest_first_more_stars_stage_by_stage(self) -> None:
        world = self.generate()
        self.assertEqual(
            {s.theme for s in world.stages}, {t.value for t in rules.Theme}
        )
        self.assertEqual(world.stages[0].theme, "beach")
        self.assertEqual(world.stages[-1].theme, "forest")
        self.assertEqual(
            [len(s.fights) for s in world.stages], campaign.fight_counts(7)
        )
        stars = {
            f.id: f.total
            for f in [
                *(foe(f"forest{i}", "forest", boost=4) for i in range(6)),
                *(foe(f"beach{i}", "beach") for i in range(3)),
                foe("snow0", "snow", boost=1),
            ]
        }
        stars["forest4"] += 1  # The top 30% of 3 rated ones: the best.
        for i, stage in enumerate(world.stages):
            totals = [sum(stars[id] for id in fight) for fight in stage.fights]
            self.assertEqual(
                totals[:-1], sorted(totals[:-1]), "weakest first, the boss last"
            )
            total = sum(totals)
            self.assertTrue(
                total >= campaign.stage_stars(i, 7)
                or total + 3 > campaign.LAST_STAGE_STARS,
                f"{stage.theme}: {total}",
            )
            self.assertLessEqual(total, campaign.LAST_STAGE_STARS)
            for fight in stage.fights:
                self.assertLessEqual(len(fight), campaign.MAX_CHALLENGERS)
                self.assertLessEqual(sum(stars[id] for id in fight), campaign.MAX_STARS)
            self.assertLessEqual(
                totals[-1],
                stage.ability.max_boss_stars,
                "a boss it can be beaten under",
            )
            leads = [fight[0] for fight in stage.fights]
            self.assertEqual(
                len(set(leads)), len(leads), "10 challengers for at most 7 fights"
            )
        self.assertEqual(
            {id for f in world.stages[0].fights for id in f[:1]},
            {"beach0", "beach1", "beach2"},
        )
        self.assertEqual(
            world.stages[-1].fights[-1][0],
            "forest4",
            "the forest's top-rated is its boss",
        )
        self.assertEqual(
            world.stages[0].fights[-1][0],
            "beach0",
            "unrated: the first ranked is the boss",
        )
        self.assertEqual(
            {id for s in world.stages for f in s.fights for id in f},
            set(stars),
            "every challenger is in the world",
        )

    def test_a_world_of_some_themes_only(self) -> None:
        foes = [
            *(foe(f"forest{i}", "forest", boost=4) for i in range(6)),
            *(foe(f"beach{i}", "beach") for i in range(3)),
            foe("snow0", "snow", boost=1),
        ]
        world = campaign.generate(foes, [], seed="world", themes=["snow", "castle"])
        self.assertEqual(
            [s.theme for s in world.stages], ["snow", "castle"], "easiest first"
        )
        self.assertEqual([s.number for s in world.stages], [1, 2])
        self.assertEqual(
            [len(s.fights) for s in world.stages], campaign.fight_counts(2)
        )
        self.assertTrue(
            world.stages[1].fights, "castle has no challengers of its own: it borrows"
        )

    def test_a_challenger_boosted_past_the_fight_stars_is_still_a_boss_capped(
        self,
    ) -> None:
        # 3 + 13 boost stars, a crowd favourite on top: 18 stars of its own.
        top = foe("top", "forest", boost=13, rating=9.0, arena=2)
        self.assertEqual(top.total, campaign.MAX_STARS)
        others = [foe(f"forest{i}", "forest", rating=1.0 - i / 10) for i in range(4)]
        for themes in (["forest"], [t.value for t in rules.Theme]):
            world = campaign.generate(
                [top, *others], RATES, seed="capped", themes=themes
            )
            forest = next(s for s in world.stages if s.theme == "forest")
            self.assertEqual(
                forest.fights[-1], ["top"], "the top-rated is still its boss"
            )
            self.assertIn(
                forest.ability,
                (Ability.SHIELD, Ability.RIVAL),
                "the abilities a 15-star boss can have",
            )
        result = campaign.fight(
            [top], [hero(f"l{i}", "robin", rules.Rarity.LEGEND) for i in range(4)], []
        )
        self.assertEqual(result.challenger_stars, campaign.MAX_STARS)
        self.assertTrue(result.fighters_win, "four legends beat it")

    def test_net_win_rates_against_a_full_team(self) -> None:
        # Sam beats everyone; Robin and Jo beat Kim.
        rates = [
            WinRate(player=a, against=b, matchups=4, wins=4, voters=3)
            for a, b in [
                ("sam", "robin"),
                ("sam", "kim"),
                ("sam", "jo"),
                ("robin", "kim"),
                ("jo", "kim"),
            ]
        ]
        net = campaign.net_win_rates(rates)
        # Sam: +3 over 4 players, for each of 4 heroes.
        self.assertEqual(net, {"sam": 3.0, "robin": 0.0, "jo": 0.0, "kim": -3.0})
        self.assertEqual(campaign.effective_stars(foe("s", "forest", "sam"), net), 6.0)
        self.assertEqual(
            campaign.effective_stars(foe("a", "forest", "alex"), net),
            3.0,
            "no win rates",
        )
        self.assertEqual(campaign.net_win_rates([]), {})

    def test_win_rates_order_the_fights_and_the_stages(self) -> None:
        rates = [
            WinRate(player=a, against=b, matchups=4, wins=4, voters=3)
            for a, b in [
                ("sam", "robin"),
                ("sam", "kim"),
                ("sam", "jo"),
                ("robin", "kim"),
                ("jo", "kim"),
            ]
        ]
        foes = [
            foe("sam0", "castle", "sam"),
            foe("kim0", "castle", "kim", rating=2.0),
            foe("jo0", "castle", "jo", boost=1),
            foe("robin0", "forest", "robin", boost=1),
        ]
        plain = campaign.generate(foes, [], seed="w", themes=["castle", "forest"])
        self.assertEqual(plain.stages[0].theme, "castle")
        self.assertEqual(
            [f[0] for f in plain.stages[0].fights[:3]],
            ["sam0", "jo0", "kim0"],
            "the fewest stars first",
        )
        world = campaign.generate(foes, rates, seed="w", themes=["castle", "forest"])
        castle = next(s for s in world.stages if s.theme == "castle")
        self.assertEqual(
            [f[0] for f in castle.fights[:3]],
            ["jo0", "sam0", "kim0"],
            "Sam beats three players: Sam's challenger is harder than Jo's; Kim's is still the boss, as the top-rated",
        )
        sam_only = [
            foe("sam0", "castle", "sam"),
            foe("robin0", "forest", "robin", boost=1),
        ]
        self.assertEqual(
            [
                s.theme
                for s in campaign.generate(
                    sam_only, [], seed="w", themes=["castle", "forest"]
                ).stages
            ],
            ["castle", "forest"],
        )
        self.assertEqual(
            [
                s.theme
                for s in campaign.generate(
                    sam_only, rates, seed="w", themes=["castle", "forest"]
                ).stages
            ],
            ["forest", "castle"],
            "Sam's theme is harder with Sam's win rates, though its challenger has fewer stars",
        )

    def test_at_most_three_drawings_of_a_player_in_a_stage(self) -> None:
        # Sam drew five of the forest's six, the best-rated ones.
        foes = [
            *(
                Foe(f"sam{i}", "sam", "forest", rules.challenger_stars(4), 9.0 - i)
                for i in range(5)
            ),
            Foe("kim0", "kim", "forest", rules.challenger_stars(0), None),
            Foe("jo0", "jo", "beach", rules.challenger_stars(0), None),
        ]
        # The forest is the harder stage: 7 fights.
        _, stage = campaign.generate(
            foes, [], seed="w", themes=["forest", "beach"]
        ).stages
        self.assertEqual((stage.theme, len(stage.fights)), ("forest", 7))
        drawings = {id for fight in stage.fights for id in fight}
        self.assertEqual(
            {id for id in drawings if id.startswith("sam")},
            {"sam0", "sam1", "sam2"},
            "Sam's best three",
        )
        self.assertIn("kim0", drawings, "a lower-ranked drawing instead")
        self.assertEqual(stage.gallery, ["sam3", "sam4"])

    def test_roles_bosses_enemies_and_duds(self) -> None:
        data = {
            "foes": {id: {} for id in ["a", "b", "c", "d", "e"]},
            "stages": [
                {"fights": [["b"], ["c", "a"], ["a", "d"]]},
                {"fights": [["d"], ["b"]]},
                {"fights": []},
            ],
        }
        self.assertEqual(
            campaign.roles(data),
            {
                "a": Role.BOSS,
                "b": Role.BOSS,
                "c": Role.ENEMY,
                "d": Role.ENEMY,
                "e": Role.DUD,
            },
            "a boss leads its stage's last fight, even where it's an enemy elsewhere",
        )

    def test_a_world_is_the_same_every_time(self) -> None:
        self.assertEqual(self.generate(), self.generate())
        self.assertEqual(campaign.generate([], [], seed="empty").stages, [])


class DataCacheTests(unittest.TestCase):
    def test_keeps_the_worlds_used_last(self) -> None:
        a, b, c = (uuid.UUID(int=n) for n in range(3))
        kept = campaign_worlds._DataCache(2)
        kept.add({a: {"n": 1}, b: {"n": 2}})
        self.assertEqual(kept.get([a, c]), {a: {"n": 1}})
        kept.add({c: {"n": 3}})
        self.assertEqual(kept.get([a, b, c]), {a: {"n": 1}, c: {"n": 3}})


class CampaignWorldTests(ArenaTestCase):
    """Campaign worlds in the database, see `app/campaign_worlds.py`."""

    def worlds(self) -> list[CampaignWorld]:
        with self.session_factory() as session:
            return list(session.scalars(select(CampaignWorld)))

    def test_a_world_is_generated_once_its_arena_is_decided(self) -> None:
        self.go_to_day(8)
        self.assertEqual(self.worlds(), [], "week 1's Arena opens today")
        self.vote_all_week()
        self.assertEqual(self.worlds(), [], "the last day of its votes")
        self.next_day()
        self.today()
        [world] = self.worlds()
        self.assertEqual(world.week, 7)
        self.assertIn(world.name, campaign.DEFAULT_NAMES.worlds)
        stages = campaign_worlds.stages_of(world)
        self.assertEqual(
            {s.theme for s in stages},
            {"snow", "jungle", "space", "castle"},
            "a stage for each day week 1 had fights: Thursday (day 4) to Sunday",
        )
        self.assertEqual([len(s.fights) for s in stages], campaign.fight_counts(4))
        with self.session_factory() as session:
            server = session.scalar(select(Server))
            crowned = set(finale.heroes_of(session, server, 7)) | {
                w.character_id for w in arena.winners_of(session, server, 7)
            }
            ranked = finale.ranking(session, server, 7)
        self.assertEqual(len(crowned), 4, "the weekly hero and 3 Arena winners")
        foes = campaign_worlds.foes_of(world)
        self.assertEqual(
            set(foes),
            {str(r.challenger.id) for r in ranked} - {str(c) for c in crowned},
        )
        fought = {id for s in stages for f in s.fights for id in f}
        self.assertFalse(
            fought & {str(c) for c in crowned}, "crowned challengers are left out"
        )
        self.assertTrue(fought <= set(foes))
        stars = {str(r.challenger.id): r.stars for r in ranked}
        self.assertTrue(
            all(f.stars == stars[id] for id, f in foes.items()), "the week's stars"
        )
        self.assertTrue(
            any(f.rating is not None for f in foes.values()), "the Arena's ratings"
        )
        self.assertTrue(
            all("arena_stars" in f for f in world.data["foes"].values()),
            "frozen with the world",
        )
        self.assertEqual(
            [f.arena_stars for f in foes.values()],
            campaign.arena_stars([f.rating for f in foes.values()]),
            "by rank among the world's challengers",
        )
        for stage in stages:
            theirs = [f for f in foes.values() if f.theme == stage.theme]
            if theirs:
                self.assertEqual(
                    foes[stage.fights[-1][0]].strength,
                    max(f.strength for f in theirs),
                    f"{stage.theme}: the theme's top-rated is the boss",
                )

        # What the world made of each of its week's challengers.
        with self.session_factory() as session:
            characters = list(
                session.scalars(
                    select(Character).where(
                        Character.id.in_([r.challenger.id for r in ranked])
                    )
                )
            )
            marked = {str(c.id): c.rarity for c in characters}
            shown = {
                str(c.id): responses.character_response(c).rarity for c in characters
            }
        self.assertEqual(
            {id: marked[id] for id in foes},
            campaign.roles(world.data),
            "in their rarity",
        )
        self.assertTrue(
            {marked[str(c)] for c in crowned} <= set(rules.Rarity),
            "crowned ones keep their real rarity",
        )
        self.assertEqual(
            {shown[id] for id in foes},
            {"hero"},
            "the API shows them as the heroes they were saved as",
        )
        self.assertEqual(
            {id for id, role in marked.items() if role == "boss"},
            {s.fights[-1][0] for s in stages},
        )
        self.assertEqual(
            {id for id, role in marked.items() if role in ("boss", "enemy")}, fought
        )
        self.assertEqual(
            {id for id, role in marked.items() if role == "dud"}, set(foes) - fought
        )

        # Frozen: generated once, never again.
        for _ in range(7):
            self.next_day()
        self.today()
        worlds = sorted(self.worlds(), key=lambda w: w.week)
        self.assertEqual(worlds[0].id, world.id)
        self.assertEqual(worlds[0].data, world.data)

    def test_the_themes_of_the_days_a_week_had_fights(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server))
            self.assertEqual(
                campaign_worlds.fight_themes(server, 7),
                ["snow", "jungle", "space", "castle"],
            )
            self.assertEqual(
                campaign_worlds.fight_themes(server, 14), [t.value for t in rules.Theme]
            )
            # A server launched on a Saturday: week 1 is days 1 and 2 and has
            # no fights; week 2's are from day 4, Tuesday, on.
            server.launched_at = server.launched_at - timedelta(days=2)
            self.assertEqual(campaign_worlds.fight_themes(server, 2), [])
            self.assertEqual(
                campaign_worlds.fight_themes(server, 9),
                ["beach", "volcano", "snow", "jungle", "space", "castle"],
            )

    def test_a_world_without_challengers_left_has_no_stages(self) -> None:
        with self.session_factory() as session:
            server = session.scalar(select(Server))
            self.assertEqual(
                campaign_worlds.generate(session, server, 0).data["stages"], []
            )


class CampaignSharedRulesTests(SeededTestCase):
    """The campaign's numbers against `shared/rules.json`, which the
    frontend's tests check too."""

    def test_the_shared_rules(self) -> None:
        shared = json.loads(
            (Path(__file__).parents[2] / "shared" / "rules.json").read_text()
        )["campaign"]
        self.assertEqual(
            (
                campaign.MIN_FIGHTS,
                campaign.MAX_FIGHTS,
                campaign.FIRST_STAGE_STARS,
                campaign.LAST_STAGE_STARS,
                campaign.MAX_STARS,
                campaign.MAX_CHALLENGERS,
                campaign.MAX_DRAWINGS_PER_PLAYER,
                campaign.STAGE_PULLS,
                campaign.SUPPORT_STARS,
            ),
            (
                shared["min_fights"],
                shared["max_fights"],
                shared["first_stage_stars"],
                shared["last_stage_stars"],
                shared["max_fight_stars"],
                shared["max_challengers"],
                shared["max_drawings_per_player"],
                shared["stage_pulls"],
                shared["support_stars"],
            ),
        )
        self.assertEqual([list(f) for f in campaign.FAVOURITES], shared["favourites"])
        for ratings, stars in shared["favourite_cases"]:
            self.assertEqual(campaign.arena_stars(ratings), stars, ratings)
        self.assertEqual(
            {a.value: a.max_boss_stars for a in Ability}, shared["max_boss_stars"]
        )
        self.assertEqual([m.stars for m in Medal], shared["medal_stars"])


class CampaignApiTests(ArenaTestCase):
    """The campaign's routes, see `app/routers/campaign.py`, played by a
    player who doesn't manage servers."""

    def admin(self) -> dict[str, str]:
        return bearer(make_token(ADMIN))

    def campaign(self):
        response = self.client.get(
            f"/servers/{self.code}/campaign", headers=self.admin()
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def fight(
        self, stage: int, fighters: list[str], week: int = 7, subject: str = ADMIN
    ):
        return self.client.post(
            f"/servers/{self.code}/campaign/{week}/stages/{stage}/fights",
            json={"fighter_ids": fighters},
            headers=bearer(make_token(subject)),
        )

    def retry(self, stage: int, week: int = 7, subject: str = ADMIN):
        return self.client.post(
            f"/servers/{self.code}/campaign/{week}/stages/{stage}/retry",
            headers=bearer(make_token(subject)),
        )

    def taken(self, world: dict, stage: int, fight: int) -> set[int]:
        """The players a fight's challengers portray, by position."""
        challengers = {
            c["ranked"]["character"]["id"]: c["ranked"]["character"]
            for c in world["challengers"]
        }
        return {
            challengers[id]["subject_position"]
            for id in world["stages"][stage - 1]["fights"][fight]
        }

    def free(
        self, world: dict, stage: int, fight: int = 0, subject: str = ADMIN
    ) -> list[str]:
        """`subject`'s characters that can fight a fight: not of its
        challengers' players."""
        taken = self.taken(world, stage, fight)
        return [
            c["id"]
            for c in self.collection(subject)
            if c["subject_position"] not in taken
        ]

    def clear(
        self,
        world: dict,
        stage: int = 1,
        subject: str = ADMIN,
        borrowed: dict | None = None,
    ) -> dict:
        """Clears a stage, every fight won whoever fights, with a single
        fresh hero a fight; the `borrowed` supporting hero (a character)
        fights the first fight it can, then can't fight again. The last
        fight's result."""
        used: set[str] = set()
        with patch.object(
            campaign.FightResult, "fighters_win", property(lambda self: True)
        ):
            for i in range(len(world["stages"][stage - 1]["fights"])):
                if (
                    borrowed
                    and borrowed["id"] not in used
                    and borrowed["subject_position"] not in self.taken(world, stage, i)
                ):
                    hero = borrowed["id"]
                else:
                    hero = next(
                        id
                        for id in self.free(world, stage, i, subject)
                        if id not in used
                    )
                used.add(hero)
                response = self.fight(stage, [hero], subject=subject)
                self.assertEqual(response.status_code, 200, response.text)
                if (
                    hero == (borrowed or {}).get("id")
                    and not response.json()["cleared"]
                ):
                    self.assertEqual(
                        self.fight(stage, [hero], subject=subject).status_code,
                        409,
                        "once per stage",
                    )
        if borrowed:
            self.assertIn(
                borrowed["id"], used, "the borrowed hero fought, as one of yours"
            )
        return response.json()

    def gifts(self) -> list[tuple[str, int]]:
        """The thank-you gifts for a supporting hero: message and stars."""
        with self.session_factory() as session:
            return [
                (g.message, g.stars)
                for g in session.scalars(
                    select(Gift).where(Gift.message.contains(" cleared world "))
                )
            ]

    def reset(self) -> None:
        """Deletes everyone's campaign progress, as by hand."""
        with self.session_factory() as session:
            for progress in session.scalars(select(CampaignProgress)):
                session.delete(progress)
            session.commit()

    def to_the_first_world(self) -> dict:
        self.pull_launch_bonus()
        self.go_to_day(8)
        self.vote_all_week()
        self.next_day()
        [world] = self.campaign()["worlds"]
        return world

    def test_a_world_decided_before_today_s_settle_still_comes(self) -> None:
        # The first Arena is decided and today is settled, but its world
        # isn't there: the campaign came after today's settle.
        self.to_the_first_world()
        with self.session_factory() as session:
            for world in session.scalars(select(CampaignWorld)):
                session.delete(world)
            session.commit()
            server = session.scalar(select(Server))
            self.assertEqual(server.settled_through_day, 14, "today's settle is done")
        [world] = self.campaign()["worlds"]
        self.assertEqual(world["week"], 7)

    def test_every_player_of_the_server(self) -> None:
        self.assertEqual(self.campaign()["worlds"], [], "no world before its Arena")
        response = self.client.get(
            f"/servers/{self.code}/campaign", headers=bearer(make_token("stranger"))
        )
        self.assertIn(response.status_code, (403, 404), "only the server's players")

    def test_a_world_its_challengers_win_rates_and_stages(self) -> None:
        world = self.to_the_first_world()
        self.assertEqual(world["week"], 7)
        self.assertEqual(len(world["stages"]), 4, "the first week's fight days")
        with self.session_factory() as session:
            [first, *_] = arena.winners_of(session, session.scalar(select(Server)), 7)
            self.assertEqual(
                world["presenter"]["id"],
                str(first.character_id),
                "the first Arena winner",
            )
            self.assertEqual(world["presenter"]["title"], first.character.title)
        challengers = {c["ranked"]["character"]["id"]: c for c in world["challengers"]}
        self.assertEqual(
            len(challengers), 12 - 4, "the week's challengers but the crowned ones"
        )
        with self.session_factory() as session:
            frozen = campaign_worlds.foes_of(session.scalar(select(CampaignWorld)))
        for id, c in challengers.items():
            self.assertEqual(
                c["arena_stars"], frozen[id].arena_stars, "frozen with the world"
            )
            self.assertIn("boosts", c["ranked"])
        for stage in world["stages"]:
            ids = {id for fight in stage["fights"] for id in fight} | set(
                stage["gallery"]
            )
            self.assertTrue(ids <= set(challengers))
            self.assertIn(stage["ability"], [a.value for a in Ability])
            self.assertEqual(
                (stage["cleared"], stage["medals"], stage["attempt"]), (False, [], [])
            )
        for rate in world["win_rates"]:
            self.assertEqual(
                rate["extra_stars"],
                rules.win_rate_extra_stars(
                    rate["wins"], rate["matchups"], rate["voters"]
                ),
            )

    def test_a_fight_each_hero_once_a_loss_ends_the_attempt_a_retry_starts_over(
        self,
    ) -> None:
        world = self.to_the_first_world()
        owned = self.free(world, 1)
        self.assertEqual(
            self.fight(2, owned[:1]).status_code,
            409,
            "stage 2 opens once stage 1 is cleared",
        )
        mine = set(owned)
        stranger = self.first(
            (
                c["ranked"]["character"]["id"]
                for c in self.campaign()["worlds"][0]["challengers"]
                if c["ranked"]["character"]["id"] not in mine
            ),
            "campaign challenger you don't own",
        )
        self.assertEqual(
            self.fight(1, [stranger]).status_code, 409, "only characters you own"
        )

        response = self.fight(1, owned[:1])
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        fight = result["fight"]
        stage = result["world"]["stages"][0]
        self.assertEqual(fight["challenger_ids"], stage["fights"][0])
        self.assertEqual([f["character"]["id"] for f in fight["fighters"]], owned[:1])
        self.assertEqual(stage["attempt"], [fight])
        again = self.fight(1, owned[:1])
        self.assertEqual(again.status_code, 409)
        self.assertIn(
            again.json()["detail"],
            [
                "Each hero fights once per stage.",
                "This attempt is over: try the stage again.",
            ],
        )

        retried = self.retry(1)
        self.assertEqual(retried.status_code, 200, retried.text)
        self.assertEqual(retried.json()["stages"][0]["attempt"], [])

    def test_a_clear_gives_its_pull_and_medals_once(self) -> None:
        world = self.to_the_first_world()
        before = self.get(f"/servers/{self.code}/gacha").json()
        result = self.clear(world)
        self.assertTrue(result["cleared"])
        self.assertEqual(result["pulls"], campaign.STAGE_PULLS, "a first clear's pull")
        self.assertIn(Medal.THRIFTY.value, result["medals"], "one hero a fight")
        after = self.get(f"/servers/{self.code}/gacha").json()
        medal_stars = sum(Medal(m).stars for m in result["medals"])
        self.assertEqual(
            (after["tickets"], after["stars"]),
            (before["tickets"] + campaign.STAGE_PULLS, before["stars"] + medal_stars),
        )
        self.assertEqual(
            (result["tickets"], result["stars"]), (after["tickets"], after["stars"])
        )
        cleared = result["world"]["stages"][0]
        self.assertEqual((cleared["cleared"], cleared["attempt"]), (True, []))
        self.assertEqual(cleared["medals"], sorted(result["medals"]))
        self.assertEqual(
            self.fight(2, self.free(world, 2)[:1]).status_code, 200, "stage 2 is open"
        )

        # Its progress deleted by hand, the stage cleared again gives nothing twice.
        self.reset()
        again = self.clear(world)
        self.assertEqual(again["pulls"], campaign.STAGE_PULLS, "shown as a first clear")
        self.assertEqual(
            (again["tickets"], again["stars"]),
            (after["tickets"], after["stars"]),
            "but given once",
        )

    def test_a_stage_s_three_medals_give_a_card_pack_once(self) -> None:
        world = self.to_the_first_world()
        result = self.clear(world)
        full = {m.value for m in Medal}
        self.assertEqual(result["card_pack"], full <= set(result["medals"]))
        # One medal short, the next clear earning it completes the set.
        with self.session_factory() as session:
            progress = session.scalar(select(CampaignProgress))
            progress.medals = sorted(full - {Medal.THRIFTY.value})
            session.commit()
        again = self.clear(world)
        self.assertEqual(again["medals"], [Medal.THRIFTY.value])
        self.assertTrue(again["card_pack"])
        self.assertFalse(self.clear(world)["card_pack"], "no new medal")

        # Its pack opened, then its progress deleted by hand: not given twice.
        with self.session_factory() as session:
            progress = session.scalar(select(CampaignProgress))
            session.add(
                Card(
                    seat_id=progress.seat_id,
                    owner_id=progress.seat_id,
                    character_id=session.scalars(select(Character.id)).first(),
                    week=7,
                    pack="medals:7:1",
                    day=22,
                    slot=0,
                )
            )
            progress.medals = sorted(full - {Medal.THRIFTY.value})
            session.commit()
        self.assertFalse(self.clear(world)["card_pack"])

    def share(self, character_id: str | None, subject: str = ADMIN):
        return self.client.put(
            f"/servers/{self.code}/campaign/shared-hero",
            json={"character_id": character_id},
            headers=bearer(make_token(subject)),
        )

    def borrow(
        self, stage: int, owner_position: int | None, subject: str = SAM, week: int = 7
    ):
        return self.client.put(
            f"/servers/{self.code}/campaign/{week}/stages/{stage}/support",
            json={"owner_position": owner_position},
            headers=bearer(make_token(subject)),
        )

    def collection(self, subject: str) -> list[dict]:
        return [
            o["character"]
            for o in self.get(f"/servers/{self.code}/collection", subject).json()
        ]

    def test_share_a_hero_you_own_or_none(self) -> None:
        self.to_the_first_world()
        mine = self.collection(ADMIN)
        theirs = self.first(
            (c for c in self.collection(SAM) if c["id"] not in {m["id"] for m in mine}),
            "a hero only Sam owns",
        )
        self.assertEqual(
            self.share(theirs["id"]).status_code, 409, "only a hero you own"
        )
        response = self.share(mine[0]["id"])
        self.assertEqual(response.status_code, 200, response.text)
        shared = response.json()
        self.assertEqual(shared["shared_hero"]["character"]["id"], mine[0]["id"])
        self.assertEqual(shared["shared_heroes"], [], "nobody else shares one")
        self.assertEqual(
            self.share(mine[1]["id"]).json()["shared_hero"]["character"]["id"],
            mine[1]["id"],
        )

        sams = self.get(f"/servers/{self.code}/campaign", SAM).json()
        [admins] = sams["shared_heroes"]
        self.assertEqual(sams["shared_hero"], None, "none until picked")
        self.assertEqual(admins["owner_position"], 0)
        self.assertEqual(admins["character"]["id"], mine[1]["id"])
        self.assertEqual(
            admins["owned"], mine[1]["id"] in {c["id"] for c in self.collection(SAM)}
        )

        self.assertEqual(self.share(None).json()["shared_hero"], None)
        self.assertEqual(
            self.get(f"/servers/{self.code}/campaign", SAM).json()["shared_heroes"], []
        )

    def test_a_supporting_hero_fights_once_and_thanks_its_owner_once(self) -> None:
        world = self.to_the_first_world()
        stage = world["stages"][0]
        sams = {c["id"] for c in self.collection(SAM)}
        # One of the admin's heroes Sam doesn't own, who can fight one of the
        # stage's fights.
        lent = self.first(
            (
                c
                for c in self.collection(ADMIN)
                if c["id"] not in sams
                and any(
                    c["subject_position"] not in self.taken(world, 1, i)
                    for i in range(len(stage["fights"]))
                )
            ),
            "a hero of the admin's Sam can borrow",
        )

        self.assertEqual(
            self.borrow(1, 0).status_code, 409, "the admin shares no hero yet"
        )
        self.share(lent["id"])
        self.assertEqual(
            self.borrow(1, self.position(SAM)).status_code, 409, "not your own"
        )
        self.assertEqual(self.borrow(2, 0).status_code, 409, "stage 2 isn't open")
        owned = next((c for c in self.collection(ADMIN) if c["id"] in sams), None)
        if owned is not None:
            self.share(owned["id"])
            self.assertEqual(
                self.borrow(1, 0).status_code, 409, "not one you own a copy of"
            )
            self.share(lent["id"])

        response = self.borrow(1, 0)
        self.assertEqual(response.status_code, 200, response.text)
        support = response.json()["stages"][0]["support"]
        self.assertEqual(
            (support["owner_position"], support["character"]["id"]), (0, lent["id"])
        )
        # Shared another hero meanwhile, the attempt keeps the one it picked.
        self.share(None)
        self.assertEqual(
            self.get(f"/servers/{self.code}/campaign", SAM).json()["worlds"][0][
                "stages"
            ][0]["support"]["character"]["id"],
            lent["id"],
        )

        result = self.clear(world, subject=SAM, borrowed=lent)
        self.assertTrue(result["cleared"])
        self.assertEqual(
            result["world"]["stages"][0]["support"], None, "a clear ends it"
        )
        [(message, stars)] = self.gifts()
        self.assertEqual(stars, campaign.SUPPORT_STARS)
        self.assertRegex(message, r"^\w+ cleared world 1/stage 1 with your \w+!$")
        pending = self.get(f"/servers/{self.code}/gifts", ADMIN).json()
        self.assertIn(
            (message, campaign.SUPPORT_STARS),
            [(g["message"], g["stars"]) for g in pending],
            "on the admin's board",
        )

        # Cleared again with support, after a reset: no second gift.
        self.share(lent["id"])
        self.reset()
        self.assertEqual(self.borrow(1, 0).status_code, 200)
        self.clear(world, subject=SAM)
        self.assertEqual(len(self.gifts()), 1, "once per player and stage")

    def test_locked_in_once_the_attempt_started_until_a_retry(self) -> None:
        world = self.to_the_first_world()
        # Any player lending another a hero they don't own.
        owner, borrower, lent = self.first(
            (
                (owner, borrower, c)
                for owner, borrower in permutations((ADMIN, SAM, ROBIN), 2)
                for c in self.collection(owner)
                if c["id"] not in {b["id"] for b in self.collection(borrower)}
            ),
            "a hero a player doesn't own",
        )
        self.share(lent["id"], subject=owner)
        self.assertEqual(
            self.borrow(1, self.position(owner), subject=borrower).status_code, 200
        )
        self.assertEqual(
            self.fight(
                1, self.free(world, 1, subject=borrower)[:1], subject=borrower
            ).status_code,
            200,
        )
        self.assertEqual(
            self.borrow(1, None, subject=borrower).status_code,
            409,
            "locked in once the attempt started",
        )
        response = self.retry(1, subject=borrower)
        self.assertEqual(response.json()["stages"][0]["support"], None)

    def test_a_first_clear_without_support_thanks_nobody(self) -> None:
        self.clear(self.to_the_first_world())
        self.assertEqual(self.gifts(), [])
