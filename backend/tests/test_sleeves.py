import uuid

from sqlalchemy import select

from app import armies, rules, stars
from app.models import CallToArms, Card, Trade
from tests import test_trades as tt
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, ROBIN
from tests.test_trading_post import trading_post_cards

player = tt.player


class SleeveApiTests(ArenaTestCase):
    """Sleeving a week's cards, see `app/sleeves.py`."""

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
        with self.session_factory() as session:
            # The first week's cards, the one that reached the Trading Post.
            self.week = [
                c.id
                for c in trading_post_cards(session, self.server(session))
                if c.week == 7
            ]

    def sleeve(self, week: int = 7, subject: str = ADMIN):
        return self.client.post(
            f"/servers/{self.code}/trading-post/sleeves/{week}",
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

    def test_every_card_of_the_week_first(self) -> None:
        self.give(ADMIN, self.week[1:])
        response = self.sleeve()
        self.assertEqual(response.status_code, 409)
        self.assertIn(f"missing 1 of the week's {len(self.week)}", response.text)
        self.assertEqual(self.sleeve(week=8).status_code, 409, "no such week")
        self.assertEqual(self.album()["sleeved_weeks"], [])

    def test_a_copy_of_each_for_good_and_three_stars(self) -> None:
        before = self.balance()
        firsts = self.give(ADMIN, self.week)
        dupe = self.give(ADMIN, self.week[:1])[0]
        response = self.sleeve()
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertEqual((body["week"], body["stars"], body["withdrawn"]), (7, 3, 0))
        self.assertEqual(self.balance(), before + rules.SLEEVE_STARS)
        self.assertEqual(body["album"]["sleeved_weeks"], [7])
        entries = [e for e in body["album"]["entries"] if e["kind"] == "card"]
        self.assertTrue(all(e["sleeved"] for e in entries if e["week"] == 7))
        self.assertFalse(any(e["sleeved"] for e in entries if e["week"] != 7))
        self.assertTrue(
            all(e["copies"] for e in entries if e["week"] == 7), "still yours"
        )
        # The oldest copy of each, the duplicate left to trade.
        self.assertTrue(all(self.sleeved(id) for id in firsts))
        self.assertFalse(self.sleeved(dupe))
        cards = self.trading_post()["cards"]
        self.assertEqual(sum(c["sleeved"] for c in cards), len(self.week))
        # Once a week.
        response = self.sleeve()
        self.assertEqual(response.status_code, 409)
        self.assertIn("already sleeved", response.text)
        self.assertEqual(self.balance(), before + rules.SLEEVE_STARS)
        self.assertEqual(self.album(ROBIN)["sleeved_weeks"], [], "yours alone")

    def test_only_duplicates_trade(self) -> None:
        firsts = self.give(ADMIN, self.week)
        self.assertEqual(self.sleeve().status_code, 200)
        wanted = self.week[1]
        response = self.put_up(firsts[0], wanted)
        self.assertEqual(response.status_code, 409)
        self.assertIn("sleeved", response.text)
        # Robin wants your sleeved card: you have no copy to give.
        robins = self.give(ROBIN, self.week[1:2])
        trade = self.trade(robins[0], self.week[0], subject=ROBIN)
        self.assertFalse(self.trades()["trades"][0]["can_accept"])
        self.assertEqual(self.answer(trade["id"], subject=ADMIN).status_code, 409)
        # A duplicate trades.
        dupe = self.give(ADMIN, self.week[:1])[0]
        self.assertTrue(self.trades()["trades"][0]["can_accept"])
        response = self.answer(trade["id"], subject=ADMIN)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["trades"][0]["received"]["id"], dupe)
        self.assertTrue(self.sleeved(firsts[0]), "the sleeved copy stays")

    def test_a_trade_holding_your_last_copy_is_withdrawn(self) -> None:
        firsts = self.give(ADMIN, self.week)
        other = self.week[1]
        last = self.trade(firsts[0], other)
        self.give(ADMIN, self.week[2:3])
        spare = self.trade(self.give(ADMIN, self.week[2:3])[0], other)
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
        self.give(ADMIN, self.week)
        self.assertEqual(self.sleeve().status_code, 200)
        cards = {c["character"]["id"]: c["id"] for c in self.trading_post()["cards"]}
        response = self.send(call["id"], [cards[c.id] for c in army])
        self.assertEqual(response.status_code, 409)
        self.assertIn("Sleeved cards stay in their sleeve", response.text)
        dupes = self.give(ADMIN, [c.id for c in army])
        self.assertEqual(self.send(call["id"], dupes).status_code, 200)
