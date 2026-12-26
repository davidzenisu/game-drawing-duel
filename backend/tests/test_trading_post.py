import json
import random
import uuid
from dataclasses import replace
from datetime import UTC, datetime
from pathlib import Path
from unittest import mock

from sqlalchemy import delete, event, func, select

from app import (
    album,
    arena,
    armies,
    campaign,
    campaign_worlds,
    days,
    finale,
    pulls,
    rules,
    trading_post,
)
from app.models import (
    CallToArms,
    CampaignProgress,
    CampaignWorld,
    Card,
    Character,
    Player,
    Pull,
    Recruit,
    Server,
    ServerSeat,
    WeeklyHero,
)
from tests.helpers import SeededTestCase, bearer, make_token
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, ROBIN, FightTestCase


class CardRuleTests(SeededTestCase):
    """The cards' rarities, see `app/rules.py`."""

    def test_a_card_s_rarity_is_its_type(self) -> None:
        self.assertEqual(rules.card_tier(campaign.Role.DUD), rules.CardRarity.DUD)
        self.assertEqual(rules.card_tier(campaign.Role.ENEMY), rules.CardRarity.ENEMY)
        self.assertEqual(rules.card_tier(campaign.Role.BOSS), rules.CardRarity.BOSS)
        self.assertEqual(
            list(rules.CardRarity), [r for r in reversed(campaign.Role)], "rarest last"
        )

    def test_a_week_reaches_the_trading_post_a_week_after_its_world(self) -> None:
        # Week 7's Arena runs to day 14, its world opens on day 15.
        self.assertEqual(trading_post.opens_on(7), 22)

    def test_a_pack_holds_the_newest_world_s_cards_the_more_stars_the_rarer(
        self,
    ) -> None:
        def cards(week: int, stars: list[int]) -> list[trading_post.Drawn]:
            return [
                trading_post.Drawn(week=week, character_id=uuid.uuid4(), stars=s)
                for s in stars
            ]

        newest = cards(21, [3, 3, 6, 12])
        older = cards(7, [3] * 10) + cards(14, [4] * 10)
        rng = random.Random(546)
        packs = [trading_post.draw_pack(older + newest, rng) for _ in range(3000)]
        self.assertTrue(all(len(p) == rules.CARD_PACK_SIZE for p in packs))
        drawn = [c for p in packs for c in p]
        self.assertTrue(all(c.week == 21 for c in drawn), "only the newest world")
        # Weights 1/3, 1/3, 1/6 and 1/12, out of 11/12: a 12 star card a
        # quarter as likely as a 3 star one.
        by_stars = {
            stars: sum(c.stars == stars for c in drawn) / len(drawn)
            for stars in (3, 6, 12)
        }
        self.assertAlmostEqual(by_stars[3], 8 / 11, delta=0.02)
        self.assertAlmostEqual(by_stars[6], 2 / 11, delta=0.02)
        self.assertAlmostEqual(by_stars[12], 1 / 11, delta=0.02)
        self.assertGreaterEqual(
            {sum(c.stars == 3 for c in p) for p in packs},
            set(range(rules.CARD_PACK_SIZE + 1)),
            "each card on its own: from none to all of a pack",
        )

    def test_a_card_s_weight_is_one_over_its_stars(self) -> None:
        self.assertEqual(trading_post.card_weight(4), 0.25)
        self.assertEqual(trading_post.card_weight(0), 1, "never divides by zero")


def player(subject: str = ADMIN) -> dict[str, str]:
    return bearer(make_token(subject))


