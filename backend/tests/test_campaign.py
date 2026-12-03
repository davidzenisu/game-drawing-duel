import json
import unittest
from datetime import timedelta
from pathlib import Path
from unittest.mock import patch

from sqlalchemy import select

from app import arena, campaign, campaign_worlds, finale, rules
from app.campaign import Ability, Foe, Hero, Medal, Twist, WinRate
from app.models import CampaignWorld, Server
from tests.helpers import bearer, make_token
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN

PLAYERS = ["alex", "sam", "robin", "kim", "jo"]


def foe(id: str, theme: str, subject: str = "sam", boost: int = 0, rating: float | None = None) -> Foe:
    return Foe(id=id, subject=subject, theme=theme, stars=rules.challenger_stars(boost), rating=rating)


def hero(id: str, subject: str, rarity: rules.Rarity) -> Hero:
    return Hero(id=id, subject=subject, rarity=rarity)


# Sam's portraits clearly beat Robin's.
RATES = [WinRate(player="sam", against="robin", matchups=4, wins=4, voters=3)]


class CampaignRuleTests(unittest.TestCase):
    """The campaign's rules, see `app/campaign.py`."""

    def test_stages_get_more_fights_and_stars(self) -> None:
        self.assertEqual(campaign.fight_counts(7), [3, 4, 4, 5, 6, 6, 7])
        self.assertEqual(campaign.fight_counts(1), [3])
        self.assertEqual([campaign.stage_stars(i, 7) for i in range(7)], [10, 17, 23, 30, 37, 43, 50])
        self.assertEqual(campaign.MAX_STARS, 15, "four legends win it")

    def test_crowd_favourites_get_arena_stars(self) -> None:
        self.assertEqual(campaign.arena_stars(None), 0)
        self.assertEqual(campaign.arena_stars(1), 0)
        self.assertEqual(campaign.arena_stars(7 / 3), 1)
        self.assertEqual(campaign.arena_stars(17 / 3), 2)

    def test_a_fight_every_hero_meets_every_challenger(self) -> None:
        sam = foe("s", "forest", "sam", boost=1, rating=7 / 3)
        kim = foe("k", "forest", "kim")
        heroes = [hero("r", "robin", rules.Rarity.LEGEND), hero("a", "alex", rules.Rarity.LEGEND)]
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
        slain = campaign.fight([sam], [adventurer, legend, robin], RATES, Ability.GIANT_SLAYER)
        self.assertEqual(slain.fighter_ability, [0, -4, 0], "the first legend is ignored")
        self.assertEqual(slain.fighter_total, 2 + 4)
        self.assertEqual(slain.challenger_extra, 1)
        team = [legend, adventurer, basic]
        self.assertEqual(campaign.fight([sam], team, RATES, Ability.MIMIC).boss_ability, 1)
        self.assertEqual(campaign.fight([sam], team, RATES, Ability.CROWD).boss_ability, 3)
        self.assertEqual(campaign.fight([sam], [legend, robin], RATES, Ability.LEGEND_HUNTER).boss_ability, 4)
        home = campaign.fight([sam], [hero("s", "sam", rules.Rarity.HERO), basic], RATES, Ability.HOME_TURF)
        self.assertEqual(home.boss_ability, 1)
        shielded = campaign.fight([sam], [robin], RATES, Ability.SHIELD)
        self.assertEqual((shielded.fighter_extra, shielded.challenger_extra), ([0], 1))
        self.assertEqual(campaign.fight([sam], team, RATES).boss_ability, 0)

    def test_a_team_and_the_heroes_of_an_attempt(self) -> None:
        stage = campaign.Stage(1, "forest", "Test", [["s"], ["s"]], [], Ability.SHIELD, Twist.LONE_WOLF, 4)
        legend = hero("l", "alex", rules.Rarity.LEGEND)
        twin = hero("b", "alex", rules.Rarity.BASIC)
        self.assertEqual(campaign.problem(stage, [], set(), [legend, twin]), "Pick fighters of different players.")
        self.assertIsNone(campaign.problem(stage, [], set(), [legend]))
        self.assertEqual(campaign.problem(stage, [], {"l"}, [legend]), "Each hero fights once per stage.")
        lost = [{"heroes": ["l"], "won": False}]
        self.assertEqual(campaign.problem(stage, lost, {"l"}, [twin]), "This attempt is over: try the stage again.")
        done = [{"heroes": ["l"], "won": True}] * 2
        self.assertEqual(campaign.problem(stage, done, set(), [twin]), "Every fight of this stage is won.")

    def test_medals(self) -> None:
        sam = foe("s", "forest", "sam", boost=1)
        stage = campaign.Stage(1, "forest", "Test", [["s"], ["s"]], [], Ability.SHIELD, Twist.LONE_WOLF, 4)
        exact_team = [hero("a", "alex", rules.Rarity.ADVENTURER), hero("k", "kim", rules.Rarity.HERO)]
        exact = ([sam], exact_team, campaign.fight([sam], exact_team, RATES))
        self.assertEqual(exact[2].fighter_total, exact[2].challenger_total + 1)
        self.assertEqual(campaign.medals(stage, [exact, exact]), {Medal.PHOTO_FINISH, Medal.THRIFTY})
        lone_team = [hero("l", "alex", rules.Rarity.LEGEND)]
        lone = ([sam], lone_team, campaign.fight([sam], lone_team, RATES))
        self.assertIn(Medal.TWIST, campaign.medals(stage, [exact, lone]))
        self.assertEqual([m.stars for m in Medal], [1, 2, 3])

    def generate(self) -> campaign.World:
        foes = [
            *(foe(f"forest{i}", "forest", PLAYERS[i % 5], boost=4) for i in range(6)),
            *(foe(f"beach{i}", "beach", PLAYERS[i]) for i in range(3)),
            foe("snow0", "snow", boost=1),
        ]
        ratings = {"forest1": 4.0, "forest2": 2.0, "forest4": 9.0}
        foes = [Foe(f.id, f.subject, f.theme, f.stars, ratings.get(f.id)) for f in foes]
        return campaign.generate(foes, [], seed="world")

    def test_a_world_every_theme_easiest_first_more_stars_stage_by_stage(self) -> None:
        world = self.generate()
        self.assertEqual({s.theme for s in world.stages}, {t.value for t in rules.Theme})
        self.assertEqual(world.stages[0].theme, "beach")
        self.assertEqual(world.stages[-1].theme, "forest")
        self.assertEqual([len(s.fights) for s in world.stages], campaign.fight_counts(7))
        stars = {
            f.id: f.total
            for f in [
                *(foe(f"forest{i}", "forest", boost=4) for i in range(6)),
                *(foe(f"beach{i}", "beach") for i in range(3)),
                foe("snow0", "snow", boost=1),
            ]
        }
        stars["forest1"] += 1
        stars["forest4"] += 2
        for i, stage in enumerate(world.stages):
            totals = [sum(stars[id] for id in fight) for fight in stage.fights]
            self.assertEqual(totals, sorted(totals), "weakest first, the boss last")
            total = sum(totals)
            self.assertTrue(
                total >= campaign.stage_stars(i, 7) or total + 3 > campaign.LAST_STAGE_STARS,
                f"{stage.theme}: {total}",
            )
            self.assertLessEqual(total, campaign.LAST_STAGE_STARS)
            for fight in stage.fights:
                self.assertLessEqual(len(fight), campaign.MAX_CHALLENGERS)
                self.assertLessEqual(sum(stars[id] for id in fight), campaign.MAX_STARS)
            self.assertLessEqual(totals[-1], stage.ability.max_boss_stars, "a boss it can be beaten under")
            leads = [fight[0] for fight in stage.fights]
            self.assertEqual(len(set(leads)), len(leads), "10 challengers for at most 7 fights")
        self.assertEqual({id for f in world.stages[0].fights for id in f[:1]}, {"beach0", "beach1", "beach2"})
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
        self.assertEqual([s.theme for s in world.stages], ["snow", "castle"], "easiest first")
        self.assertEqual([s.number for s in world.stages], [1, 2])
        self.assertEqual([len(s.fights) for s in world.stages], campaign.fight_counts(2))
        self.assertTrue(world.stages[1].fights, "castle has no challengers of its own: it borrows")

    def test_net_win_rates_against_a_full_team(self) -> None:
        # Sam beats everyone; Robin and Jo beat Kim.
        rates = [
            WinRate(player=a, against=b, matchups=4, wins=4, voters=3)
            for a, b in [("sam", "robin"), ("sam", "kim"), ("sam", "jo"), ("robin", "kim"), ("jo", "kim")]
        ]
        net = campaign.net_win_rates(rates)
        # Sam: +3 over 4 players, for each of 4 heroes.
        self.assertEqual(net, {"sam": 3.0, "robin": 0.0, "jo": 0.0, "kim": -3.0})
        self.assertEqual(campaign.effective_stars(foe("s", "forest", "sam"), net), 6.0)
        self.assertEqual(campaign.effective_stars(foe("a", "forest", "alex"), net), 3.0, "no win rates")
        self.assertEqual(campaign.net_win_rates([]), {})

    def test_win_rates_order_the_fights_and_the_stages(self) -> None:
        rates = [
            WinRate(player=a, against=b, matchups=4, wins=4, voters=3)
            for a, b in [("sam", "robin"), ("sam", "kim"), ("sam", "jo"), ("robin", "kim"), ("jo", "kim")]
        ]
        foes = [
            foe("sam0", "castle", "sam"),
            foe("kim0", "castle", "kim", boost=1),
            foe("jo0", "castle", "jo", boost=1),
            foe("robin0", "forest", "robin", boost=1),
        ]
        plain = campaign.generate(foes, [], seed="w", themes=["castle", "forest"])
        self.assertEqual(plain.stages[0].theme, "castle")
        self.assertEqual(plain.stages[0].fights[0], ["sam0"], "the fewest stars first")
        world = campaign.generate(foes, rates, seed="w", themes=["castle", "forest"])
        castle = next(s for s in world.stages if s.theme == "castle")
        self.assertEqual(
            [f[0] for f in castle.fights[:3]],
            ["kim0", "jo0", "sam0"],
            "Sam beats three players: Sam's challenger is the boss, Kim's the easiest",
        )
        sam_only = [foe("sam0", "castle", "sam"), foe("robin0", "forest", "robin", boost=1)]
        self.assertEqual(
            [s.theme for s in campaign.generate(sam_only, [], seed="w", themes=["castle", "forest"]).stages],
            ["castle", "forest"],
        )
        self.assertEqual(
            [s.theme for s in campaign.generate(sam_only, rates, seed="w", themes=["castle", "forest"]).stages],
            ["forest", "castle"],
            "Sam's theme is harder with Sam's win rates, though its challenger has fewer stars",
        )

    def test_a_world_is_the_same_every_time(self) -> None:
        self.assertEqual(self.generate(), self.generate())
        self.assertEqual(campaign.generate([], [], seed="empty").stages, [])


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
        self.assertEqual(len(crowned), 6, "3 weekly heroes and 3 Arena winners")
        foes = campaign_worlds.foes_of(world)
        self.assertEqual(set(foes), {str(r.challenger.id) for r in ranked} - {str(c) for c in crowned})
        fought = {id for s in stages for f in s.fights for id in f}
        self.assertFalse(fought & {str(c) for c in crowned}, "crowned challengers are left out")
        self.assertTrue(fought <= set(foes))
        stars = {str(r.challenger.id): r.stars for r in ranked}
        self.assertTrue(all(f.stars == stars[id] for id, f in foes.items()), "the week's stars")
        self.assertTrue(any(f.rating is not None for f in foes.values()), "the Arena's ratings")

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
                campaign_worlds.fight_themes(server, 7), ["snow", "jungle", "space", "castle"]
            )
            self.assertEqual(campaign_worlds.fight_themes(server, 14), [t.value for t in rules.Theme])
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
            self.assertEqual(campaign_worlds.generate(session, server, 0).data["stages"], [])


