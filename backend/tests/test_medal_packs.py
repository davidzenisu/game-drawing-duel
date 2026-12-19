from sqlalchemy import select

from app import campaign, rules, trading_post
from app.models import CampaignProgress, CampaignWorld, Card
from tests import test_trading_post as tp
from tests.test_arena import ArenaTestCase
from tests.test_fights import ADMIN, ROBIN

FULL = sorted(m.value for m in campaign.Medal)


class MedalPackApiTests(ArenaTestCase):
    """The card pack a campaign stage's three medals give, see
    `trading_post.medal_packs`."""

    # The Trading Post's helpers, without its tests.
    status = tp.TradingPostApiTests.status
    open_pack = tp.TradingPostApiTests.open_pack
    to_the_first_world = tp.TradingPostApiTests.to_the_first_world
    server = tp.ArmyApiTests.server
    seat_of = tp.ArmyApiTests.seat_of

    def earn(self, medals: list[str], stage: int = 1, week: int = 7) -> None:
        """Sets the admin's medals of a stage, as earned by clearing it."""
        with self.session_factory() as session:
            seat = self.seat_of(session, ADMIN)
            world = session.scalar(
                select(CampaignWorld).where(
                    CampaignWorld.server_id == self.server(session).id,
                    CampaignWorld.week == week,
                )
            )
            progress = session.scalar(
                select(CampaignProgress).where(
                    CampaignProgress.world_id == world.id,
                    CampaignProgress.seat_id == seat.id,
                    CampaignProgress.stage == stage,
                )
            ) or CampaignProgress(world_id=world.id, seat_id=seat.id, stage=stage)
            progress.cleared = True
            progress.medals = medals
            session.add(progress)
            session.commit()

    def test_three_medals_give_a_pack_once_its_world_s_cards_come(self) -> None:
        self.to_the_first_world()
        self.earn(FULL[:2])
        self.earn(FULL, stage=2)
        self.assertEqual(self.status()["packs"], 0, "not before week 7's cards")
        self.go_to_day(22)
        status = self.status()
        self.assertEqual(
            (status["packs"], status["medal_packs"], status["pack_weeks"]),
            (2, 1, [7, 7]),
            "the day's pack, then stage 2's: stage 1 lacks a medal",
        )
        self.assertEqual(self.status(ROBIN)["medal_packs"], 0, "yours only")

        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        with self.session_factory() as session:
            packs = set(session.scalars(select(Card.pack)))
        self.assertEqual(packs, {trading_post.DAILY}, "the day's pack first")

        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        opened = response.json()["opened"]
        self.assertEqual(len(opened), rules.CARD_PACK_SIZE)
        self.assertEqual({(c["week"], c["day"]) for c in opened}, {(7, 22)})
        with self.session_factory() as session:
            packs = set(session.scalars(select(Card.pack)))
        self.assertEqual(packs, {trading_post.DAILY, "medals:7:2"})
        status = response.json()["status"]
        self.assertEqual((status["packs"], status["pack_ready"]), (0, False))
        self.assertEqual(self.open_pack().status_code, 409, "opened once")

        # The third medal of stage 1 later; it waits however long.
        self.earn(FULL)
        self.go_to_day(40)
        status = self.status()
        self.assertEqual(status["medal_packs"], 1)
        self.assertEqual(status["packs"], rules.CARD_PACKS_KEPT + 1, "beyond the 5")
        self.assertEqual(status["pack_weeks"][-1], 7, "its own world's week")
        for _ in range(rules.CARD_PACKS_KEPT):
            self.assertEqual(self.open_pack().status_code, 200)
        response = self.open_pack()
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(
            {(c["week"], c["day"]) for c in response.json()["opened"]},
            {(7, 40)},
            "week 7's cards, though newer weeks came",
        )
        self.assertEqual(self.status()["packs"], 0)

        # Its progress reset and earned again, it isn't given twice.
        with self.session_factory() as session:
            for progress in session.scalars(select(CampaignProgress)):
                session.delete(progress)
            session.commit()
        self.earn(FULL)
        self.assertEqual(self.status()["medal_packs"], 0)