class TradingPostTestCase(ArenaTestCase):
    """The helpers of the tests around the Trading Post, without tests: a
    subclass would run them again."""

    def trading_post(self, subject: str = ADMIN) -> dict:
        response = self.client.get(
            f"/servers/{self.code}/trading-post", headers=player(subject)
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def status(self, subject: str = ADMIN) -> dict:
        response = self.client.get(
            f"/servers/{self.code}/trading-post/status", headers=player(subject)
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def open_pack(self, subject: str = ADMIN):
        return self.client.post(
            f"/servers/{self.code}/trading-post/pack", headers=player(subject)
        )

    def two_weeks_drawn(self) -> None:
        """Day 12, with challengers in week 1 too, so its world has cards."""
        self.play_once(self._play_two_weeks_drawn)

    def _play_two_weeks_drawn(self) -> None:
        self.go_to_day(8)
        for _ in range(4):
            self.draw_challengers()
            self.next_day()

    def server(self, session) -> Server:
        return session.scalar(select(Server).where(Server.code == self.code))

    def seat_of(self, session, subject: str) -> ServerSeat:
        return session.scalar(
            select(ServerSeat)
            .join(Player, Player.id == ServerSeat.player_id)
            .join(Server, Server.id == ServerSeat.server_id)
            .where(Server.code == self.code, Player.auth0_id == subject)
        )

    def send(self, call_id: str, card_ids: list[str], subject: str = ADMIN):
        return self.client.post(
            f"/servers/{self.code}/trading-post/calls/{call_id}/army",
            headers=player(subject),
            json={"card_ids": card_ids},
        )

    def give(self, subject: str, character_ids: list[str], week: int = 7) -> list[str]:
        """Gives `subject` a card of each of `character_ids`."""
        with self.session_factory() as session:
            seat = self.seat_of(session, subject)
            # Each in a pack of its own, after those it has (used up or not).
            first = (
                session.scalar(
                    select(func.max(Card.day)).where(Card.seat_id == seat.id)
                )
                or 99
            ) + 1
            cards = [
                Card(
                    seat_id=seat.id,
                    owner_id=seat.id,
                    character_id=uuid.UUID(id),
                    week=week,
                    day=first + i,
                    slot=0,
                )
                for i, id in enumerate(character_ids)
            ]
            session.add_all(cards)
            session.commit()
            return [str(c.id) for c in cards]

    def album(self, subject: str = ADMIN) -> list[dict]:
        response = self.client.get(
            f"/servers/{self.code}/trading-post/album", headers=player(subject)
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()["entries"]


class TradingPostApiTests(TradingPostTestCase):
    """The Trading Post's routes, see `app/routers/trading_post.py`."""

    def test_for_every_player_calls_to_arms_included(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        self.assertEqual(self.status()["packs"], 1)
        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(len(response.json()["opened"]), rules.CARD_PACK_SIZE)
        self.assertNotEqual(response.json()["calls"], [], "for everyone")
        self.assertNotEqual(self.trading_post()["calls"], [])
        self.assertNotIn("trading_post", self.today(), "the day doesn't tell")

    def test_closed_until_the_first_week_reaches_it(self) -> None:
        self.to_the_first_world()
        status = self.status()
        self.assertEqual(
            status,
            {
                "opens_on": 22,
                "open": False,
                "pack_ready": False,
                "packs": 0,
                "pack_week": None,
                "pack_weeks": [],
                "medal_packs": 0,
                "next_calls_week": 7,
                "next_calls_on": 22,
                "trade_offers": 0,
                "accepted_trades": [],
            },
        )
        self.assertEqual(self.trading_post()["cards"], [])
        response = self.open_pack()
        self.assertEqual(response.status_code, 409)
        self.assertIn("isn't open yet", response.json()["detail"])

    def test_each_world_is_read_once_per_process(self) -> None:
        # Every Trading Post request, the status with every app start
        # included, used to read every world's data, some of them five
        # times (#610).
        paths = [
            "trading-post/status",
            "trading-post",
            "trading-post/album",
            "trading-post/trades",
            "campaign",
        ]
        reads: list[str] = []

        def count(conn, cursor, statement, *args) -> None:
            if "campaign_world.data" in statement:
                reads.append(statement)

        def answers() -> list:
            responses = [self.get(f"/servers/{self.code}/{path}") for path in paths]
            self.assertEqual([r.status_code for r in responses], [200] * len(paths))
            return [r.json() for r in responses]

        def saved_worlds() -> int:
            with self.session_factory() as session:
                return session.scalar(select(func.count(CampaignWorld.id)))

        self.to_the_first_world()
        self.go_to_day(22)
        answers()  # Settles what there is to.
        event.listen(self.engine, "before_cursor_execute", count)
        try:
            campaign_worlds._kept.clear()
            first = answers()
            self.assertEqual(len(reads), 1, "a new process reads them, once")
            self.assertEqual(answers(), first, "the same from memory")
            self.assertEqual(len(reads), 1)
            before = saved_worlds()
            # A new week's world: only that one is read.
            self.go_to_day(29)
            reads.clear()
            answers()
            self.assertEqual(saved_worlds(), before + 1)
            self.assertLessEqual(len(reads), 1)
        finally:
            event.remove(self.engine, "before_cursor_execute", count)

    def test_a_pack_of_the_week_s_challengers_a_day(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        self.assertEqual(
            self.status(),
            {
                "opens_on": 22,
                "open": True,
                "pack_ready": True,
                "packs": 1,
                "pack_week": 7,
                "pack_weeks": [7],
                "medal_packs": 0,
                # Nobody drew in week 1: its world has no heroes to call.
                "next_calls_week": None,
                "next_calls_on": None,
                "trade_offers": 0,
                "accepted_trades": [],
            },
        )

        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        opened = body["opened"]
        self.assertEqual(len(opened), rules.CARD_PACK_SIZE)
        self.assertEqual(body["cards"], opened, "your only cards")
        self.assertFalse(body["status"]["pack_ready"])
        self.assertEqual(body["status"]["packs"], 0)

        with self.session_factory() as session:
            world = session.scalar(select(CampaignWorld).where(CampaignWorld.week == 7))
            roles = campaign.roles(world.data)
            foes = campaign_worlds.foes_of(world)
            server = session.get(Server, world.server_id)
            numbers = {
                str(e.character.id): (e.season, e.number)
                for e in album.entries(session, server, 22)
                if e.kind == album.Kind.CARD
            }
        for card in opened:
            id = card["character"]["id"]
            self.assertIn(id, foes, "a challenger of the world, never a crowned one")
            self.assertEqual(card["week"], 7)
            self.assertEqual(card["day"], 22)
            self.assertEqual(card["role"], roles[id].value)
            self.assertEqual(card["stars"], foes[id].total)
            self.assertEqual(card["rarity"], roles[id].value)
            self.assertEqual(
                card["character"]["rarity"], "hero", "shown as a challenger"
            )
            self.assertEqual(
                (card["season"], card["number"]), numbers[id], "its number in the album"
            )
            self.assertEqual(
                card["boost_stars"], foes[id].stars - rules.CHALLENGER_STARS
            )
            self.assertEqual(card["arena_stars"], foes[id].arena_stars)

        again = self.open_pack()
        self.assertEqual(again.status_code, 409, "once a day")
        self.assertFalse(self.status()["pack_ready"])
        self.assertTrue(self.status(ROBIN)["pack_ready"], "everyone has their own")

        self.next_day()
        self.assertTrue(self.status()["pack_ready"], "a new one the next day")
        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        cards = response.json()["cards"]
        self.assertEqual(len(cards), 2 * rules.CARD_PACK_SIZE)
        self.assertEqual(
            [c["day"] for c in cards[: rules.CARD_PACK_SIZE]],
            [23] * rules.CARD_PACK_SIZE,
            "newest first",
        )

    def test_a_pack_waits_5_days_and_the_oldest_opens_first(self) -> None:
        self.to_the_first_world()
        self.go_to_day(25)
        status = self.status()
        self.assertEqual(
            (status["packs"], status["pack_ready"]), (4, True), "days 22 to 25"
        )
        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertEqual(
            {c["day"] for c in body["opened"]},
            {22},
            "the oldest first, dated its own day",
        )
        self.assertEqual(body["status"]["packs"], 3)

        self.go_to_day(28)
        self.assertEqual(
            self.status()["packs"], 5, "days 24 to 28: day 23's pack is gone"
        )
        self.go_to_day(31)
        self.assertEqual(self.status()["packs"], rules.CARD_PACKS_KEPT, "never more")
        for _ in range(rules.CARD_PACKS_KEPT):
            self.assertEqual(self.open_pack().status_code, 200)
        self.assertEqual(self.status()["packs"], 0)
        again = self.open_pack()
        self.assertEqual(again.status_code, 409)
        self.assertIn("No pack to open", again.json()["detail"])
        with self.session_factory() as session:
            days_opened = sorted({c.day for c in session.scalars(select(Card))})
        self.assertEqual(days_opened, [22, 27, 28, 29, 30, 31])
        self.assertEqual(
            self.status(ROBIN)["packs"], rules.CARD_PACKS_KEPT, "everyone has their own"
        )

    def test_a_pack_stays_opened_once_its_cards_are_used_up(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        self.assertEqual(self.open_pack().status_code, 200)
        call = self.trading_post()["calls"][0]
        # All of its cards sent in an army.
        with self.session_factory() as session:
            row = session.get(CallToArms, uuid.UUID(call["id"]))
            card = session.scalars(select(Card)).first()
            recruit = Recruit(
                seat_id=card.seat_id,
                call_id=row.id,
                character_id=row.character_id,
                cards=[],
                day=22,
            )
            session.add(recruit)
            session.flush()
            for card in session.scalars(select(Card)):
                card.recruit_id = recruit.id
            session.commit()
        self.assertEqual(self.trading_post()["cards"], [], "used up")
        self.assertEqual(self.status()["packs"], 0)
        self.assertEqual(self.open_pack().status_code, 409)

    def test_an_older_pack_keeps_its_own_day_s_world(self) -> None:
        self.two_weeks_drawn()
        # Week 14's cards come on day 29; day 28's pack is still week 7's.
        self.go_to_day(29)
        status = self.status()
        self.assertEqual(status["pack_week"], 14)
        # Days 25 to 29's packs, oldest first.
        self.assertEqual(status["pack_weeks"], [7, 7, 7, 7, 14])
        with self.session_factory() as session:
            weeks = {w.week for w in session.scalars(select(CampaignWorld))}
        self.assertIn(14, weeks)
        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual({c["day"] for c in response.json()["opened"]}, {25})
        self.assertEqual(
            {c["week"] for c in response.json()["opened"]},
            {7},
            "only week 7 had reached it",
        )


class WeekWithoutCardsTests(FightTestCase):
    """Weeks whose world is empty bring no packs and no calls to arms."""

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

    def cards_by_week(self) -> dict[int, int]:
        with self.session_factory() as session:
            return {
                w.week: len(w.data["foes"])
                for w in session.scalars(select(CampaignWorld))
            }

    def status(self) -> dict:
        response = self.get(f"/servers/{self.code}/trading-post/status", ADMIN)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def test_no_packs_before_the_first_week_with_cards(self) -> None:
        # Launched on a Friday: week 0 ends on day 3, before any fight.
        self.launched(9, 23)
        weeks = self.cards_by_week()
        self.assertEqual(weeks[3], 0, "week 0 has no cards")
        self.assertGreater(weeks[10], 0)
        status = self.status()
        self.assertTrue(status["open"])
        self.assertEqual((status["packs"], status["pack_ready"]), (0, False))
        self.assertEqual((status["pack_week"], status["pack_weeks"]), (None, []))
        self.assertEqual((status["next_calls_week"], status["next_calls_on"]), (10, 25))
        response = self.post("trading-post/pack")
        self.assertEqual(response.status_code, 409)
        self.assertIn("No pack to open", response.json()["detail"])

        # The next week's medal packs open meanwhile.
        with self.session_factory() as session:
            world = session.scalar(
                select(CampaignWorld).where(CampaignWorld.week == 10)
            )
            seat = session.scalar(
                select(ServerSeat)
                .join(Player, Player.id == ServerSeat.player_id)
                .where(Player.auth0_id == ADMIN)
            )
            session.add(
                CampaignProgress(
                    world_id=world.id,
                    seat_id=seat.id,
                    stage=1,
                    cleared=True,
                    medals=[m.value for m in campaign.Medal],
                )
            )
            session.commit()
        self.assertEqual(self.status()["pack_weeks"], [10])
        response = self.post("trading-post/pack")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual({c["week"] for c in response.json()["opened"]}, {10})

        self._play_to(25)
        status = self.status()
        self.assertEqual((status["packs"], status["pack_weeks"]), (1, [10]))
        response = self.post("trading-post/pack")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(len(response.json()["opened"]), rules.CARD_PACK_SIZE)
        self.assertEqual({c["day"] for c in response.json()["opened"]}, {25})

    def test_the_campaign_leaves_out_a_world_without_stages(self) -> None:
        self.launched(9, 23)
        self.assertEqual(self.cards_by_week()[3], 0, "saved, but empty")
        response = self.get(f"/servers/{self.code}/campaign", ADMIN)
        self.assertEqual(response.status_code, 200, response.text)
        worlds = response.json()["worlds"]
        self.assertEqual([w["week"] for w in worlds], [10])
        self.assertNotEqual(worlds[0]["stages"], [])

    def test_packs_keep_the_newest_week_that_has_cards(self) -> None:
        # Launched on a Thursday: week 0 ends on day 4, with one day's fights.
        self.launched(8, 26)
        weeks = self.cards_by_week()
        self.assertGreater(weeks[4], 0)
        self.assertEqual(weeks[11], 0, "week 1 has no cards")
        status = self.status()
        self.assertEqual(status["pack_week"], 4)
        self.assertEqual(status["pack_weeks"], [4] * rules.CARD_PACKS_KEPT)
        for _ in range(rules.CARD_PACKS_KEPT):
            response = self.post("trading-post/pack")
            self.assertEqual(response.status_code, 200, response.text)
            self.assertEqual({c["week"] for c in response.json()["opened"]}, {4})


def _card(
    id: str,
    theme: str,
    stars: int,
    role: str = "enemy",
    subject: str = "s1",
    artist: str = "a1",
) -> armies.ArmyCard:
    return armies.ArmyCard(
        id=id,
        theme=theme,
        role=campaign.Role(role),
        stars=stars,
        subject=subject,
        artist=artist,
    )


THEMES = [t.value for t in rules.Theme]


class ArmyRuleTests(SeededTestCase):
    """The armies' rules, see `app/armies.py`."""

    def army(self) -> list[armies.ArmyCard]:
        return [
            _card("boss", THEMES[0], 9, "boss", "s1", "a2"),
            _card("w1", THEMES[1], 4, "enemy", "s2", "a3"),
            _card("w2", THEMES[2], 3, "dud", "s3", "a1"),
            _card("c4", THEMES[3], 8, "enemy", "s4", "a4"),
            _card("c5", THEMES[4], 7, "enemy", "s1", "a5"),
        ]

    def test_a_call_asks_more_of_a_rarer_hero(self) -> None:
        self.assertEqual(rules.ARMY_SIZES, {2: 5, 3: 6, 4: 7})
        # The size times the week's average card stars (6) times its factor.
        self.assertEqual(armies.target(2, [5, 6, 7]), 30)
        self.assertEqual(armies.target(3, [5, 6, 7]), 40)  # 39.6
        self.assertEqual(armies.target(4, [5, 6, 7]), 50)  # 50.4
        self.assertEqual(armies.target(4, [9, 9, 9]), 76)  # 75.6

    def test_an_army_meets_every_rule(self) -> None:
        call = armies.Call(hero_stars=2, size=5, target=31, wanted=("w1", "w2"))
        self.assertEqual(armies.problems(call, self.army()), [])

        self.assertEqual(armies.problems(call, self.army()[:4]), ["size", "stars"])
        weak = armies.Call(hero_stars=2, size=5, target=32, wanted=("w1", "w2"))
        self.assertEqual(armies.problems(weak, self.army()), ["stars"])
        same_theme = [*self.army()[:4], _card("c6", THEMES[0], 7)]
        self.assertEqual(armies.problems(call, same_theme), ["themes"])
        no_boss = [_card("b", THEMES[0], 9), *self.army()[1:]]
        self.assertEqual(armies.problems(call, no_boss), ["boss"])
        other = armies.Call(hero_stars=2, size=5, target=31, wanted=("w1", "w3"))
        self.assertEqual(armies.problems(other, self.army()), ["wanted"])

    def test_an_army_takes_its_hero_s_week_s_cards_only(self) -> None:
        call = armies.Call(hero_stars=2, size=5, target=31, wanted=("w1", "w2"), week=7)
        of_week_7 = [replace(c, week=7) for c in self.army()]
        self.assertEqual(armies.problems(call, of_week_7), [])
        one_newer = [*of_week_7[:4], replace(of_week_7[4], week=14)]
        self.assertEqual(armies.problems(call, one_newer), ["week"])
        hero = armies.Hero(id="hero", stars=2, subject="s1", artist="s0")
        week = [replace(c, week=7) for c in self.pool(5)]
        call = armies.draw(hero, week, [], random.Random(1), week=7)
        self.assertEqual(call.week, 7)
        self.assertIsNotNone(armies.solve(call, week))
        self.assertIsNone(
            armies.draw(
                hero, [replace(c, week=14) for c in week], [], random.Random(1), week=7
            )
        )

    def test_orders(self) -> None:
        Order, ArmyOrder = armies.Order, armies.ArmyOrder

        def unmet(*orders: armies.ArmyOrder) -> list[str]:
            call = armies.Call(hero_stars=4, size=5, target=0, orders=orders)
            return armies.problems(call, self.army())

        # Four players portrayed (s1 twice), five artists.
        self.assertEqual(unmet(ArmyOrder(Order.MANY_FACES, count=4)), [])
        self.assertEqual(unmet(ArmyOrder(Order.MANY_FACES, count=5)), ["many-faces"])
        self.assertEqual(unmet(ArmyOrder(Order.MANY_HANDS, count=5)), [])
        self.assertEqual(unmet(ArmyOrder(Order.RIVAL, seats=("s9", "s4"))), [])
        self.assertEqual(
            unmet(ArmyOrder(Order.SETTLE_THE_SCORE, seats=("s9",))),
            ["settle-the-score"],
        )
        self.assertEqual(unmet(ArmyOrder(Order.KIN, seats=("s3",))), [])
        self.assertEqual(unmet(ArmyOrder(Order.ARTISTS_HAND, seats=("a5",))), [])
        self.assertEqual(
            unmet(ArmyOrder(Order.ARTISTS_HAND, seats=("s1",))),
            ["artists-hand"],
            "by who drew it",
        )

    def test_solving_a_call(self) -> None:
        pool = [*self.army(), _card("weak", THEMES[5], 1), _card("weak2", THEMES[6], 2)]
        call = armies.Call(hero_stars=2, size=5, target=31, wanted=("w1", "w2"))
        army = armies.solve(call, pool)
        self.assertIsNotNone(army)
        self.assertEqual(armies.problems(call, army), [])
        self.assertIsNone(
            armies.solve(
                armies.Call(hero_stars=2, size=5, target=32, wanted=("w1", "w2")), pool
            )
        )
        faces = armies.Call(
            hero_stars=2,
            size=5,
            target=0,
            orders=(armies.ArmyOrder(armies.Order.MANY_FACES, count=6),),
        )
        self.assertIsNone(armies.solve(faces, pool), "only five players portrayed")
        self.assertIsNone(
            armies.solve(
                armies.Call(hero_stars=2, size=5, target=0, wanted=("nope",)), pool
            )
        )

    def pool(self, players: int) -> list[armies.ArmyCard]:
        """A week of challengers: one a day from each of `players`, each
        portraying the next."""
        cards = []
        for day, theme in enumerate(THEMES):
            for p in range(players):
                cards.append(
                    _card(
                        f"{theme}-{p}",
                        theme,
                        3 + (day * 7 + p * 3) % 8,
                        "boss"
                        if p == day % players
                        else ("dud" if p % 3 == 2 else "enemy"),
                        f"s{(p + 1) % players}",
                        f"s{p}",
                    )
                )
        return cards

    def test_every_call_can_be_answered_whatever_the_player_count(self) -> None:
        for players in range(rules.MIN_PLAYERS, rules.MAX_PLAYERS + 1):
            week = self.pool(players)
            rates = [
                campaign.WinRate(
                    player="s2", against="s1", matchups=9, wins=9, voters=5
                )
            ]
            for stars in (2, 3, 4):
                hero = armies.Hero(id="hero", stars=stars, subject="s1", artist="s0")
                call = armies.draw(
                    hero, week, rates, random.Random(f"{players}:{stars}")
                )
                self.assertIsNotNone(call, (players, stars))
                self.assertEqual(call.size, rules.ARMY_SIZES[stars])
                self.assertEqual(
                    call.target, armies.target(stars, [c.stars for c in week])
                )
                self.assertEqual(len(call.wanted), rules.ARMY_WANTED)
                self.assertEqual(
                    len(call.orders), rules.ARMY_ORDERS[stars], (players, stars)
                )
                by_id = {c.id: c for c in week}
                self.assertEqual(len({by_id[id].theme for id in call.wanted}), 2)
                self.assertTrue(
                    all(by_id[id].role != campaign.Role.BOSS for id in call.wanted)
                )
                self.assertIsNotNone(armies.solve(call, week), (players, stars))

    def test_win_rate_orders_only_with_win_rates(self) -> None:
        week = self.pool(5)
        hero = armies.Hero(id="hero", stars=4, subject="s1", artist="s0")
        kinds = set()
        for seed in range(40):
            call = armies.draw(hero, week, [], random.Random(seed))
            kinds |= {o.kind for o in call.orders}
        self.assertNotIn(armies.Order.RIVAL, kinds)
        self.assertNotIn(armies.Order.SETTLE_THE_SCORE, kinds)
        self.assertIn(armies.Order.KIN, kinds)

        rates = [
            campaign.WinRate(player="s2", against="s1", matchups=9, wins=9, voters=5),
            campaign.WinRate(player="s1", against="s3", matchups=9, wins=9, voters=5),
            campaign.WinRate(player="s4", against="s1", matchups=9, wins=4, voters=5),
        ]
        orders = {}
        for seed in range(40):
            for o in armies.draw(hero, week, rates, random.Random(seed)).orders:
                orders[o.kind] = o
        self.assertEqual(orders[armies.Order.RIVAL].seats, ("s2",), "only a clear lead")
        self.assertEqual(orders[armies.Order.SETTLE_THE_SCORE].seats, ("s3",))
        self.assertEqual(orders[armies.Order.KIN].seats, ("s1",))
        self.assertEqual(orders[armies.Order.ARTISTS_HAND].seats, ("s0",))
        self.assertEqual(orders[armies.Order.MANY_FACES].count, 5)

    def test_fewer_cards_while_the_cards_have_fewer_themes(self) -> None:
        week = [c for c in self.pool(5) if c.theme in THEMES[3:]]
        hero = armies.Hero(id="hero", stars=4, subject="s1", artist="s0")
        call = armies.draw(hero, week, [], random.Random(1))
        self.assertEqual(call.size, 4)
        self.assertLessEqual(call.target, armies.target(4, [c.stars for c in week], 4))
        self.assertIsNotNone(armies.solve(call, week))

    def test_fewer_orders_rather_than_an_impossible_call(self) -> None:
        # Two players only, all portraying each other: "many faces" can't be met.
        week = [
            _card(
                f"c{i}",
                theme,
                6,
                "boss" if i == 0 else "enemy",
                f"s{i % 2}",
                f"s{(i + 1) % 2}",
            )
            for i, theme in enumerate(THEMES)
        ]
        hero = armies.Hero(id="hero", stars=4, subject="s0", artist="s1")
        for seed in range(10):
            call = armies.draw(hero, week, [], random.Random(seed))
            self.assertIsNotNone(call)
            self.assertNotIn(armies.Order.MANY_FACES, {o.kind for o in call.orders})
            self.assertIsNotNone(armies.solve(call, week))
            # 7 cards of 6 stars can't reach 50 (7 x 6 x 1.2): every one of
            # them it is, 42.
            self.assertEqual(call.target, 42)


class ArmyApiTests(TradingPostTestCase):
    """Calls to arms and armies, see `app/routers/trading_post.py`."""

    def test_the_crowned_heroes_call_to_arms(self) -> None:
        self.to_the_first_world()
        self.go_to_day(21)
        self.assertEqual(
            self.trading_post()["calls"], [], "not before the week reaches it"
        )
        self.go_to_day(22)
        calls = self.trading_post()["calls"]
        with self.session_factory() as session:
            server = self.server(session)
            crowned = armies.crowned(session, server, 7)
            owned = pulls.copies(session, self.seat_of(session, ADMIN))
            world = session.scalar(select(CampaignWorld).where(CampaignWorld.week == 7))
            foes = campaign_worlds.foes_of(world)
            roles = campaign.roles(world.data)
        self.assertEqual({c["hero"]["id"] for c in calls}, {str(id) for id in crowned})
        for call in calls:
            stars = crowned[uuid.UUID(call["hero"]["id"])]
            self.assertEqual(call["hero_stars"], stars)
            self.assertEqual(call["week"], 7)
            # One card per theme, and the first week's cards have few
            # (how many depends on the weekday the server launched).
            size = min(rules.ARMY_SIZES[stars], len({f.theme for f in foes.values()}))
            self.assertEqual(call["size"], size)
            self.assertLessEqual(
                call["target"],
                armies.target(stars, [f.total for f in foes.values()], size),
            )
            self.assertEqual(call["owned"], uuid.UUID(call["hero"]["id"]) in owned)
            for wanted in call["wanted"]:
                id = wanted["character"]["id"]
                self.assertNotEqual(roles[id], campaign.Role.BOSS)
                self.assertEqual(wanted["stars"], foes[id].total)
            self.assertLessEqual(len(call["orders"]), rules.ARMY_ORDERS[stars])
        self.assertEqual(
            [c["owned"] for c in calls],
            sorted(c["owned"] for c in calls),
            "the heroes you have last",
        )
        self.assertEqual(self.trading_post()["calls"], calls, "frozen")

    def test_each_call_can_be_answered_with_its_own_week_s_cards(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        calls = self.trading_post()["calls"]
        self.assertTrue(calls)
        with self.session_factory() as session:
            worlds = trading_post.open_worlds(session, self.server(session), 22)
            cards, _ = armies._cards(session, worlds)
            for call in calls:
                parsed = armies.call_of(session.get(CallToArms, uuid.UUID(call["id"])))
                self.assertEqual(parsed.week, call["week"])
                week = cards[call["week"]]
                self.assertTrue(all(c.week == call["week"] for c in week))
                self.assertIsNotNone(armies.solve(parsed, week), call["week"])

    def test_answering_a_call_with_an_army(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        calls = self.trading_post()["calls"]
        call = next(c for c in calls if not c["owned"])
        with self.session_factory() as session:
            row = session.get(CallToArms, uuid.UUID(call["id"]))
            pool = trading_post_cards(session, self.server(session))
            army = armies.solve(armies.call_of(row), pool)
            seat = self.seat_of(session, ADMIN)
            before = pulls.copies(session, seat).get(row.character_id, 0)
            pulled = session.scalar(
                select(func.count()).select_from(Pull).where(Pull.seat_id == seat.id)
            )
        self.assertIsNotNone(army)
        cards = self.give(ADMIN, [c.id for c in army])

        response = self.send(call["id"], cards[:-1])
        self.assertEqual(response.status_code, 409, "too few")
        self.assertIn("size", response.json()["detail"])
        self.assertEqual(
            self.send(call["id"], cards, ROBIN).status_code, 409, "not Robin's cards"
        )

        response = self.send(call["id"], cards)
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertEqual(body["recruited"]["id"], call["hero"]["id"])
        self.assertEqual(body["cards"], [], "used up")
        self.assertNotIn(
            call["id"], {c["id"] for c in body["calls"]}, "answered: no longer listed"
        )
        self.assertEqual(len(body["calls"]), len(calls) - 1)
        with self.session_factory() as session:
            seat = self.seat_of(session, ADMIN)
            recruit = session.scalar(select(Recruit).where(Recruit.seat_id == seat.id))
            self.assertEqual(
                {
                    str(c.id)
                    for c in session.scalars(
                        select(Card).where(Card.recruit_id == recruit.id)
                    )
                },
                set(cards),
                "kept, sent in its army",
            )
            self.assertEqual(pulls.copies(session, seat)[row.character_id], before + 1)
            self.assertEqual(
                session.scalar(
                    select(func.count())
                    .select_from(Pull)
                    .where(Pull.seat_id == seat.id)
                ),
                pulled,
                "not a pull: no pity",
            )

        again = self.give(ADMIN, [c.id for c in army])
        response = self.send(call["id"], again)
        self.assertEqual(response.status_code, 409, "once a call")
        self.assertIn("already answered", response.json()["detail"])
        self.assertEqual(len(self.trading_post()["cards"]), len(army), "kept")
        other = next(c for c in self.trading_post()["calls"] if not c["owned"])
        response = self.send(other["id"], cards)
        self.assertEqual(response.status_code, 409, "used up in the first army")
        self.assertIn("aren't all your cards", response.json()["detail"])

    def test_a_hero_you_have_calls_you_greyed_out(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        call = next(c for c in self.trading_post()["calls"] if not c["owned"])
        with self.session_factory() as session:
            row = session.get(CallToArms, uuid.UUID(call["id"]))
            pool = trading_post_cards(session, self.server(session))
            army = armies.solve(armies.call_of(row), pool)
            have = dict(pulls.copies(session, self.seat_of(session, ADMIN)))
        cards = self.give(ADMIN, [c.id for c in army])
        # The hero pulled in a summons since.
        have[row.character_id] = 1
        with mock.patch.object(pulls, "copies", return_value=have):
            listed = self.trading_post()["calls"]
            response = self.send(call["id"], cards)
        self.assertTrue(next(c for c in listed if c["id"] == call["id"])["owned"])
        self.assertTrue(listed[-1]["owned"], "last")
        self.assertEqual(response.status_code, 409)
        self.assertIn("already have this hero", response.json()["detail"])
        self.assertEqual(len(self.trading_post()["cards"]), len(army), "kept")


def trading_post_cards(session, server) -> list[armies.ArmyCard]:
    worlds = trading_post.open_worlds(session, server, 10_000)
    cards, _ = armies._cards(session, worlds)
    return [c for cs in cards.values() for c in cs]


class SharedArmyRulesTests(SeededTestCase):
    """The armies' rules against `shared/rules.json`, which the frontend
    checks its own against too."""

    shared = json.loads(
        (Path(__file__).resolve().parents[2] / "shared" / "rules.json").read_text()
    )["armies"]

    def test_numbers(self) -> None:
        def by_stars(table: dict) -> dict:
            return {int(k): v for k, v in table.items()}

        self.assertEqual(rules.ARMY_SIZES, by_stars(self.shared["sizes"]))
        self.assertEqual(
            rules.ARMY_TARGET_FACTORS, by_stars(self.shared["target_factors"])
        )
        self.assertEqual(rules.ARMY_ORDERS, by_stars(self.shared["orders"]))
        self.assertEqual(rules.ARMY_DISTINCT, by_stars(self.shared["distinct"]))
        self.assertEqual(rules.ARMY_WANTED, self.shared["wanted"])
        for stars, week, target in self.shared["target_cases"]:
            self.assertEqual(armies.target(stars, week), target, (stars, week))

    def test_cases(self) -> None:
        for call, cards, problems in self.shared["cases"]:
            parsed = armies.Call(
                hero_stars=0,
                size=call["size"],
                target=call["target"],
                wanted=tuple(call["wanted"]),
                orders=tuple(
                    armies.ArmyOrder(
                        armies.Order(o["kind"]),
                        count=o["count"],
                        seats=tuple(o["seats"]),
                    )
                    for o in call["orders"]
                ),
                week=call.get("week"),
            )
            army = [
                armies.ArmyCard(
                    id=c["id"],
                    theme=c["theme"],
                    role=campaign.Role(c["role"]),
                    stars=c["stars"],
                    subject=c["subject"],
                    artist=c["artist"],
                    week=c.get("week", 0),
                )
                for c in cards
            ]
            self.assertEqual(armies.problems(parsed, army), problems, call)


class AlbumApiTests(TradingPostTestCase):
    """The card album, see `app/album.py`."""

    def test_for_everyone(self) -> None:
        response = self.client.get(
            f"/servers/{self.code}/trading-post/album",
            headers=bearer(make_token(ADMIN)),
        )
        self.assertEqual(response.status_code, 200, response.text)

    def test_every_card_numbered_by_season(self) -> None:
        self.to_the_first_world()
        before = self.album()
        self.assertTrue(before, "the setup drawings, before the Trading Post opens")
        self.assertEqual({e["season"] for e in before}, {0})
        self.assertEqual({e["kind"] for e in before}, {"starter"})

        self.go_to_day(22)
        entries = self.album()
        starters = [e for e in entries if e["season"] == 0]
        season = [e for e in entries if e["season"] == 1]
        self.assertEqual(entries, starters + season, "season 0 first")
        self.assertEqual(
            [e["number"] for e in starters], list(range(1, len(starters) + 1))
        )
        self.assertEqual(
            [e["number"] for e in season], list(range(1, len(season) + 1)), "no gaps"
        )

        # Season 0: by artist, then rarity from basic to legend.
        with self.session_factory() as session:
            server = self.server(session)
            setup = {
                str(c.id): c
                for c in session.scalars(
                    select(Character).where(
                        Character.server_id == server.id,
                        Character.assignment_id.is_not(None),
                    )
                )
            }
            positions = {
                s.id: s.position
                for s in session.scalars(
                    select(ServerSeat).where(ServerSeat.server_id == server.id)
                )
            }
            crowned = armies.crowned(session, server, 7)
            world = session.scalar(select(CampaignWorld).where(CampaignWorld.week == 7))
            foes = campaign_worlds.foes_of(world)
            winners = {
                h.character_id: h.place for h in arena.winners_of(session, server, 7)
            }
            heroes = set(finale.heroes_of(session, server, 7))
            order = [
                (
                    positions[c.artist_seat_id],
                    list(rules.Rarity).index(rules.Rarity(c.rarity)),
                )
                for c in (
                    e.character
                    for e in album.entries(session, server, 22)
                    if e.season == 0
                )
            ]
        self.assertEqual(len(starters), len(setup))
        self.assertEqual(order, sorted(order), "by artist, then rarity")

        # Season 1: week 7's cards and crowned heroes, day by day, each day
        # the lowest-ranked first and its crowned heroes last.
        self.assertEqual(len(season), len(foes) + len(crowned))
        self.assertEqual(sum(e["kind"] == "hero" for e in season), len(crowned))
        days_seen = [e["day"] for e in season]
        self.assertEqual(days_seen, sorted(days_seen), "day by day, oldest first")

        for e in season:
            self.assertIsNone(e["character"], "a blank until you have it")
            self.assertEqual(e["copies"], 0)
            self.assertTrue(e["title"])
            self.assertEqual(e["week"], 7)
        for day in sorted(set(days_seen)):
            of_day = [e for e in season if e["day"] == day]
            kinds = [e["kind"] for e in of_day]
            self.assertEqual(
                kinds,
                sorted(kinds, key=lambda k: k == "hero"),
                "the crowned heroes last",
            )

        # The ids aren't sent for blanks, so match the titles in order. Even
        # a blank says who it portrays and who drew it.
        with self.session_factory() as session:
            server = self.server(session)
            expected = [
                (
                    e.season,
                    e.number,
                    e.kind.value,
                    e.character.title,
                    e.character.subject.position,
                    e.character.artist.position,
                )
                for e in album.entries(session, server, 22)
            ]
        self.assertEqual(
            [
                (
                    e["season"],
                    e["number"],
                    e["kind"],
                    e["title"],
                    e["subject_position"],
                    e["artist_position"],
                )
                for e in entries
            ],
            expected,
        )
        with self.session_factory() as session:
            server = self.server(session)
            ordered = [e for e in album.entries(session, server, 22) if e.season == 1]
            ranks = []
            for e in ordered:
                id = e.character.id
                if id in heroes:
                    ranks.append((e.day, 3, 0))
                elif id in winners:
                    ranks.append((e.day, 2, -winners[id]))
                else:
                    rating = foes[str(id)].rating
                    ranks.append((e.day, 0 if rating is None else 1, rating or 0))
        self.assertEqual(
            ranks,
            sorted(ranks),
            "lowest-ranked first: unrated, by rating, winners 3rd to 1st, weekly hero",
        )

    def test_yours_show_with_their_drawing(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        opened = self.open_pack().json()["opened"]
        entries = self.album()
        mine = {c["character"]["id"] for c in opened}
        held = [
            e for e in entries if e["character"] is not None and e["kind"] == "card"
        ]
        self.assertEqual({e["character"]["id"] for e in held}, mine)
        for e in held:
            self.assertEqual(
                e["copies"],
                sum(c["character"]["id"] == e["character"]["id"] for c in opened),
            )
            self.assertIn(e["role"], ("boss", "enemy", "dud"))
            self.assertEqual(e["rarity"], e["role"])
        # Your setup drawings are yours.
        with self.session_factory() as session:
            copies = pulls.copies(session, self.seat_of(session, ADMIN))
        for e in entries:
            if e["kind"] in ("starter", "hero"):
                self.assertEqual(
                    e["copies"],
                    0
                    if e["character"] is None
                    else copies[uuid.UUID(e["character"]["id"])],
                )
        self.assertTrue(any(e["kind"] == "starter" and e["character"] for e in entries))

    def test_yours_show_their_details(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        self.open_pack()
        entries = self.album()
        with self.session_factory() as session:
            server = self.server(session)
            seat = self.seat_of(session, ADMIN)
            world = session.scalar(select(CampaignWorld).where(CampaignWorld.week == 7))
            foes = campaign_worlds.foes_of(world)
            everyone = {
                str(s.challenger.id): (place, s)
                for place, s in enumerate(arena.ranking(session, server, 7), 1)
            }
            entries_ = arena.challengers(session, server, 7)
            mine = {
                str(s.challenger.id): (place, s)
                for place, s in enumerate(
                    arena.personal_standings(
                        entries_, arena.votes_of(session, server, 7), seat
                    ),
                    1,
                )
            }
            characters = {
                str(c.id): c
                for c in session.scalars(
                    select(Character).where(Character.server_id == server.id)
                )
            }
            authors = days.prompt_authors(session, server, list(characters.values()))
            module = {e.character.id: e for e in album.entries(session, server, 22)}
        held = [
            e for e in entries if e["character"] is not None and e["kind"] == "card"
        ]
        self.assertTrue(held)
        for e in held:
            id = e["character"]["id"]
            foe = foes[id]
            self.assertEqual(
                (e["boost_stars"], e["arena_stars"]),
                (foe.stars - rules.CHALLENGER_STARS, foe.arena_stars),
            )
            self.assertEqual(
                (e["prompt_author_position"], e["default_prompt"]),
                authors[uuid.UUID(id)],
                "who wrote its prompt",
            )
            place, standing = everyone[id]
            self.assertEqual(
                (e["arena"]["place"], e["arena"]["matchups"], e["arena"]["qualified"]),
                (place, standing.matchups, standing.qualified),
            )
            self.assertAlmostEqual(e["arena"]["rating"], standing.rating)
            self.assertEqual(e["arena_total"], len(everyone), "its place of how many")
            self.assertEqual(e["arena_mine_total"], None if e["own"] else len(mine))
            self.assertEqual(e["own"], characters[id].artist_seat_id == seat.id)
            if e["own"]:
                self.assertIsNone(e["arena_mine"], "you never vote on yours")
            else:
                self.assertEqual(e["arena_mine"]["place"], mine[id][0])
            self.assertIsNone(e["crown"])
        for e in entries:
            if e["character"] is None:
                self.assertIsNone(e["arena"], "a blank tells nothing more")
                self.assertIsNone(e["arena_total"])
                self.assertIsNone(e["prompt_author_position"])
                self.assertIsNone(e["boost_stars"])
        # Every crowned hero knows how it was crowned.
        heroes = [e for e in module.values() if e.kind == album.Kind.HERO]
        self.assertTrue(heroes)
        with self.session_factory() as session:
            server = self.server(session)
            weekly = finale.heroes_of(session, server, 7)
            winners = {
                h.character_id: h.place for h in arena.winners_of(session, server, 7)
            }
        for e in heroes:
            if e.character.id in weekly:
                self.assertEqual(
                    (e.crown, e.crown_place),
                    (album.Crown.WEEK, weekly[e.character.id].place or 1),
                )
            else:
                self.assertEqual(
                    (e.crown, e.crown_place),
                    (album.Crown.ARENA, winners[e.character.id]),
                )