class CampaignSharedRulesTests(unittest.TestCase):
    """The campaign's numbers against `shared/rules.json`, which the
    frontend's tests check too."""

    def test_the_shared_rules(self) -> None:
        shared = json.loads((Path(__file__).parents[2] / "shared" / "rules.json").read_text())["campaign"]
        self.assertEqual(
            (
                campaign.MIN_FIGHTS,
                campaign.MAX_FIGHTS,
                campaign.FIRST_STAGE_STARS,
                campaign.LAST_STAGE_STARS,
                campaign.MAX_STARS,
                campaign.MAX_CHALLENGERS,
                campaign.STAGE_PULLS,
                campaign.REWARDS_GIVEN,
            ),
            (
                shared["min_fights"],
                shared["max_fights"],
                shared["first_stage_stars"],
                shared["last_stage_stars"],
                shared["max_fight_stars"],
                shared["max_challengers"],
                shared["stage_pulls"],
                shared["rewards_given"],
            ),
        )
        self.assertEqual([list(f) for f in campaign.FAVOURITES], shared["favourites"])
        self.assertEqual({a.value: a.max_boss_stars for a in Ability}, shared["max_boss_stars"])
        self.assertEqual([m.stars for m in Medal], shared["medal_stars"])


ADMIN_PERMISSIONS = ["read:api", "manage:servers"]


