import uuid

from sqlalchemy import select

from app import armies, rules
from app.models import CallToArms, Card, Trade
from tests import test_trading_post as tp
from tests.helpers import bearer, make_token
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, ROBIN
from tests.test_trading_post import manager, trading_post_cards


class TradeApiTests(ArenaTestCase):
    """Trades between players, see `app/trades.py` and
    `app/routers/trading_post.py`."""

    # The Trading Post's helpers, without its tests.
    trading_post = tp.TradingPostApiTests.trading_post
    status = tp.TradingPostApiTests.status
    open_pack = tp.TradingPostApiTests.open_pack
    to_the_first_world = tp.TradingPostApiTests.to_the_first_world
    server = tp.ArmyApiTests.server
    seat_of = tp.ArmyApiTests.seat_of
    send = tp.ArmyApiTests.send
    give = tp.ArmyApiTests.give

    def setUp(self) -> None:
        super().setUp()
        self.to_the_first_world()
        self.go_to_day(22)

    def position(self, subject: str) -> int:
        with self.session_factory() as session:
            return self.seat_of(session, subject).position

    def trades(self, subject: str = ADMIN) -> dict:
        response = self.client.get(
            f"/servers/{self.code}/trading-post/trades", headers=manager(subject)
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def offer(
        self,
        offered: list[str],
        asked: list[str],
        subject: str = ADMIN,
        to: str = ROBIN,
    ):
        return self.client.post(
            f"/servers/{self.code}/trading-post/trades",
            headers=manager(subject),
            json={
                "receiver_position": self.position(to),
                "offered": offered,
                "asked": asked,
            },
        )

    def offered(self, offered: list[str], asked: list[str], **kwargs) -> dict:
        """Offers a trade and returns it."""
        response = self.offer(offered, asked, **kwargs)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()["trades"][0]

    def answer(self, trade_id: str, verb: str, subject: str = ROBIN):
        return self.client.post(
            f"/servers/{self.code}/trading-post/trades/{trade_id}/{verb}",
            headers=manager(subject),
        )

    def owner(self, card_id: str) -> uuid.UUID:
        with self.session_factory() as session:
            return session.get(Card, uuid.UUID(card_id)).owner_id

    def some_cards(self, subject: str, n: int) -> list[str]:
        """`n` cards for `subject`, of the week that reached the Trading
        Post."""
        with self.session_factory() as session:
            pool = trading_post_cards(session, self.server(session))
        return self.give(subject, [c.id for c in pool[:n]])

    def test_only_for_accounts_that_manage_servers_for_now(self) -> None:
        player = bearer(make_token(ROBIN))
        response = self.client.get(
            f"/servers/{self.code}/trading-post/trades", headers=player
        )
        self.assertEqual(response.status_code, 403)
        response = self.client.post(
            f"/servers/{self.code}/trading-post/trades",
            headers=player,
            json={"receiver_position": self.position(ADMIN)},
        )
        self.assertEqual(response.status_code, 403)
        self.offered(self.some_cards(ADMIN, 1), [])
        response = self.client.get(
            f"/servers/{self.code}/trading-post/status", headers=player
        )
        self.assertEqual(response.json()["trade_offers"], 0, "not told")
        self.assertEqual(self.status(ROBIN)["trade_offers"], 1)

    def test_everyone_s_cards_to_pick_from(self) -> None:
        mine = self.some_cards(ADMIN, 2)
        robins = self.some_cards(ROBIN, 1)
        board = self.trades()
        self.assertEqual(board["trades_left"], rules.TRADES_PER_DAY)
        self.assertEqual(board["trades"], [])
        self.assertEqual({c["id"] for c in board["cards"]}, set(mine))
        traders = {t["position"]: t for t in board["traders"]}
        self.assertNotIn(self.position(ADMIN), traders, "not yourself")
        self.assertEqual(
            [c["id"] for c in traders[self.position(ROBIN)]["cards"]], robins
        )

    def test_a_trade_swaps_the_cards_once_accepted(self) -> None:
        self.assertEqual(self.open_pack().status_code, 200)
        mine = [c["id"] for c in self.trading_post()["cards"]]
        robins = self.some_cards(ROBIN, 1)
        trade = self.offered(mine[:2], robins)
        self.assertEqual(trade["status"], "open")
        self.assertEqual(trade["sender_position"], self.position(ADMIN))
        self.assertEqual(trade["receiver_position"], self.position(ROBIN))
        self.assertEqual({c["id"] for c in trade["offered"]}, set(mine[:2]))
        self.assertEqual([c["id"] for c in trade["asked"]], robins)
        self.assertEqual(trade["expires_on"], 22 + rules.TRADE_OFFER_DAYS)
        self.assertEqual(self.status(ROBIN)["trade_offers"], 1)
        self.assertEqual(self.status()["trade_offers"], 0, "the sender's own")
        self.assertEqual(self.owner(mine[0]), self.owner(mine[2]), "not yet")

        self.assertEqual(self.answer(trade["id"], "accept", ADMIN).status_code, 409)
        response = self.answer(trade["id"], "accept")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["trades"][0]["status"], "accepted")
        self.assertEqual(response.json()["trades"][0]["answered_day"], 22)
        self.assertEqual(
            {c["id"] for c in self.trading_post(ROBIN)["cards"]}, set(mine[:2])
        )
        self.assertEqual(
            {c["id"] for c in self.trading_post()["cards"]}, {mine[2], *robins}
        )
        self.assertEqual(self.status(ROBIN)["trade_offers"], 0)
        self.assertEqual(self.status()["packs"], 0, "your pack stays opened")
        self.assertEqual(
            self.status(ROBIN)["packs"], 1, "Robin's own still waits to be opened"
        )
        self.assertEqual(self.open_pack(ROBIN).status_code, 200)
        self.assertEqual(self.answer(trade["id"], "accept").status_code, 409, "once")

    def test_gifts_and_requests(self) -> None:
        gift = self.some_cards(ADMIN, 1)
        trade = self.offered(gift, [])
        self.assertEqual(self.answer(trade["id"], "accept").status_code, 200)
        self.assertEqual(self.owner(gift[0]), self.owner(self.some_cards(ROBIN, 1)[0]))
        trade = self.offered([], gift)
        self.assertEqual(self.answer(trade["id"], "accept").status_code, 200)
        self.assertEqual(self.owner(gift[0]), self.owner(self.some_cards(ADMIN, 1)[0]))

    def test_what_can_be_offered(self) -> None:
        mine = self.some_cards(ADMIN, 2)
        robins = self.some_cards(ROBIN, 1)
        for offered, asked, why in [
            ([], [], "Pick at least one card"),
            (robins, [], "aren't all"),
            ([], mine, "aren't all"),
            ([mine[0], mine[0]], [], "only be traded once"),
            ([str(uuid.uuid4())], [], "aren't all"),
        ]:
            response = self.offer(offered, asked)
            self.assertEqual(response.status_code, 409, why)
            self.assertIn(why, response.json()["detail"])
        response = self.offer(mine, [], to=ADMIN)
        self.assertEqual(response.status_code, 409, "not with yourself")
        self.assertIn("No such player", response.json()["detail"])

        self.offered(mine[:1], [])
        response = self.offer(mine, [])
        self.assertEqual(response.status_code, 409)
        self.assertIn("in another offer", response.json()["detail"])
        self.offered([], robins)
        self.offered([], robins)  # Asked for twice: Robin chooses.

        cards = self.some_cards(ADMIN, 1) * (rules.TRADE_MAX_CARDS + 1)
        response = self.offer([], [str(uuid.uuid4()) for _ in cards])
        self.assertEqual(response.status_code, 409)
        self.assertIn(f"At most {rules.TRADE_MAX_CARDS}", response.json()["detail"])

    def test_a_few_trades_a_day(self) -> None:
        cards = self.some_cards(ADMIN, rules.TRADES_PER_DAY + 1)
        trades = [self.offered([c], []) for c in cards[: rules.TRADES_PER_DAY]]
        self.assertEqual(self.trades()["trades_left"], 0)
        self.assertEqual(
            self.answer(trades[0]["id"], "withdraw", ADMIN).status_code, 200
        )
        response = self.offer(cards[-1:], [])
        self.assertEqual(response.status_code, 409, "a withdrawn offer counts too")
        self.assertIn("trades for today", response.json()["detail"])

        for trade in trades[1:]:
            self.assertEqual(self.answer(trade["id"], "accept").status_code, 200)
        self.assertEqual(self.trades(ROBIN)["trades_left"], rules.TRADES_PER_DAY - 2)

        self.next_day()
        self.assertEqual(self.trades()["trades_left"], rules.TRADES_PER_DAY)
        self.offered(cards[-1:], [])

    def test_receiving_counts_once_accepted(self) -> None:
        robins = self.some_cards(ROBIN, rules.TRADES_PER_DAY)
        self.next_day()
        trades = [self.offered([], [c]) for c in robins]
        for trade in trades[:-1]:
            self.assertEqual(self.answer(trade["id"], "decline").status_code, 200)
        self.assertEqual(self.trades(ROBIN)["trades_left"], rules.TRADES_PER_DAY)
        cards = self.some_cards(ROBIN, rules.TRADES_PER_DAY)
        for card in cards:
            self.offered([card], [], subject=ROBIN, to=ADMIN)
        response = self.answer(trades[-1]["id"], "accept")
        self.assertEqual(response.status_code, 409)
        self.assertIn("trades for today", response.json()["detail"])

    def test_declined_and_withdrawn(self) -> None:
        card = self.some_cards(ADMIN, 1)
        trade = self.offered(card, [])
        self.assertEqual(self.answer(trade["id"], "withdraw").status_code, 409)
        self.assertEqual(self.answer(trade["id"], "decline", ADMIN).status_code, 409)
        response = self.answer(trade["id"], "decline")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["trades"][0]["status"], "declined")
        self.assertEqual(self.answer(trade["id"], "withdraw", ADMIN).status_code, 409)
        self.assertEqual(self.answer(trade["id"], "accept").status_code, 409)

        trade = self.offered(card, [])
        self.assertEqual(self.answer(trade["id"], "withdraw", ADMIN).status_code, 200)
        self.assertEqual(self.answer(trade["id"], "accept").status_code, 409)
        self.assertEqual(self.owner(card[0]), self.owner(self.some_cards(ADMIN, 1)[0]))
        self.assertEqual(self.answer(str(uuid.uuid4()), "accept").status_code, 409)

    def test_an_offer_expires_after_a_few_days(self) -> None:
        trade = self.offered(self.some_cards(ADMIN, 1), [])
        self.go_to_day(22 + rules.TRADE_OFFER_DAYS - 1)
        self.assertEqual(self.status(ROBIN)["trade_offers"], 1)
        self.go_to_day(22 + rules.TRADE_OFFER_DAYS)
        self.assertEqual(self.status(ROBIN)["trade_offers"], 0)
        response = self.answer(trade["id"], "accept")
        self.assertEqual(response.status_code, 409)
        self.assertEqual(self.trades(ROBIN)["trades"][0]["status"], "expired")
        self.go_to_day(22 + 2 * rules.TRADE_OFFER_DAYS)
        self.assertEqual(self.trades(ROBIN)["trades"], [], "gone after a few days")

    def test_a_card_that_goes_elsewhere_cancels_its_offers(self) -> None:
        card = self.some_cards(ADMIN, 1)
        asked = self.offered([], card, subject=ROBIN, to=ADMIN)
        given = self.offered(card, [])
        self.assertEqual(self.answer(given["id"], "accept").status_code, 200)
        statuses = {t["id"]: t["status"] for t in self.trades()["trades"]}
        self.assertEqual(statuses[asked["id"]], "cancelled")
        self.assertEqual(statuses[given["id"]], "accepted")

    def test_a_card_sent_in_an_army_cancels_its_offers(self) -> None:
        call = self.trading_post()["calls"][0]
        with self.session_factory() as session:
            row = session.get(CallToArms, uuid.UUID(call["id"]))
            pool = trading_post_cards(session, self.server(session))
            army = armies.solve(armies.call_of(row), pool)
        cards = self.give(ADMIN, [c.id for c in army])
        trade = self.offered(cards[:1], [])
        self.assertEqual(self.send(call["id"], cards).status_code, 200)
        with self.session_factory() as session:
            self.assertEqual(
                session.scalar(
                    select(Trade.status).where(Trade.id == uuid.UUID(trade["id"]))
                ),
                "cancelled",
            )
        self.assertEqual(self.answer(trade["id"], "accept").status_code, 409)
