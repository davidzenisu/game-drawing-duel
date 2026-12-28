import uuid
from datetime import timedelta
from unittest import mock

from sqlalchemy import event, select

from app import album, armies, campaign_worlds, rules, stars, trades
from app.database import utc_now
from app.models import CallToArms, CampaignWorld, Card, Recruit, Trade
from tests.helpers import bearer, make_token
from tests.test_fights import ADMIN, ROBIN
from tests.test_trading_post import TradingPostTestCase, trading_post_cards


def player(subject: str) -> dict:
    """The headers of a player who doesn't manage servers: every player
    trades."""
    return bearer(make_token(subject))


class TradeTestCase(TradingPostTestCase):
    """The helpers of the tests around trades, without tests."""

    def trades(self, subject: str = ADMIN) -> dict:
        response = self.client.get(
            f"/servers/{self.code}/trading-post/trades", headers=player(subject)
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def put_up(self, card_id: str, wanted_id: str, subject: str = ADMIN):
        return self.client.post(
            f"/servers/{self.code}/trading-post/trades",
            headers=player(subject),
            json={"card_id": card_id, "wanted_id": wanted_id},
        )

    def trade(self, card_id: str, wanted_id: str, subject: str = ADMIN) -> dict:
        """Puts up a trade and returns it."""
        response = self.put_up(card_id, wanted_id, subject)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()["trades"][0]

    def answer(self, trade_id: str, verb: str = "accept", subject: str = ROBIN):
        return self.client.post(
            f"/servers/{self.code}/trading-post/trades/{trade_id}/{verb}",
            headers=player(subject),
        )


class TradeApiTests(TradeTestCase):
    """Trades between players, see `app/trades.py` and
    `app/routers/trading_post.py`."""

    def setUp(self) -> None:
        super().setUp()
        self.to_the_first_world()
        self.go_to_day(22)
        with self.session_factory() as session:
            # The challengers of the week that reached the Trading Post.
            self.pool = [
                c.id for c in trading_post_cards(session, self.server(session))
            ]

    def position(self, subject: str) -> int:
        with self.session_factory() as session:
            return self.seat_of(session, subject).position

    def owner(self, card_id: str) -> uuid.UUID:
        with self.session_factory() as session:
            return session.get(Card, uuid.UUID(card_id)).owner_id

    def seat_id(self, subject: str) -> uuid.UUID:
        with self.session_factory() as session:
            return self.seat_of(session, subject).id

    def balance(self, subject: str) -> int:
        with self.session_factory() as session:
            return stars.balance(session, self.seat_of(session, subject).id)

    def test_a_star_for_who_accepts(self) -> None:
        a, b = self.pool[:2]
        mine = self.give(ADMIN, [a, a])
        self.give(ROBIN, [b, b])
        before = {s: self.balance(s) for s in (ADMIN, ROBIN)}

        def earned() -> tuple[int, int]:
            return tuple(self.balance(s) - before[s] for s in (ADMIN, ROBIN))

        trade = self.trade(mine[0], b)
        self.assertEqual(self.trades(ROBIN)["stars"], 0)
        self.assertEqual(self.answer(trade["id"], subject=ADMIN).status_code, 409)
        self.assertEqual(earned(), (0, 0), "putting one up earns nothing")
        response = self.answer(trade["id"])
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["stars"], 1)
        self.assertEqual(earned(), (0, 1), "only the accepter")
        self.assertEqual(self.answer(trade["id"]).status_code, 409)
        self.assertEqual(earned(), (0, 1), "once per trade")

        # Neither renewing nor withdrawing earns any.
        self.trade(mine[1], b)
        for verb in ("renew", "withdraw"):
            open_ = next(t for t in self.trades()["trades"] if t["status"] == "open")
            response = self.answer(open_["id"], verb, ADMIN)
            self.assertEqual(response.status_code, 200, response.text)
            self.assertEqual(response.json()["stars"], 0)
        self.assertEqual(earned(), (0, 1))

    def test_for_every_player(self) -> None:
        self.give(ROBIN, self.pool[1:2])
        self.trade(self.give(ADMIN, self.pool[:1])[0], self.pool[1])
        response = self.client.get(
            f"/servers/{self.code}/trading-post/status", headers=player(ROBIN)
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["trade_offers"], 1, "one Robin can accept")
        self.assertEqual(len(self.trades(ROBIN)["trades"]), 1)

    def see(self, *trade_ids: str, subject: str = ADMIN) -> dict:
        response = self.client.post(
            f"/servers/{self.code}/trading-post/trades/seen",
            headers=player(subject),
            json={"trade_ids": trade_ids},
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def test_your_accepted_trades_until_you_saw_them(self) -> None:
        a, b, c = self.pool[:3]
        mine = self.give(ADMIN, [a, b])
        self.give(ROBIN, [c, c])
        first = self.trade(mine[0], c)
        self.assertEqual(self.status()["accepted_trades"], [], "still open")
        self.see(first["id"])
        self.assertEqual(self.answer(first["id"]).status_code, 200)
        told = self.status()["accepted_trades"]
        self.assertEqual([t["id"] for t in told], [first["id"]], "seen too early")
        self.assertEqual(told[0]["receiver_position"], self.position(ROBIN))
        self.assertEqual(
            (told[0]["gave"], told[0]["got"]),
            (first["offered"]["character"]["title"], first["wanted"]["title"]),
        )
        self.assertEqual(self.status(ROBIN)["accepted_trades"], [], "not theirs")

        second = self.trade(mine[1], c)
        self.assertEqual(self.answer(second["id"]).status_code, 200)
        # Loading the trades tells of them, but only `seen` marks them.
        self.assertEqual(
            {t["id"] for t in self.trades()["accepted"]}, {first["id"], second["id"]}
        )
        self.see(first["id"], second["id"], subject=ROBIN)
        self.assertEqual(len(self.status()["accepted_trades"]), 2, "only by you")
        left = self.see(first["id"])["accepted_trades"]
        self.assertEqual([t["id"] for t in left], [second["id"]])

        # It stays until it's seen, also once the trade isn't listed.
        self.go_to_day(22 + trades.LATELY_DAYS)
        self.assertEqual(self.trades()["trades"], [])
        self.assertEqual(len(self.status()["accepted_trades"]), 1)
        self.assertEqual(self.see(second["id"])["accepted_trades"], [])
        self.assertEqual(self.trades()["accepted"], [])

    def test_only_accepted_trades_are_told(self) -> None:
        a, b, c = self.pool[:3]
        withdrawn, expired = self.give(ADMIN, [a, b])
        self.answer(self.trade(withdrawn, c)["id"], "withdraw", ADMIN)
        self.trade(expired, c)
        with self.session_factory() as session:
            for trade in session.scalars(select(Trade)):
                trade.expires_at = utc_now() - timedelta(minutes=1)
            session.commit()
        shown = self.trades()
        self.assertEqual(
            {t["status"] for t in shown["trades"]}, {"withdrawn", "expired"}
        )
        self.assertEqual(shown["accepted"], [])
        self.assertEqual(self.status()["accepted_trades"], [])

    def test_a_card_for_a_copy_of_the_one_you_want(self) -> None:
        self.assertEqual(self.open_pack().status_code, 200)
        cards = self.trading_post()["cards"]
        mine = cards[0]
        held = {c["character"]["id"] for c in cards}
        wanted = next(id for id in self.pool if id not in held)
        trade = self.trade(mine["id"], wanted)
        self.assertEqual(trade["status"], "open")
        self.assertTrue(trade["mine"])
        self.assertFalse(trade["can_accept"], "your own")
        self.assertEqual(trade["sender_position"], self.position(ADMIN))
        self.assertEqual(trade["offered"]["id"], mine["id"])
        self.assertEqual(trade["wanted"]["id"], wanted)
        self.assertIsNone(trade["wanted"]["character"], "as the album shows it")
        self.assertEqual(self.trades()["trades_left"], rules.TRADES_PER_DAY - 1)

        seen = self.trades(ROBIN)["trades"][0]
        self.assertFalse(seen["mine"])
        self.assertFalse(seen["can_accept"], "Robin has no copy")
        self.assertEqual(self.status(ROBIN)["trade_offers"], 0)
        response = self.answer(trade["id"])
        self.assertEqual(response.status_code, 409)
        self.assertIn("don't have that card", response.json()["detail"])

        robins = self.give(ROBIN, [wanted, wanted])
        self.assertTrue(self.trades(ROBIN)["trades"][0]["can_accept"])
        self.assertEqual(self.status(ROBIN)["trade_offers"], 1)
        self.assertEqual(self.status()["trade_offers"], 0, "not your own")
        self.assertEqual(self.answer(trade["id"], subject=ADMIN).status_code, 409)

        response = self.answer(trade["id"])
        self.assertEqual(response.status_code, 200, response.text)
        done = response.json()["trades"][0]
        self.assertEqual(done["status"], "accepted")
        self.assertEqual(done["receiver_position"], self.position(ROBIN))
        self.assertIn(done["received"]["id"], robins)
        self.assertEqual(done["answered_day"], 22)
        self.assertEqual(self.owner(mine["id"]), self.seat_id(ROBIN))
        self.assertEqual(self.owner(done["received"]["id"]), self.seat_id(ADMIN))
        self.assertEqual(len(self.trading_post(ROBIN)["cards"]), 2, "one for one")
        self.assertEqual(self.trades(ROBIN)["trades_left"], rules.TRADES_PER_DAY - 1)
        self.assertEqual(self.status()["packs"], 0, "your pack stays opened")
        self.assertEqual(self.status(ROBIN)["packs"], 1, "Robin's still waits")
        self.assertEqual(self.answer(trade["id"]).status_code, 409, "once")

    def test_what_can_be_put_up(self) -> None:
        mine = self.give(ADMIN, self.pool[:2])
        robins = self.give(ROBIN, self.pool[2:3])
        for card, wanted, why in [
            (robins[0], self.pool[3], "isn't your card"),
            (str(uuid.uuid4()), self.pool[3], "isn't your card"),
            (mine[0], str(uuid.uuid4()), "No such card"),
            (mine[0], self.pool[0], "same card"),
        ]:
            response = self.put_up(card, wanted)
            self.assertEqual(response.status_code, 409, why)
            self.assertIn(why, response.json()["detail"])
        with self.session_factory() as session:
            hero = session.get(
                CallToArms, uuid.UUID(self.trading_post()["calls"][0]["id"])
            )
            hero_id = str(hero.character_id)
        response = self.put_up(mine[0], hero_id)
        self.assertEqual(response.status_code, 409, "a crowned hero isn't a card")

        self.trade(mine[0], self.pool[3])
        response = self.put_up(mine[0], self.pool[4])
        self.assertEqual(response.status_code, 409)
        self.assertIn("another trade", response.json()["detail"])

    def test_a_card_up_in_your_trade_isn_t_the_one_you_give(self) -> None:
        wanted = self.pool[0]
        mine = self.give(ADMIN, [wanted])
        self.trade(mine[0], self.pool[1])
        robins = self.trade(self.give(ROBIN, self.pool[2:3])[0], wanted, ROBIN)
        self.assertFalse(self.trades()["trades"][0]["can_accept"])
        response = self.answer(robins["id"], subject=ADMIN)
        self.assertEqual(response.status_code, 409, "your copy is up already")
        again = self.give(ADMIN, [wanted])
        self.assertEqual(self.answer(robins["id"], subject=ADMIN).status_code, 200)
        self.assertEqual(self.owner(again[0]), self.seat_id(ROBIN))
        self.assertEqual(self.owner(mine[0]), self.seat_id(ADMIN))

    def test_how_many_others_could_give_a_card(self) -> None:
        wanted, other = self.pool[:2]

        def holders(subject: str = ADMIN) -> int | None:
            response = self.client.get(
                f"/servers/{self.code}/trading-post/album", headers=player(subject)
            )
            self.assertEqual(response.status_code, 200, response.text)
            entries = {e["id"]: e for e in response.json()["entries"]}
            for entry in entries.values():
                if entry["kind"] != "card":
                    self.assertIsNone(entry["holders"], "only cards trade")
            return entries[wanted]["holders"]

        self.assertEqual(holders(), 0)
        robins = self.give(ROBIN, [wanted, wanted])
        self.assertEqual(holders(), 1, "a player with two copies counts once")
        self.assertEqual(holders(ROBIN), 0, "your own copies don't count")
        self.give(ADMIN, [wanted])
        self.assertEqual(holders(ROBIN), 1, "a card you have counts others too")
        self.trade(robins[0], other, ROBIN)
        self.assertEqual(holders(), 1, "the other copy is free")
        trade = self.trade(robins[1], other, ROBIN)
        self.assertEqual(holders(), 0, "both are up for trade")
        self.assertEqual(self.answer(trade["id"], "withdraw").status_code, 200)
        self.assertEqual(holders(), 1)
        later = utc_now() + timedelta(hours=rules.TRADE_HOURS + 1)
        with self.session_factory() as session:
            server = self.server(session)
            seat = self.seat_of(session, ADMIN)
            card = session.get(Card, uuid.UUID(robins[1]))
            call = session.scalars(select(CallToArms)).first()
            recruit = Recruit(
                seat_id=card.owner_id,
                call_id=call.id,
                character_id=call.character_id,
                cards=[wanted],
                day=22,
            )
            session.add(recruit)
            session.flush()
            card.recruit_id = recruit.id
            session.commit()
            free = trades.holders(session, server, seat, later)
            self.assertEqual(free[uuid.UUID(wanted)], 1, "the trade expired")
        self.assertEqual(holders(), 0, "one used up, one up for trade")

    def test_how_many_of_those_need_your_cards(self) -> None:
        wanted, a, b, other = self.pool[:4]

        def needs(subject: str = ADMIN) -> dict:
            response = self.client.get(
                f"/servers/{self.code}/trading-post/needs/{wanted}",
                headers=player(subject),
            )
            self.assertEqual(response.status_code, 200, response.text)
            return response.json()

        self.assertEqual(needs(), {"holders": 0, "needs": {}})
        self.give(ADMIN, [a, b, b])
        self.assertEqual(needs(), {"holders": 0, "needs": {a: 0, b: 0}})
        robins = self.give(ROBIN, [wanted, wanted, a, other])
        self.assertEqual(
            needs(),
            {"holders": 1, "needs": {a: 0, b: 1}},
            "only your cards, each player once",
        )
        with self.session_factory() as session:
            known = {self.seat_id(ADMIN), self.seat_id(ROBIN)}
            third = self.first(
                (s.id for s in self.server(session).seats if s.id not in known),
                "third player",
            )

        def give_third(ids: list[str], first_day: int) -> None:
            with self.session_factory() as session:
                session.add_all(
                    Card(
                        seat_id=third,
                        owner_id=third,
                        character_id=uuid.UUID(id),
                        week=7,
                        day=first_day + i,
                        slot=0,
                    )
                    for i, id in enumerate(ids)
                )
                session.commit()

        give_third([b, other], 200)
        self.assertEqual(
            needs(),
            {"holders": 1, "needs": {a: 0, b: 1}},
            "someone who can't give the wanted card doesn't count",
        )
        give_third([wanted], 300)
        self.assertEqual(needs(), {"holders": 2, "needs": {a: 1, b: 1}})

        self.trade(robins[2], other, ROBIN)
        self.assertEqual(needs()["needs"][a], 1, "up for trade, still Robin's")
        with self.session_factory() as session:
            call = session.scalars(select(CallToArms)).first()
            recruit = Recruit(
                seat_id=self.seat_id(ROBIN),
                call_id=call.id,
                character_id=call.character_id,
                cards=[a],
                day=22,
            )
            session.add(recruit)
            session.flush()
            session.get(Card, uuid.UUID(robins[2])).recruit_id = recruit.id
            session.commit()
        self.assertEqual(needs()["needs"][a], 2, "used up in an army")
        for card in robins[:2]:
            self.trade(card, other, ROBIN)
        self.assertEqual(
            needs(), {"holders": 1, "needs": {a: 1, b: 0}}, "Robin can't give it"
        )
        stranger = self.client.get(
            f"/servers/{self.code}/trading-post/needs/{wanted}",
            headers=player("auth0|stranger"),
        )
        self.assertIn(stranger.status_code, (403, 404))

    def test_the_cards_you_miss_for_a_call(self) -> None:
        call = self.trading_post()["calls"][0]
        self.give(ADMIN, self.pool[:2])
        self.give(ROBIN, self.pool[1:4])

        def get(path: str, subject: str = ADMIN):
            return self.client.get(
                f"/servers/{self.code}/trading-post/{path}", headers=player(subject)
            )

        def missing(call: dict = call) -> list[dict]:
            response = get(f"calls/{call['id']}/missing")
            self.assertEqual(response.status_code, 200, response.text)
            return response.json()["entries"]

        def blanks(call: dict = call) -> list[dict]:
            return [
                e
                for e in get("album").json()["entries"]
                if e["kind"] == "card" and e["week"] == call["week"] and not e["copies"]
            ]

        self.assertEqual(missing(), blanks(), "as the album shows them")
        self.assertEqual({e["holders"] for e in missing()}, {0, 1})
        self.assertNotIn(str(self.pool[0]), {e["id"] for e in missing()})
        self.assertEqual(get(f"calls/{uuid.uuid4()}/missing").status_code, 404)

        def queries() -> int:
            count = 0

            def add(*_) -> None:
                nonlocal count
                count += 1

            event.listen(self.engine, "before_cursor_execute", add)
            try:
                missing()
            finally:
                event.remove(self.engine, "before_cursor_execute", add)
            return count

        before = queries()
        self.assertLess(before, 20)
        self.give(ADMIN, self.pool[4:6])
        # Later weeks don't change the numbers, nor cost more.
        for _ in range(7):
            self.next_day()
        self.assertEqual(missing(), blanks())
        self.assertEqual(queries(), before)
        # A later week is numbered after the ones before it. This game has no
        # challengers in its second week: it gets the first one's.
        with self.session_factory() as session:
            server = self.server(session)
            [first] = [
                w for w in campaign_worlds.worlds(session, server) if w.week == 7
            ]
            later = CampaignWorld(server_id=server.id, week=14, data=first.data)
            with mock.patch(
                "app.trading_post.card_worlds", return_value=[later, first]
            ):
                entries = album.entries(session, server, 29)
                self.assertEqual({e.week for e in entries if e.season}, {7, 14})
                for week in (7, 14):
                    self.assertEqual(
                        album.entries_of(session, server, 29, week),
                        [e for e in entries if e.week == week],
                    )

    def test_three_trades_a_day(self) -> None:
        cards = self.give(ADMIN, self.pool[: rules.TRADES_PER_DAY + 1])
        trades = [self.trade(c, self.pool[-1]) for c in cards[: rules.TRADES_PER_DAY]]
        self.assertEqual(self.trades()["trades_left"], 0)
        self.assertEqual(
            self.answer(trades[0]["id"], "withdraw", ADMIN).status_code, 200
        )
        response = self.put_up(cards[-1], self.pool[-1])
        self.assertEqual(response.status_code, 409, "a withdrawn trade counts too")
        self.assertIn("trades for today", response.json()["detail"])

        robins = self.give(ROBIN, [self.pool[-1]] * rules.TRADES_PER_DAY)
        for trade in trades[1:]:
            self.assertEqual(self.answer(trade["id"]).status_code, 200)
        self.assertEqual(self.trades(ROBIN)["trades_left"], rules.TRADES_PER_DAY - 2)
        # The most recent copies went first.
        self.trade(robins[0], self.pool[0], ROBIN)
        self.assertEqual(self.trades(ROBIN)["trades_left"], 0)

        self.next_day()
        self.assertEqual(self.trades()["trades_left"], rules.TRADES_PER_DAY)
        self.trade(cards[-1], self.pool[-1])

    def test_a_trade_stays_open_a_day(self) -> None:
        trade = self.trade(self.give(ADMIN, self.pool[:1])[0], self.pool[1])
        self.give(ROBIN, self.pool[1:2])
        later = utc_now() + timedelta(hours=rules.TRADE_HOURS - 1)
        with mock.patch("app.routers.trading_post.utc_now", return_value=later):
            self.assertEqual(self.status(ROBIN)["trade_offers"], 1)
        later = utc_now() + timedelta(hours=rules.TRADE_HOURS + 1)
        with mock.patch("app.routers.trading_post.utc_now", return_value=later):
            self.assertEqual(self.status(ROBIN)["trade_offers"], 0)
            response = self.answer(trade["id"])
            self.assertEqual(response.status_code, 409)
            self.assertIn("isn't open", response.json()["detail"])
            self.assertEqual(self.trades()["trades"][0]["status"], "expired")
            self.assertEqual(self.trades(ROBIN)["trades"], [], "only yours stay")

    def test_withdrawn(self) -> None:
        card = self.give(ADMIN, self.pool[:1])
        self.give(ROBIN, self.pool[1:2])
        trade = self.trade(card[0], self.pool[1])
        self.assertEqual(self.answer(trade["id"], "withdraw").status_code, 409)
        response = self.answer(trade["id"], "withdraw", ADMIN)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["trades"][0]["status"], "withdrawn")
        self.assertEqual(self.answer(trade["id"]).status_code, 409)
        self.assertEqual(self.owner(card[0]), self.seat_id(ADMIN))
        self.assertEqual(self.answer(str(uuid.uuid4())).status_code, 409)

    def renewed(self, trade_id: str) -> dict:
        """Renews a trade and returns the one that takes its place."""
        response = self.answer(trade_id, "renew", ADMIN)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()["trades"][0]

    def assert_not_renewed(self, trade_id: str, why: str, subject: str = ADMIN):
        response = self.answer(trade_id, "renew", subject)
        self.assertEqual(response.status_code, 409, response.text)
        self.assertIn(why, response.json()["detail"])

    def test_renewing_an_open_trade(self) -> None:
        card = self.give(ADMIN, self.pool[:1])[0]
        self.give(ROBIN, self.pool[1:2])
        old = self.trade(card, self.pool[1])
        self.assert_not_renewed(old["id"], "isn't yours", ROBIN)
        self.assert_not_renewed(str(uuid.uuid4()), "No such trade")

        later = utc_now() + timedelta(hours=rules.TRADE_HOURS - 1)
        with mock.patch("app.routers.trading_post.utc_now", return_value=later):
            trade = self.renewed(old["id"])
        self.assertEqual(trade["status"], "open")
        self.assertEqual(trade["offered"]["id"], card)
        self.assertEqual(trade["wanted"]["id"], old["wanted"]["id"])
        shown = self.trades()
        self.assertEqual([t["id"] for t in shown["trades"]], [trade["id"]])
        self.assertEqual(
            shown["trades_left"], rules.TRADES_PER_DAY - 2, "the same day too"
        )
        self.assert_not_renewed(old["id"], "can't be renewed")
        self.assertEqual(self.answer(old["id"]).status_code, 409)

        # A full day from the renewal, not on top of the time left.
        with self.session_factory() as session:
            expires = session.get(Trade, uuid.UUID(trade["id"])).expires_at
        self.assertEqual(
            expires.replace(tzinfo=None),
            (later + timedelta(hours=rules.TRADE_HOURS)).replace(tzinfo=None),
        )

        again = self.renewed(trade["id"])
        self.assertEqual(self.trades()["trades_left"], 0)
        self.assert_not_renewed(again["id"], "trades for today")
        self.assertEqual(self.trades()["trades"][0]["status"], "open", "it stays up")
        self.assertEqual(self.answer(again["id"]).status_code, 200)
        self.assert_not_renewed(again["id"], "can't be renewed")

    def test_renewing_an_expired_trade(self) -> None:
        card = self.give(ADMIN, self.pool[:1])[0]
        self.give(ROBIN, self.pool[1:2])
        old = self.trade(card, self.pool[1])
        withdrawn = self.trade(self.give(ADMIN, self.pool[2:3])[0], self.pool[1])
        self.answer(withdrawn["id"], "withdraw", ADMIN)
        self.assert_not_renewed(withdrawn["id"], "can't be renewed")
        with self.session_factory() as session:
            row = session.get(Trade, uuid.UUID(old["id"]))
            row.expires_at = utc_now() - timedelta(hours=1)
            session.commit()
        self.next_day()
        self.assertEqual(self.status(ROBIN)["trade_offers"], 0)

        # Its card is up in another trade since.
        other = self.trade(card, self.pool[3])
        self.assert_not_renewed(old["id"], "another trade")
        self.answer(other["id"], "withdraw", ADMIN)

        left = self.trades()["trades_left"]
        trade = self.renewed(old["id"])
        self.assertEqual(self.trades()["trades_left"], left - 1)
        self.assertNotIn(old["id"], [t["id"] for t in self.trades()["trades"]])
        self.assertEqual(self.status(ROBIN)["trade_offers"], 1)
        self.assertEqual(self.answer(trade["id"]).status_code, 200)

    def test_an_expired_trade_is_renewed_only_while_listed(self) -> None:
        old = self.trade(self.give(ADMIN, self.pool[:1])[0], self.pool[1])
        with self.session_factory() as session:
            row = session.get(Trade, uuid.UUID(old["id"]))
            row.expires_at = utc_now() - timedelta(hours=1)
            session.commit()
        self.assertEqual(self.trades()["trades"][0]["status"], "expired")
        for _ in range(trades.LATELY_DAYS):
            self.next_day()
        self.assertEqual(self.trades()["trades"], [])
        self.assert_not_renewed(old["id"], "can't be renewed")

    def test_a_card_sent_in_an_army_cancels_its_trade(self) -> None:
        call = self.trading_post()["calls"][0]
        with self.session_factory() as session:
            row = session.get(CallToArms, uuid.UUID(call["id"]))
            pool = trading_post_cards(session, self.server(session))
            army = armies.solve(armies.call_of(row), pool)
        cards = self.give(ADMIN, [c.id for c in army])
        wanted = next(id for id in self.pool if id != army[0].id)
        trade = self.trade(cards[0], wanted)
        self.assertEqual(self.send(call["id"], cards).status_code, 200)
        with self.session_factory() as session:
            self.assertEqual(
                session.scalar(
                    select(Trade.status).where(Trade.id == uuid.UUID(trade["id"]))
                ),
                "cancelled",
            )
        self.give(ROBIN, [wanted])
        self.assertEqual(self.answer(trade["id"]).status_code, 409)
