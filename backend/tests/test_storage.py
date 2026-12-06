import unittest
from types import SimpleNamespace

from azure.core.exceptions import ServiceRequestError

from app.storage import (
    BATCH_SIZE,
    AzureBlobFileStore,
    MemoryFileStore,
    StorageUnavailable,
    delete_many_quietly,
)
from tests.helpers import SeededTestCase


class FakeContainer:
    """Answers batch deletes like a blob container: 202, or 404 for the
    names in `missing`, or `failing`'s status."""

    def __init__(self, missing=(), failing=None, error=None) -> None:
        self.batches: list[tuple[str, ...]] = []
        self.missing = set(missing)
        self.failing = failing or {}
        self.error = error

    def delete_blobs(self, *names: str, raise_on_any_failure: bool = True):
        assert not raise_on_any_failure
        if self.error:
            raise self.error
        self.batches.append(names)
        return iter(
            SimpleNamespace(
                status_code=self.failing.get(n, 404 if n in self.missing else 202)
            )
            for n in names
        )


def azure_store(container: FakeContainer) -> AzureBlobFileStore:
    store = object.__new__(AzureBlobFileStore)
    store._container = container
    return store


class DeleteManyTests(SeededTestCase):
    def test_blobs_are_deleted_in_batches(self) -> None:
        container = FakeContainer()
        names = [f"drawing-{i}" for i in range(BATCH_SIZE * 2 + 1)]
        azure_store(container).delete_many(names)
        self.assertEqual(
            [len(batch) for batch in container.batches], [BATCH_SIZE, BATCH_SIZE, 1]
        )
        self.assertEqual([n for batch in container.batches for n in batch], names)

    def test_missing_blobs_are_fine(self) -> None:
        container = FakeContainer(missing={"gone"})
        azure_store(container).delete_many(["gone", "there"])

    def test_other_failures_raise(self) -> None:
        with self.assertRaises(StorageUnavailable):
            azure_store(FakeContainer(failing={"locked": 409})).delete_many(
                ["locked", "there"]
            )
        with self.assertRaises(StorageUnavailable):
            azure_store(FakeContainer(error=ServiceRequestError("down"))).delete_many(
                ["there"]
            )

    def test_nothing_to_delete_sends_nothing(self) -> None:
        container = FakeContainer()
        azure_store(container).delete_many([])
        self.assertEqual(container.batches, [])

    def test_quietly_logs_failures(self) -> None:
        store = azure_store(FakeContainer(error=ServiceRequestError("down")))
        with self.assertLogs("app.storage", "ERROR"):
            delete_many_quietly(store, ["there"])

    def test_the_memory_store_deletes_them_too(self) -> None:
        store = MemoryFileStore()
        for name in ("a", "b", "c"):
            store.upload(name, b"{}", content_type="application/json", metadata={})
        store.delete_many(["a", "c", "missing"])
        self.assertEqual(list(store.files), ["b"])


if __name__ == "__main__":
    unittest.main()
