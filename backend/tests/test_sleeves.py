import uuid
from unittest import mock

from sqlalchemy import select

from app import armies, rules, stars
from app.models import CallToArms, Card, Trade
from tests import test_trades as tt
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, ROBIN
from tests.test_trading_post import trading_post_cards

player = tt.player


class SleeveApiTests(ArenaTestCase):
    """Sleeving an album day's cards, see `app/sleeves.py`."""

    # The Trading Post's and the trades' helpers, without their tests.
    to_the_first_world = tt.TradeApiTests.to_the_first_world
    trading_post = tt.TradeApiTests.trading_post
    server = tt.TradeApiTests.server
    seat_of = tt.TradeApiTests.seat_of
    send = tt.TradeApiTests.send
    give = tt.TradeApiTests.give
    trades = tt.TradeApiTests.trades
    put_up = tt.TradeApiTests.put_up
    trade = tt.TradeApiTests.trade
    answer = tt.TradeApiTests.answer

    def setUp(self) -> None:
        super().setUp()
        self.to_the_first_world()
        self.go_to_day(22)
        # The album's days: their cards and crowned heroes.
        self.cards: dict[int, list[str]] = {}
        self.heroes: dict[int, list[str]] = {}
        for e in self.album()["entries"]:
            if e["season"] == 0:
                continue
            into = self.cards if e["kind"] == "card" else self.heroes
            into.setdefault(e["day"], []).append(e["id"])
        # A day, and another with crowned heroes.
        self.crowned = next(d for d in self.cards if d in self.heroes)
        self.plain = next(d for d in self.cards if d != self.crowned)
        self.day = self.cards[self.plain]

    def sleeve(self, day: int | None = None, subject: str = ADMIN, heroes: bool = True):
        """Sleeves `day`; with `heroes`, owning every crowned hero."""
        owned = {uuid.UUID(id): 1 for hs in self.heroes.values() for id in hs if heroes}
        with mock.patch("app.sleeves.pulls.copies", return_value=owned):
            return self.client.post(
                f"/servers/{self.code}/trading-post/sleeves/{day or self.plain}",
                headers=player(subject),
            )

    def album(self, subject: str = ADMIN) -> dict:
        response = self.client.get(
            f"/servers/{self.code}/trading-post/album", headers=player(subject)
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def balance(self, subject: str = ADMIN) -> int:
        with self.session_factory() as session:
            return stars.balance(session, self.seat_of(session, subject).id)

    def sleeved(self, card_id: str) -> bool:
        with self.session_factory() as session:
            return session.get(Card, uuid.UUID(card_id)).sleeve_id is not None

    def test_every_card_of_the_day_first(self) -> None:
        self.give(ADMIN, self.day[1:])
        response = self.sleeve()
        self.assertEqual(response.status_code, 409)
        self.assertIn(f"missing 1 of the day's {len(self.day)} cards", response.text)
        self.assertEqual(self.sleeve(day=99).status_code, 409, "no such day")
        self.assertEqual(self.album()["sleeved_days"], [])

    def test_and_every_crowned_hero_of_the_day(self) -> None:
        heroes = self.heroes[self.crowned]
        self.give(ADMIN, self.cards[self.crowned])
        response = self.sleeve(self.crowned, heroes=False)
        self.assertEqual(response.status_code, 409)
        self.assertIn(f"missing {len(heroes)} of the day's", response.text)
        response = self.sleeve(self.crowned)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["album"]["sleeved_days"], [self.crowned])
        crowned = [
            e
            for e in response.json()["album"]["entries"]
            if e["day"] == self.crowned and e["kind"] == "hero"
        ]
        self.assertTrue(crowned)
        self.assertTrue(all(e["sleeved"] for e in crowned), "in their sleeve too")

    def test_a_copy_of_each_for_good_and_three_stars(self) -> None:
        before = self.balance()
        firsts = self.give(ADMIN, self.day)
        dupe = self.give(ADMIN, self.day[:1])[0]
        response = self.sleeve()
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertEqual(
            (body["day"], body["stars"], body["withdrawn"]), (self.plain, 3, 0)
        )
        self.assertEqual(self.balance(), before + rules.SLEEVE_STARS)
        self.assertEqual(body["album"]["sleeved_days"], [self.plain])
        entries = [e for e in body["album"]["entries"] if e["kind"] == "card"]
        self.assertTrue(all(e["sleeved"] for e in entries if e["day"] == self.plain))
        self.assertFalse(any(e["sleeved"] for e in entries if e["day"] != self.plain))
        # The oldest copy of each, the duplicate left to trade.
        self.assertTrue(all(self.sleeved(id) for id in firsts))
        self.assertFalse(self.sleeved(dupe))
        cards = self.trading_post()["cards"]
        self.assertEqual(sum(c["sleeved"] for c in cards), len(self.day))
        # Once a day.
        response = self.sleeve()
        self.assertEqual(response.status_code, 409)
        self.assertIn("already sleeved", response.text)
        self.assertEqual(self.balance(), before + rules.SLEEVE_STARS)
        self.assertEqual(self.album(ROBIN)["sleeved_days"], [], "yours alone")
        # Another day brings its own stars.
        self.give(ADMIN, self.cards[self.crowned])
        self.assertEqual(self.sleeve(self.crowned).status_code, 200)
        self.assertEqual(self.balance(), before + 2 * rules.SLEEVE_STARS)

    def test_only_duplicates_trade(self) -> None:
        firsts = self.give(ADMIN, self.day)
        self.assertEqual(self.sleeve().status_code, 200)
        other = self.cards[self.crowned][0]
        response = self.put_up(firsts[0], other)
        self.assertEqual(response.status_code, 409)
        self.assertIn("sleeved", response.text)
        # Robin wants your sleeved card: you have no copy to give.
        robins = self.give(ROBIN, [other])
        trade = self.trade(robins[0], self.day[0], subject=ROBIN)
        self.assertFalse(self.trades()["trades"][0]["can_accept"])
        self.assertEqual(self.answer(trade["id"], subject=ADMIN).status_code, 409)
        # A duplicate trades.
        dupe = self.give(ADMIN, self.day[:1])[0]
        self.assertTrue(self.trades()["trades"][0]["can_accept"])
        response = self.answer(trade["id"], subject=ADMIN)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["trades"][0]["received"]["id"], dupe)
        self.assertTrue(self.sleeved(firsts[0]), "the sleeved copy stays")

    def test_a_card_only_in_a_sleeve_is_one_to_trade_for(self) -> None:
        call = self.trading_post()["calls"][0]
        week = next(
            e["week"] for e in self.album()["entries"] if e["id"] == self.day[0]
        )
        with self.session_factory() as session:
            session.get(CallToArms, uuid.UUID(call["id"])).week = week
            session.commit()

        def missing(subject: str) -> dict[str, int]:
            response = self.client.get(
                f"/servers/{self.code}/trading-post/calls/{call['id']}/missing",
                headers=player(subject),
            )
            self.assertEqual(response.status_code, 200, response.text)
            return {e["id"]: e["holders"] for e in response.json()["entries"]}

        self.give(ADMIN, self.day)
        self.assertNotIn(self.day[0], missing(ADMIN))
        self.assertEqual(missing(ROBIN)[self.day[0]], 1)
        self.assertEqual(self.sleeve().status_code, 200)
        self.assertEqual(missing(ADMIN)[self.day[0]], 0, "yours can't go")
        self.assertEqual(missing(ROBIN)[self.day[0]], 0, "nor trade")
        self.give(ADMIN, self.day[:1])
        self.assertNotIn(self.day[0], missing(ADMIN), "a duplicate goes")
        self.assertEqual(missing(ROBIN)[self.day[0]], 1)

    def test_a_trade_holding_your_last_copy_is_withdrawn(self) -> None:
        firsts = self.give(ADMIN, self.day)
        other = self.cards[self.crowned][0]
        last = self.trade(firsts[0], other)
        self.give(ADMIN, self.day[1:2])
        spare = self.trade(self.give(ADMIN, self.day[1:2])[0], other)
        response = self.sleeve()
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["withdrawn"], 1)
        with self.session_factory() as session:
            status = {str(t.id): t.status for t in session.scalars(select(Trade))}
        self.assertEqual(status[last["id"]], "withdrawn")
        self.assertEqual(status[spare["id"]], "open", "a copy up for trade is spared")
        self.assertTrue(self.sleeved(firsts[0]))
        self.assertFalse(self.sleeved(spare["offered"]["id"]))

    def test_sleeved_cards_stay_out_of_armies(self) -> None:
        call = self.trading_post()["calls"][0]
        with self.session_factory() as session:
            row = session.get(CallToArms, uuid.UUID(call["id"]))
            pool = trading_post_cards(session, self.server(session))
            army = armies.solve(armies.call_of(row), pool)
        # Every card of the army sleeved, day by day.
        for day, cards in self.cards.items():
            self.give(ADMIN, cards)
            self.assertEqual(self.sleeve(day).status_code, 200)
        cards = {c["character"]["id"]: c["id"] for c in self.trading_post()["cards"]}
        response = self.send(call["id"], [cards[c.id] for c in army])
        self.assertEqual(response.status_code, 409)
        self.assertIn("Sleeved cards stay in their sleeve", response.text)
        dupes = self.give(ADMIN, [c.id for c in army])
        self.assertEqual(self.send(call["id"], dupes).status_code, 200)