class CampaignApiTests(ArenaTestCase):
    """The campaign's routes, see `app/routers/campaign.py`: only for
    accounts that manage servers for now, without rewards."""

    def admin(self) -> dict[str, str]:
        return bearer(make_token(ADMIN, permissions=ADMIN_PERMISSIONS))

    def campaign(self):
        response = self.client.get(f"/servers/{self.code}/campaign", headers=self.admin())
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def fight(self, stage: int, fighters: list[str], week: int = 7):
        return self.client.post(
            f"/servers/{self.code}/campaign/{week}/stages/{stage}/fights",
            json={"fighter_ids": fighters},
            headers=self.admin(),
        )

    def retry(self, stage: int, week: int = 7):
        return self.client.post(f"/servers/{self.code}/campaign/{week}/stages/{stage}/retry", headers=self.admin())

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

    def test_only_accounts_that_manage_servers(self) -> None:
        response = self.get(f"/servers/{self.code}/campaign")
        self.assertEqual(response.status_code, 403, response.text)
        self.assertEqual(self.campaign(), {"worlds": [], "rewards_given": False}, "no world before its Arena")

    def test_a_world_its_challengers_win_rates_and_stages(self) -> None:
        world = self.to_the_first_world()
        self.assertEqual(world["week"], 7)
        self.assertEqual(len(world["stages"]), 4, "the first week's fight days")
        challengers = {c["ranked"]["character"]["id"]: c for c in world["challengers"]}
        self.assertEqual(len(challengers), 12 - 6, "the week's challengers but the crowned ones")
        for c in challengers.values():
            self.assertEqual(c["arena_stars"], campaign.arena_stars(c["rating"]))
            self.assertIn("boosts", c["ranked"])
        for stage in world["stages"]:
            ids = {id for fight in stage["fights"] for id in fight} | set(stage["gallery"])
            self.assertTrue(ids <= set(challengers))
            self.assertIn(stage["ability"], [a.value for a in Ability])
            self.assertEqual((stage["cleared"], stage["medals"], stage["attempt"]), (False, [], []))
        for rate in world["win_rates"]:
            self.assertEqual(
                rate["extra_stars"],
                rules.win_rate_extra_stars(rate["wins"], rate["matchups"], rate["voters"]),
            )

    def test_a_fight_each_hero_once_a_loss_ends_the_attempt_a_retry_starts_over(self) -> None:
        self.to_the_first_world()
        owned = self.owned()
        self.assertEqual(self.fight(2, owned[:1]).status_code, 409, "stage 2 opens once stage 1 is cleared")
        mine = set(owned)
        stranger = next(
            c["ranked"]["character"]["id"]
            for c in self.campaign()["worlds"][0]["challengers"]
            if c["ranked"]["character"]["id"] not in mine
        )
        self.assertEqual(self.fight(1, [stranger]).status_code, 409, "only characters you own")

        response = self.fight(1, owned[:1])
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        self.assertEqual(result["rewards_given"], False)
        fight = result["fight"]
        stage = result["world"]["stages"][0]
        self.assertEqual(fight["challenger_ids"], stage["fights"][0])
        self.assertEqual([f["character"]["id"] for f in fight["fighters"]], owned[:1])
        self.assertEqual(stage["attempt"], [fight])
        again = self.fight(1, owned[:1])
        self.assertEqual(again.status_code, 409)
        self.assertIn(
            again.json()["detail"],
            ["Each hero fights once per stage.", "This attempt is over: try the stage again."],
        )

        retried = self.retry(1)
        self.assertEqual(retried.status_code, 200, retried.text)
        self.assertEqual(retried.json()["stages"][0]["attempt"], [])

    def test_a_clear_records_medals_but_gives_no_pulls_or_stars_yet(self) -> None:
        world = self.to_the_first_world()
        stage = world["stages"][0]
        owned = self.owned()
        before = self.get(f"/servers/{self.code}/gacha").json()
        # Every fight won, whoever fights.
        with patch.object(campaign.FightResult, "fighters_win", property(lambda self: True)):
            for i in range(len(stage["fights"])):
                response = self.fight(1, owned[i : i + 1])
                self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        self.assertTrue(result["cleared"])
        self.assertEqual(result["pulls"], campaign.STAGE_PULLS, "a first clear's pull")
        self.assertIn(Medal.THRIFTY.value, result["medals"], "one hero a fight")
        after = self.get(f"/servers/{self.code}/gacha").json()
        self.assertEqual(
            (after["tickets"], after["stars"]),
            (before["tickets"], before["stars"]),
            "recorded, not given out yet",
        )
        cleared = result["world"]["stages"][0]
        self.assertEqual((cleared["cleared"], cleared["attempt"]), (True, []))
        self.assertEqual(cleared["medals"], sorted(result["medals"]))
        self.assertEqual(self.fight(2, owned[:1]).status_code, 200, "stage 2 is open")
