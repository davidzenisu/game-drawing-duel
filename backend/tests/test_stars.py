import uuid
from unittest.mock import patch

from sqlalchemy import select

from app import randomness, rules
from app.models import Fight, Player, Server, ServerSeat, StarGrant
from tests.helpers import bearer, make_token
from tests.test_drawing_uploads import SKETCH
from tests.test_fights import PLAYERS, SAM, FightTestCase
from tests.test_setup import ADMIN


class StarTests(FightTestCase):
    """Day 3 of a test session: everyone drew a challenger yesterday."""

    def stars(self, subject: str) -> int:
        return self.get(f"/servers/{self.code}/gacha", subject).json()["stars"]

    def write_prompt(self, subject: str):
        return self.post(
            "today/prompt", subject, {"subject_position": 0, "title": "Sauna Lord"}
        )

    def test_drawing_a_challenger_earns_three_stars(self) -> None:
        self.assertEqual(self.stars(SAM), 3, "yesterday's drawing")

    # Without the extra star for the players picked least (see `LeastPickedTests`).
    @patch("app.days.least_picked_seats", return_value=set())
    def test_writing_a_title_earns_three_stars_once_a_day(self, _) -> None:
        response = self.write_prompt(SAM)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(self.stars(SAM), 6)
        self.assertEqual(self.write_prompt(SAM).status_code, 409)
        self.assertEqual(self.stars(SAM), 6, "once")
        self.next_day()
        self.write_prompt(SAM)
        self.assertEqual(self.stars(SAM), 9, "and again the next day")


class ChallengerStarTests(FightTestCase):
    """The artist of a challenger that won its fight collects its stars."""

    def challengers(self, subject: str) -> list[dict]:
        return self.get(f"/servers/{self.code}/challengers", subject).json()

    def collect(self, challenger_id: str, subject: str):
        return self.post(f"challengers/{challenger_id}/stars", subject)

    def stars(self, subject: str) -> int:
        return self.get(f"/servers/{self.code}/gacha", subject).json()["stars"]

    def test_the_artist_collects_a_winning_challengers_stars_the_next_day(self) -> None:
        # Day 4: Alex loses against someone's challenger.
        self.next_day()
        challenger = self.today()["fight"]["challenger"]
        artist = PLAYERS[challenger["artist_position"]]
        with patch.object(rules, "team_stars", lambda team: 2):
            fight = self.pick(self.team(1)).json()["fight"]["yours"]
        self.assertFalse(fight["outcome"]["fighters_win"])
        # 2 stars against the challenger's 6: it won by 4.
        self.assertEqual(fight["outcome"]["challenger_stars"], 6)
        won = fight["outcome"]["victory_stars"]
        self.assertEqual(won, 4)

        def entry(subject: str) -> dict:
            return next(
                c
                for c in self.challengers(subject)
                if c["character"]["id"] == challenger["id"]
            )

        self.assertEqual(
            entry(artist)["stars_to_collect"], 0, "not before the day is over"
        )
        # Day 5: the artist collects them, once.
        self.next_day()
        self.assertEqual(entry(artist)["stars_to_collect"], won)
        self.assertNotIn(
            challenger["id"],
            [c["character"]["id"] for c in self.challengers(ADMIN)],
            "only for its artist",
        )
        before = self.stars(artist)
        response = self.collect(challenger["id"], artist)
        self.assertEqual(response.status_code, 200, response.text)
        collected = next(
            c
            for c in response.json()["items"]
            if c["character"]["id"] == challenger["id"]
        )
        self.assertEqual(
            (collected["stars_to_collect"], collected["stars_collected"]), (0, won)
        )
        self.assertEqual(self.stars(artist), before + won)
        self.assertEqual(
            response.json()["gacha"]["stars"], before + won, "no need to ask again"
        )
        self.collect(challenger["id"], artist)
        self.assertEqual(self.stars(artist), before + won, "once")
        self.assertEqual(self.collect(challenger["id"], ADMIN).status_code, 404)

    def stars_to_collect(self, challenger: dict) -> int:
        artist = PLAYERS[challenger["artist_position"]]
        return next(
            c
            for c in self.challengers(artist)
            if c["character"]["id"] == challenger["id"]
        )["stars_to_collect"]

    def test_a_challenger_gets_at_most_five_stars_and_none_for_a_tie(self) -> None:
        self.next_day()
        challenger = self.today()["fight"]["challenger"]
        with patch.object(rules, "team_stars", lambda team: 0):
            fight = self.pick(self.team(1)).json()["fight"]["yours"]
        self.assertEqual(fight["outcome"]["victory_stars"], 5, "won by 6")
        tied = self.today(SAM)["fight"]["challenger"]
        stars = 3 + self.boost_stars(tied["id"])
        with patch.object(rules, "team_stars", lambda team: stars):
            fight = self.pick(self.team(1, SAM), SAM).json()["fight"]["yours"]
        self.assertFalse(fight["outcome"]["fighters_win"], "ties go to the challenger")
        self.assertEqual(fight["outcome"]["victory_stars"], 0)
        self.next_day()
        self.assertEqual(self.stars_to_collect(challenger), 5)
        self.assertEqual(self.stars_to_collect(tied), 0, "a tie pays nothing")

    def test_fights_from_before_victory_stars_pay_the_challengers_stars(self) -> None:
        self.next_day()
        challenger = self.today()["fight"]["challenger"]
        with patch.object(rules, "team_stars", lambda team: 2):
            fight = self.pick(self.team(1)).json()["fight"]["yours"]
        with self.session_factory() as session:
            session.get(Fight, uuid.UUID(fight["id"])).victory_stars = None
            session.commit()
        self.next_day()
        self.assertEqual(self.stars_to_collect(challenger), 6, "not the 4 it won by")
        [result] = [r for r in self.today()["results"] if r["id"] == fight["id"]]
        self.assertEqual(result["outcome"]["victory_stars"], 6)

    def test_a_beaten_challenger_has_no_stars_to_collect(self) -> None:
        self.next_day()
        challenger = self.today()["fight"]["challenger"]
        artist = PLAYERS[challenger["artist_position"]]
        with patch.object(rules, "team_stars", lambda team: 99):
            self.pick(self.team(1))
        self.next_day()
        entry = next(
            c
            for c in self.challengers(artist)
            if c["character"]["id"] == challenger["id"]
        )
        self.assertEqual((entry["stars_to_collect"], entry["stars_collected"]), (0, 0))


