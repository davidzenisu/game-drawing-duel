import random
import unittest

from app import randomness


class RandomnessTests(unittest.TestCase):
    """`app.randomness`: the system's in the game, seeded in tests (#464)."""

    def test_the_game_gets_the_systems_randomness(self) -> None:
        self.assertIsInstance(randomness.rng(), random.SystemRandom)
        ids = {randomness.new_id() for _ in range(100)}
        self.assertEqual(len(ids), 100)
        self.assertEqual({i.version for i in ids}, {4})

    def test_a_seed_gives_the_same_randomness_every_time(self) -> None:
        def draw() -> tuple:
            with randomness.seeded(464):
                return (
                    [randomness.new_id() for _ in range(3)],
                    randomness.rng().sample(range(100), 5),
                    randomness.rng().random(),
                )

        first = draw()
        self.assertEqual(draw(), first)
        self.assertEqual({i.version for i in first[0]}, {4})
        with randomness.seeded(465):
            self.assertNotEqual(randomness.new_id(), first[0][0])

    def test_the_seed_ends_with_its_block(self) -> None:
        with randomness.seeded(1):
            with randomness.seeded(2):
                inner = randomness.rng()
            self.assertIsNot(randomness.rng(), inner, "the outer seed again")
            self.assertNotIsInstance(randomness.rng(), random.SystemRandom)
        self.assertIsInstance(randomness.rng(), random.SystemRandom)
