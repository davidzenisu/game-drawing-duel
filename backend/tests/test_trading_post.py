from sqlalchemy import select

from app import campaign, campaign_worlds, rules, trading_post
from app.models import CampaignWorld, Card
from tests.helpers import SeededTestCase, bearer, make_token
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, ROBIN


class CardRuleTests(SeededTestCase):
    """The cards' rarities, see `app/rules.py`."""

    def test_a_card_s_rarity_goes_by_its_stars(self) -> None:
        self.assertEqual(rules.card_tier(3), rules.CardRarity.COMMON)
        self.assertEqual(rules.card_tier(5), rules.CardRarity.COMMON)
        self.assertEqual(rules.card_tier(6), rules.CardRarity.SILVER)
        self.assertEqual(rules.card_tier(9), rules.CardRarity.SILVER)
        self.assertEqual(rules.card_tier(10), rules.CardRarity.GOLD)
        self.assertEqual(rules.card_tier(15), rules.CardRarity.GOLD)

    def test_a_week_reaches_the_trading_post_a_week_after_its_world(self) -> None:
        # Week 7's Arena runs to day 14, its world opens on day 15.
        self.assertEqual(trading_post.opens_on(7), 22)


# For now the Trading Post is only for accounts that manage servers.
MANAGER = ["read:api", "manage:servers"]


def manager(subject: str = ADMIN) -> dict[str, str]:
    return bearer(make_token(subject, permissions=MANAGER))


class TradingPostApiTests(ArenaTestCase):
    """The Trading Post's routes, see `app/routers/trading_post.py`."""

    def trading_post(self, subject: str = ADMIN) -> dict:
        response = self.client.get(f"/servers/{self.code}/trading-post", headers=manager(subject))
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def status(self, subject: str = ADMIN) -> dict:
        response = self.client.get(f"/servers/{self.code}/trading-post/status", headers=manager(subject))
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def open_pack(self, subject: str = ADMIN):
        return self.client.post(f"/servers/{self.code}/trading-post/pack", headers=manager(subject))

    def to_the_first_world(self) -> None:
        self.pull_launch_bonus()
        self.go_to_day(8)
        self.vote_all_week()
        self.next_day()

    def test_only_for_accounts_that_manage_servers_for_now(self) -> None:
        for path in ("trading-post", "trading-post/status"):
            response = self.client.get(f"/servers/{self.code}/{path}", headers=bearer(make_token(ADMIN)))
            self.assertEqual(response.status_code, 403, path)
        response = self.client.post(f"/servers/{self.code}/trading-post/pack", headers=bearer(make_token(ADMIN)))
        self.assertEqual(response.status_code, 403)
        self.assertNotIn("trading_post", self.today(), "the day doesn't tell")

    def test_closed_until_the_first_week_reaches_it(self) -> None:
        self.to_the_first_world()
        status = self.status()
        self.assertEqual(status, {"opens_on": 22, "open": False, "pack_ready": False})
        self.assertEqual(self.trading_post()["cards"], [])
        response = self.open_pack()
        self.assertEqual(response.status_code, 409)
        self.assertIn("isn't open yet", response.json()["detail"])

    def test_a_pack_of_the_week_s_challengers_a_day(self) -> None:
        self.to_the_first_world()
        self.go_to_day(22)
        self.assertEqual(self.status(), {"opens_on": 22, "open": True, "pack_ready": True})

        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        opened = body["opened"]
        self.assertEqual(len(opened), rules.CARD_PACK_SIZE)
        self.assertEqual(body["cards"], opened, "your only cards")
        self.assertFalse(body["status"]["pack_ready"])

        with self.session_factory() as session:
            world = session.scalar(select(CampaignWorld).where(CampaignWorld.week == 7))
            roles = campaign.roles(world.data)
            foes = campaign_worlds.foes_of(world)
        for card in opened:
            id = card["character"]["id"]
            self.assertIn(id, foes, "a challenger of the world, never a crowned one")
            self.assertEqual(card["week"], 7)
            self.assertEqual(card["day"], 22)
            self.assertEqual(card["role"], roles[id].value)
            self.assertEqual(card["stars"], foes[id].total)
            self.assertEqual(card["rarity"], rules.card_tier(foes[id].total).value)
            self.assertEqual(card["character"]["rarity"], "hero", "shown as a challenger")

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
        self.assertEqual([c["day"] for c in cards[: rules.CARD_PACK_SIZE]], [23] * rules.CARD_PACK_SIZE, "newest first")

    def test_missed_days_don_t_pile_up(self) -> None:
        self.to_the_first_world()
        self.go_to_day(25)
        self.assertEqual(self.open_pack().status_code, 200)
        with self.session_factory() as session:
            self.assertEqual(len(session.scalars(select(Card)).all()), rules.CARD_PACK_SIZE)