class BuyPullTests(FightTestCase):
    """Day 3: everyone has their launch bonus and day 2's pull, and 3 stars."""

    def gacha(self, subject: str = ADMIN) -> dict:
        return self.get(f"/servers/{self.code}/gacha", subject).json()

    def buy(self, subject: str = ADMIN):
        return self.post("stars/pull", subject)

    def give_stars(self, stars: int, subject: str = ADMIN) -> None:
        with self.session_factory() as session:
            seat = session.scalars(
                select(ServerSeat)
                .join(Server)
                .join(Player, Player.id == ServerSeat.player_id)
                .where(Server.code == self.code, Player.auth0_id == subject)
            ).one()
            session.add(
                StarGrant(
                    seat_id=seat.id, reason=f"test:{randomness.new_id()}", stars=stars
                )
            )
            session.commit()

    def test_ten_stars_buy_a_pull_with_pulls_left(self) -> None:
        tickets = self.gacha()["tickets"]
        self.assertGreater(tickets, 0)
        self.give_stars(20)
        bought = self.buy()
        self.assertEqual(bought.status_code, 200, bought.text)
        self.assertEqual(
            (bought.json()["tickets"], bought.json()["stars"]), (tickets + 1, 13)
        )
        self.assertEqual(self.buy().json()["stars"], 3, "and again")
        short = self.buy()
        self.assertEqual(short.status_code, 409)
        self.assertEqual(short.json()["detail"], "1 pull costs 10 stars")
        self.assertEqual(self.gacha()["stars"], 3)
        self.assertEqual(self.gacha()["tickets"], tickets + 2)

    def test_several_pulls_at_once(self) -> None:
        tickets = self.gacha()["tickets"]
        self.give_stars(27)
        short = self.post("stars/pull", ADMIN, {"count": 4})
        self.assertEqual(short.status_code, 409)
        self.assertEqual(short.json()["detail"], "4 pulls cost 40 stars")
        bought = self.post("stars/pull", ADMIN, {"count": 3})
        self.assertEqual(bought.status_code, 200, bought.text)
        self.assertEqual(
            (bought.json()["tickets"], bought.json()["stars"]), (tickets + 3, 0)
        )
        self.give_stars(10)
        self.buy()
        with self.session_factory() as session:
            reasons = session.scalars(
                select(StarGrant.reason).where(StarGrant.reason.like("pull:%"))
            ).all()
        self.assertEqual(
            sorted(reasons), ["pull:1", "pull:2", "pull:3", "pull:4"], "numbered"
        )

    def test_a_pull_tops_up_the_pulls_it_is_short_of_with_stars(self) -> None:
        while self.gacha()["tickets"] > 3:
            self.post("pulls", ADMIN, {"count": min(self.gacha()["tickets"] - 3, 10)})
        tickets, total = self.gacha()["tickets"], self.gacha()["total_pulls"]
        self.give_stars(10 * (10 - tickets) - 3 - 1)
        short = self.post("pulls", ADMIN, {"count": 10, "top_up": True})
        self.assertEqual(short.status_code, 409, "a star short")
        self.assertEqual(self.gacha()["tickets"], tickets, "nothing bought")
        self.assertEqual(
            self.post("pulls", ADMIN, {"count": 10}).status_code, 409, "only when asked"
        )
        self.give_stars(1)
        response = self.post("pulls", ADMIN, {"count": 10, "top_up": True})
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(len(response.json()["outcomes"]), 10)
        gacha = response.json()["gacha"]
        self.assertEqual((gacha["tickets"], gacha["stars"]), (0, 0))
        self.assertEqual(gacha["total_pulls"], total + 10, "counts towards the pity")

    def test_a_pull_with_enough_pulls_spends_no_stars(self) -> None:
        response = self.post("pulls", ADMIN, {"count": 1, "top_up": True})
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["gacha"]["stars"], 3)


