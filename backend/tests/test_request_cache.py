
from sqlalchemy import create_engine
from sqlalchemy.orm import Session

from app.request_cache import cached
from tests.helpers import SeededTestCase


class RequestCacheTests(SeededTestCase):
    def setUp(self) -> None:
        self.engine = create_engine("sqlite://")
        self.session = Session(self.engine)
        self.addCleanup(self.engine.dispose)
        self.addCleanup(self.session.close)
        self.computed = 0

    def value(self) -> int:
        self.computed += 1
        return self.computed

    def test_a_value_is_computed_once_per_transaction(self) -> None:
        self.assertEqual(cached(self.session, "key", self.value), 1)
        self.assertEqual(cached(self.session, "key", self.value), 1)
        self.assertEqual(cached(self.session, "other", self.value), 2)

    def test_ending_the_transaction_drops_the_values(self) -> None:
        for end in (self.session.commit, self.session.rollback):
            with self.subTest(end.__name__):
                before = cached(self.session, "key", self.value)
                self.session.connection()  # Begins a transaction to end.
                end()
                self.assertEqual(cached(self.session, "key", self.value), before + 1)
