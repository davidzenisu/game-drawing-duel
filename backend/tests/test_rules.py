"""Checks the rules against `shared/rules.json`, which the frontend's tests
check its own implementation against too."""

import json
import random
from pathlib import Path

from app import rules
from tests.helpers import SeededTestCase

SHARED = json.loads(
    (Path(__file__).resolve().parents[2] / "shared" / "rules.json").read_text()
)


def _subjects(count: int, assign) -> list[list[int]]:
    return [[a.subject for a in assign(count, artist)] for artist in range(count)]


class SharedRulesTest(SeededTestCase):
    def test_limits(self):
        self.assertEqual(rules.MIN_PLAYERS, SHARED["players"]["min"])
        self.assertEqual(rules.MAX_PLAYERS, SHARED["players"]["max"])
        self.assertEqual(rules.SERVER_CODE_LENGTH, SHARED["server_code_length"])
        self.assertEqual(rules.MAX_SERVERS, SHARED["max_servers"])
        self.assertEqual(rules.MAX_TITLE_LENGTH, SHARED["max_title_length"])

    def test_seasons(self):
        seasons = SHARED["seasons"]
        self.assertEqual(rules.SEASON_WEEKS, seasons["weeks"])
        self.assertEqual(rules.SEASON_RECAP_PULLS, seasons["recap_pulls"])
        for season, first, last in seasons["week_cases"]:
            with self.subTest(season=season):
                weeks = rules.season_weeks(season)
                self.assertEqual((weeks[0], weeks[-1]), (first, last))
                self.assertTrue(all(rules.season_of(w) == season for w in weeks))
        for week, season in seasons["cases"]:
            self.assertEqual(rules.season_of(week), season, week)

    def test_rarities(self):
        self.assertEqual(
            [r.value for r in rules.Rarity], [r["name"] for r in SHARED["rarities"]]
        )
        self.assertEqual(
            [r.stars for r in rules.Rarity], [r["stars"] for r in SHARED["rarities"]]
        )

    def test_an_uncrowned_challenger_and_its_campaign_role_show_as_heroes(self):
        self.assertEqual(rules.card_rarity("legend"), "legend")
        self.assertEqual(rules.card_rarity("hero"), "hero")
        self.assertNotIn(rules.CHALLENGER, set(rules.Rarity), "never in the pool")
        for stored in (rules.CHALLENGER, "boss", "enemy", "dud"):
            self.assertEqual(rules.card_rarity(stored), "hero")

    def test_setup_prompts(self):
        self.assertEqual(
            [
                {
                    "name": p.value,
                    "rarity": p.rarity.value,
                    "based_on": p.based_on and p.based_on.value,
                }
                for p in rules.SetupPrompt
            ],
            SHARED["setup_prompts"],
        )

    def test_setup_plans(self):
        self.assertEqual(
            {
                str(n): [p.value for p in rules.prompts_for(n)]
                for n in range(rules.MIN_PLAYERS, rules.MAX_PLAYERS + 1)
            },
            SHARED["setup_plans"],
        )
        self.assertEqual([p.value for p in rules.TEST_PROMPTS], SHARED["test_setup"])

    def test_unsupported_player_counts(self):
        for count in (rules.MIN_PLAYERS - 1, rules.MAX_PLAYERS + 1):
            with self.assertRaises(ValueError):
                rules.prompts_for(count)

    def test_assignments(self):
        for count, expected in SHARED["assignments"].items():
            with self.subTest(players=count):
                self.assertEqual(_subjects(int(count), rules.assignments_for), expected)

    def test_test_session_subjects_are_random_other_players(self):
        rng = random.Random(1)
        for count in range(rules.MIN_PLAYERS, rules.MAX_PLAYERS + 1):
            seen = set()
            for artist in range(count):
                for _ in range(20):
                    planned = rules.test_assignments_for(count, artist, rng)
                    self.assertEqual(
                        [a.prompt.value for a in planned], SHARED["test_setup"]
                    )
                    subjects = [a.subject for a in planned]
                    self.assertEqual(len(set(subjects)), len(subjects))
                    self.assertNotIn(artist, subjects)
                    seen.update(subjects)
            self.assertEqual(seen, set(range(count)), "everyone can be drawn")

    def test_upgrades(self):
        self.assertEqual(
            {r.value: [e.value for e in p] for r, p in rules.UPGRADE_PATHS.items()},
            SHARED["upgrades"]["paths"],
        )
        self.assertEqual(
            [e.value for e in rules.Element], SHARED["upgrades"]["elements"]
        )
        self.assertEqual(
            {r.value: list(c) for r, c in rules.UPGRADE_COSTS.items()},
            SHARED["upgrades"]["costs"],
        )
        for rarity, path in rules.UPGRADE_PATHS.items():
            costs = rules.UPGRADE_COSTS[rarity]
            self.assertEqual(len(costs), len(path), rarity)
            self.assertEqual(list(costs), sorted(costs), "never cheaper later")

    def test_speed(self):
        speed = SHARED["speed"]
        self.assertEqual(rules.SPEED_SETUP_SECONDS, speed["setup_seconds"])
        self.assertEqual(list(rules.SPEED_DAY_SECONDS), speed["day_seconds"])
        self.assertEqual(rules.SPEED_LAST_PROMPT_DAY, speed["last_prompt_day"])
        for count in range(rules.MIN_PLAYERS, rules.MAX_PLAYERS + 1):
            self.assertEqual(
                [p.value for p in rules.speed_prompts_for(count)],
                speed["setup"][str(count)],
            )
            drawn = [
                (a.prompt, a.subject)
                for artist in range(count)
                for a in rules.speed_assignments_for(count, artist)
            ]
            # Everyone is drawn twice: once as a basic, once as another.
            for subject in range(count):
                prompts = [p for p, s in drawn if s == subject]
                self.assertEqual(len(prompts), 2, (count, subject))
                self.assertIn(rules.SetupPrompt.BASIC, prompts)
            self.assertNotIn(
                rules.SetupPrompt.ALTER, [p for p, _ in drawn], "no alter to base on"
            )

    def test_themes(self):
        themes = SHARED["themes"]
        self.assertEqual(
            [[t.value for t in season] for season in rules.SEASON_THEMES],
            themes["seasons"],
        )
        self.assertEqual(
            [t.value for t in rules.Theme],
            [t for season in themes["seasons"] for t in season],
        )
        for season, weekday, theme in themes["cases"]:
            with self.subTest(season=season, weekday=weekday):
                self.assertEqual(rules.season_theme(season, weekday).value, theme)
        for day, weekday, theme in themes["speed_cases"]:
            with self.subTest(day=day, weekday=weekday):
                self.assertEqual(rules.speed_theme(day, weekday).value, theme)
        self.assertEqual(
            {p.value for p in rules.HintPool} - {rules.HintPool.CHRISTMAS.value},
            {t.value for t in rules.Theme},
        )

    def test_fights(self):
        fights = SHARED["fights"]
        self.assertEqual(rules.MAX_FIGHTERS, fights["max_fighters"])
        self.assertEqual(rules.CHALLENGER_STARS, fights["challenger_stars"])
        self.assertEqual(rules.UNWINNABLE_STARS, fights["unwinnable_stars"])
        self.assertEqual(rules.MAX_ONE_MORE, fights["max_one_more"])
        for boost_stars, unwinnable in fights["unwinnable_cases"]:
            self.assertEqual(rules.unwinnable(boost_stars), unwinnable, boost_stars)
        self.assertEqual(rules.VICTORY_STARS_MAX, fights["victory_stars_max"])
        for fighter_total, challenger_total, stars in fights["victory_stars_cases"]:
            self.assertEqual(
                rules.victory_stars(fighter_total, challenger_total),
                stars,
                (fighter_total, challenger_total),
            )
        self.assertEqual(
            {r.value: days for r, days in rules.REST_DAYS.items()}, fights["rest_days"]
        )
        for team, boost_stars, fighters_win in fights["cases"]:
            self.assertEqual(
                rules.fighters_win(
                    rules.team_stars([rules.Rarity(r) for r in team]), boost_stars
                ),
                fighters_win,
                (team, boost_stars),
            )

    def test_win_rates(self):
        win_rates = SHARED["win_rates"]
        self.assertEqual(
            rules.WIN_RATE_MATCHUPS_PER_VOTER, win_rates["matchups_per_voter"]
        )
        self.assertEqual(rules.WIN_RATE_MIN_VOTERS, win_rates["min_voters"])
        self.assertEqual(rules.WIN_RATE_CONFIDENCE, win_rates["confidence"])
        self.assertEqual(rules.WIN_RATE_EXTRA_STARS, win_rates["extra_stars"])
        for matchups, needed in enumerate(win_rates["wins_needed"]):
            self.assertEqual(rules.win_rate_wins_needed(matchups), needed, matchups)
        for wins, matchups, voters, extra_stars in win_rates["cases"]:
            self.assertEqual(
                rules.win_rate_extra_stars(wins, matchups, voters),
                extra_stars,
                (wins, matchups, voters),
            )
        # 3 of 4 leaves it 81% sure, 4 of 4 97%.
        self.assertEqual(rules.win_rate_extra_stars(3, 4, 3), 0)
        self.assertEqual(rules.win_rate_extra_stars(4, 4, 3), 1)
        self.assertTrue(
            rules.fighters_win(4, 1, fighter_extra_stars=1),
            "the fighters' extra stars count",
        )
        self.assertFalse(rules.fighters_win(5, 1, challenger_extra_stars=1))

    def test_boost(self):
        boost = SHARED["boost"]
        self.assertEqual(rules.BOOST_CHALLENGERS, boost["challengers"])
        self.assertEqual(rules.BOOST_STARS, boost["stars"])
        balance = boost["balance"]
        self.assertEqual(rules.BOOST_BALANCE_MIN_FIGHTS, balance["min_fights"])
        self.assertEqual([list(t) for t in rules.BOOST_BALANCE_MORE], balance["more"])
        self.assertEqual([list(t) for t in rules.BOOST_BALANCE_FEWER], balance["fewer"])
        self.assertEqual(
            (rules.BOOST_MIN_STARS, rules.BOOST_MAX_STARS),
            (balance["min_stars"], balance["max_stars"]),
        )
        for hero_wins, fights, step in balance["cases"]:
            self.assertEqual(
                rules.boost_balance_step(hero_wins, fights), step, (hero_wins, fights)
            )
        for previous, step, stars in balance["weeks"]:
            self.assertEqual(
                rules.balanced_boost_stars(previous, step), stars, (previous, step)
            )

    def test_finale(self):
        finale = SHARED["finale"]
        self.assertEqual([r.value for r in rules.FINALE_RARITIES], finale["rarities"])
        for ranked, order in finale["cases"]:
            self.assertEqual(
                rules.finale_order([rules.FinaleEntry(*r) for r in ranked]),
                order,
                ranked,
            )

    def test_arena(self):
        arena = SHARED["arena"]
        self.assertEqual([r.value for r in rules.ARENA_RARITIES], arena["rarities"])
        self.assertEqual(rules.ARENA_PACK, arena["pack"])
        self.assertEqual(rules.ARENA_PACK_STARS, arena["pack_stars"])
        self.assertEqual(rules.ARENA_PRIOR_DRAWS, arena["prior_draws"])
        self.assertEqual(rules.ARENA_MIN_MATCHUPS, arena["min_matchups"])
        for pairs_left, days_left, cap in arena["cap_cases"]:
            self.assertEqual(
                rules.arena_daily_cap(pairs_left, days_left),
                cap,
                (pairs_left, days_left),
            )
        for count, votes, order in arena["order_cases"]:
            self.assertEqual(
                rules.arena_order(count, [tuple(v) for v in votes]), order, votes
            )

    def test_arena_votes_order_doesnt_matter(self):
        votes = [(0, 1, 1), (1, 2, 1), (2, 0, 0.5), (0, 3, 0), (3, 1, 1)]
        for a, b in zip(
            rules.arena_ratings(4, votes), rules.arena_ratings(4, votes[::-1])
        ):
            self.assertAlmostEqual(a, b, places=9)

    def test_arena_voter_weight(self):
        cap = rules.ARENA_VOTER_WEIGHT_CAP
        self.assertEqual(rules.arena_voter_weight(1), 1)
        self.assertEqual(rules.arena_voter_weight(cap), 1)
        self.assertAlmostEqual(rules.arena_voter_weight(cap * 10), 0.1)
        self.assertAlmostEqual(rules.arena_voter_weight(700) * 700, cap)

    def test_arena_weighted_votes_count_their_weight(self):
        votes = [(0, 1, 1), (1, 2, 1), (2, 0, 0.5), (0, 3, 0), (3, 1, 1)]
        # Every vote twice at half the weight rates as every vote once.
        for a, b in zip(
            rules.arena_ratings(4, votes),
            rules.arena_ratings(4, votes * 2, weights=[0.5] * (len(votes) * 2)),
        ):
            self.assertAlmostEqual(a, b, places=9)
        # Weights of 1 rate as without weights.
        self.assertEqual(
            rules.arena_ratings(4, votes),
            rules.arena_ratings(4, votes, weights=[1.0] * len(votes)),
        )

    def test_arena_opponents(self):
        # 0 beat 1 twice and drew with 2; 1 beat 2; 3 met nobody.
        votes = [(0, 1, 1), (1, 0, 0), (0, 2, 0.5), (1, 2, 1)]
        shares = [2.5 / 3, 1 / 3, 0.25]
        expected = [
            (shares[1] * 2 + shares[2]) / 3,
            (shares[0] * 2 + shares[2]) / 3,
            (shares[0] + shares[1]) / 2,
        ]
        opponents = rules.arena_opponents(4, votes)
        for got, want in zip(opponents, expected):
            self.assertAlmostEqual(got, want, places=9)
        self.assertIsNone(opponents[3], "no matchups")

    def test_stars(self):
        stars = SHARED["stars"]
        self.assertEqual(rules.STARS_FOR_PROMPT, stars["prompt"])
        self.assertEqual(rules.STARS_FOR_CHALLENGER, stars["challenger"])
        self.assertEqual(rules.STARS_PER_PULL, stars["pull_price"])
        self.assertEqual(
            list(rules.CHALLENGER_RETRY_STARS), stars["challenger_retries"]
        )
        self.assertEqual(rules.STARS_FOR_WEEK_STAT, stars["week_stat"])
        self.assertEqual(rules.ADDICT_ROUND_WEEKS, stars["addict_round_weeks"])
        self.assertEqual(rules.STARS_FOR_LEAST_PICKED, stars["least_picked"])
        self.assertEqual(rules.LEAST_PICKED_MAX, stars["least_picked_max"])
        for picks, expected in stars["least_picked_cases"]:
            self.assertEqual(rules.least_picked(picks), expected, picks)

    def test_achievements(self):
        achievements = SHARED["achievements"]
        self.assertEqual(
            {str(n): s for n, s in rules.ACHIEVEMENT_PLAYER_STARS.items()},
            achievements["player_stars"],
        )
        self.assertEqual(
            {r.value: s for r, s in rules.ACHIEVEMENT_RARITY_STARS.items()},
            achievements["rarity_stars"],
        )
        self.assertEqual(list(rules.ACHIEVEMENT_WINS), achievements["wins"])
        self.assertEqual(list(rules.ACHIEVEMENT_STREAKS), achievements["streaks"])
        self.assertEqual(
            list(rules.ACHIEVEMENT_CLOSE_CALLS), achievements["close_calls"]
        )
        self.assertEqual(list(rules.ACHIEVEMENT_SLAYER), achievements["slayer"])
        self.assertEqual(rules.ACHIEVEMENT_FIGHT_STARS, achievements["fight_stars"])
        self.assertEqual(
            rules.ACHIEVEMENT_SPEED_MAX_GOAL, achievements["speed_max_goal"]
        )
        # Every player count gets a reward.
        players = SHARED["players"]
        self.assertEqual(
            set(rules.ACHIEVEMENT_PLAYER_STARS),
            set(range(players["min"], players["max"] + 1)),
        )

    def test_hurry(self):
        hurry = SHARED["hurry"]
        self.assertEqual(rules.HURRY_CUT_SECONDS, hurry["cut_seconds"])
        self.assertEqual(rules.HURRY_MESSAGE_MAX_LENGTH, hurry["message_max_length"])
        self.assertEqual(
            rules.CHALLENGER_DRAW_SECONDS, SHARED["challenger_draw_seconds"]
        )
        self.assertEqual(
            (rules.HURRY_FIRST_LEFT_SECONDS, rules.HURRY_LAST_LEFT_SECONDS),
            (hurry["first_left_seconds"], hurry["last_left_seconds"]),
        )
        for jitters, hits in hurry["cases"]:
            for got, expected in zip(rules.hurry_hits(jitters), hits, strict=True):
                self.assertAlmostEqual(got, expected, places=6, msg=jitters)