class ChallengerRetryTests(FightTestCase):
    """Day 3: before sending today's challenger, players pay stars to draw it
    again. Everyone has the 3 stars of yesterday's drawing."""

    def retry(self, subject: str = SAM):
        return self.post("today/challenger/retry", subject)

    def draw(self, subject: str = SAM):
        return self.client.put(
            f"/servers/{self.code}/today/challenger",
            json={"sketch": SKETCH},
            headers=bearer(make_token(subject)),
        )

    def stars(self, subject: str = SAM) -> int:
        return self.get(f"/servers/{self.code}/gacha", subject).json()["stars"]

    def give_stars(self, stars: int, subject: str = SAM) -> None:
        with self.session_factory() as session:
            seat = session.scalar(
                select(ServerSeat)
                .join(Server)
                .join(Player, ServerSeat.player_id == Player.id)
                .where(Server.code == self.code, Player.auth0_id == subject)
            )
            session.add(
                StarGrant(
                    seat_id=seat.id, reason=f"test:{randomness.new_id()}", stars=stars
                )
            )
            session.commit()

    def to_draw(self, subject: str = SAM) -> dict:
        return self.today(subject)["to_draw"]

    def test_retries_cost_one_two_then_three_stars_up_to_three_a_day(self) -> None:
        self.give_stars(3)
        self.assertEqual(
            (self.to_draw()["retries"], self.to_draw()["retry_stars"]), (0, 1)
        )
        for n, price, left in ((1, 1, 5), (2, 2, 3), (3, 3, 0)):
            response = self.retry()
            self.assertEqual(response.status_code, 200, response.text)
            self.assertEqual(response.json()["gacha"]["stars"], left, f"retry {n}")
            self.assertEqual(response.json()["to_draw"]["retries"], n)
        self.assertIsNone(self.to_draw()["retry_stars"], "all used")
        self.give_stars(10)
        response = self.retry()
        self.assertEqual(response.status_code, 409)
        self.assertIn("as often as you can", response.json()["detail"])
        self.assertEqual(self.stars(), 10)

    def test_the_retries_start_over_the_next_day(self) -> None:
        self.give_stars(3)
        for _ in range(3):
            self.retry()
        self.next_day()
        self.give_stars(1)
        self.assertEqual(
            (self.to_draw()["retries"], self.to_draw()["retry_stars"]), (0, 1)
        )
        self.assertEqual(self.retry().status_code, 200)

    def test_a_retry_needs_its_stars(self) -> None:
        self.retry()
        self.retry()
        self.assertEqual(self.stars(), 0)
        response = self.retry()
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["detail"], "A retry costs 3 stars")
        self.assertEqual(self.to_draw()["retries"], 2)

    def test_no_retry_once_the_challenger_is_sent(self) -> None:
        self.retry()
        response = self.draw()
        self.assertEqual(response.status_code, 200, response.text)
        to_draw = response.json()["to_draw"]
        self.assertEqual((to_draw["retries"], to_draw["retry_stars"]), (1, None))
        self.assertEqual(response.json()["gacha"]["stars"], 2 + 3, "rewarded once")
        response = self.retry()
        self.assertEqual(response.status_code, 409)
        self.assertEqual(
            response.json()["detail"], "You drew today's challenger already"
        )
        self.assertEqual(self.stars(), 5)

    def test_retries_are_each_players_own(self) -> None:
        self.retry(SAM)
        self.assertEqual(self.to_draw(ADMIN)["retries"], 0)
        self.assertEqual(self.stars(ADMIN), 3)
