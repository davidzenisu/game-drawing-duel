import unittest

from sqlalchemy import ForeignKeyConstraint, Table

import app.models  # noqa: F401  (registers every model on Base.metadata)
from app.database import Base
from tests.helpers import SeededTestCase


def _leading_columns(table: Table) -> set[str]:
    """The columns an index of the table starts with: its indexes, primary
    key and unique constraints all serve lookups on their first column."""
    leading = {next(iter(index.columns)).name for index in table.indexes}
    for constraint in table.constraints:
        columns = list(getattr(constraint, "columns", []))
        if columns and not isinstance(constraint, ForeignKeyConstraint):
            leading.add(columns[0].name)
    leading |= {column.name for column in table.columns if column.unique}
    return leading


class IndexTests(SeededTestCase):
    def test_every_cascading_foreign_key_is_indexed(self) -> None:
        # PostgreSQL doesn't index foreign keys by itself, and deleting a
        # server cascades through all of them.
        missing = [
            f"{table.name}.{key.parent.name}"
            for table in Base.metadata.sorted_tables
            for key in table.foreign_keys
            if key.ondelete == "CASCADE"
            and key.parent.name not in _leading_columns(table)
        ]
        self.assertEqual(missing, [])

    def test_the_hot_lookups_have_their_indexes(self) -> None:
        indexes = {
            (table.name, tuple(column.name for column in index.columns))
            for table in Base.metadata.sorted_tables
            for index in table.indexes
        }
        for expected in [
            ("character", ("server_id", "day")),
            ("hurry", ("target_seat_id", "day")),
            ("arena_vote", ("server_id", "week")),
            ("fight", ("day",)),
            ("fight", ("challenger_id",)),
            ("server_seat", ("player_id",)),
        ]:
            with self.subTest(expected):
                self.assertIn(expected, indexes)


if __name__ == "__main__":
    unittest.main()
