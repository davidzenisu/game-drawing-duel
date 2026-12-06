import time
import unittest
import zlib
from collections.abc import Iterable
from typing import Any

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app import randomness
from app.auth import TokenVerifier, get_token_verifier
from app.database import SCHEMA, Base, get_db
from app.main import app
from app.storage import MemoryFileStore, get_file_store

ISSUER = "https://tenant.example.auth0.com/"
AUDIENCE = "https://api.drawing-duel.example"

_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
_OTHER_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)


def make_token(
    subject: str = "auth0|alex",
    *,
    audience: str = AUDIENCE,
    issuer: str = ISSUER,
    expires_in: int = 3600,
    signed_by_other_key: bool = False,
    permissions: list[str] | None = None,
    **claims: Any,
) -> str:
    now = int(time.time())
    payload = {
        "sub": subject,
        "aud": audience,
        "iss": issuer,
        "iat": now,
        "exp": now + expires_in,
        "permissions": ["read:api"] if permissions is None else permissions,
        **claims,
    }
    key = _OTHER_KEY if signed_by_other_key else _KEY
    return jwt.encode(payload, key, algorithm="RS256")


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


class SeededTestCase(unittest.TestCase):
    """The app's randomness (`app.randomness`: pulls, setup, IDs and the
    chance keyed on them) seeded from the test's name, so each test gets
    the same on every run, whatever runs before it."""

    def setUp(self) -> None:
        super().setUp()
        self.enterContext(randomness.seeded(zlib.crc32(self.id().encode())))

    def first[T](self, items: Iterable[T], what: str) -> T:
        """The first of `items`, a precondition on random state (a
        collection, the pulls): if there's none, the test fails saying what
        was missing, instead of with a `StopIteration` or `IndexError`."""
        for item in items:
            return item
        self.fail(f"No {what} in this test's seeded game: build it, or check the seed")


class ApiTestCase(SeededTestCase):
    """Runs the API against an in-memory database, trusting the test key."""

    def setUp(self) -> None:
        super().setUp()
        self.engine = create_engine(
            "sqlite://",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
            # SQLite has no schemas: the game's tables go in the main one.
            execution_options={"schema_translate_map": {SCHEMA: None}},
        )
        # Foreign keys as in PostgreSQL, cascades included.
        event.listen(
            self.engine,
            "connect",
            lambda connection, _record: connection.execute("PRAGMA foreign_keys=ON"),
        )
        Base.metadata.create_all(self.engine)
        self.session_factory = sessionmaker(bind=self.engine, expire_on_commit=False)

        def override_get_db():
            with self.session_factory() as session:
                yield session

        public_key = _KEY.public_key()
        app.dependency_overrides[get_db] = override_get_db
        self.files = MemoryFileStore()
        app.dependency_overrides[get_file_store] = lambda: self.files
        app.dependency_overrides[get_token_verifier] = lambda: TokenVerifier(
            ISSUER, AUDIENCE, lambda _token: public_key
        )
        self.client = TestClient(app)

    def tearDown(self) -> None:
        app.dependency_overrides.clear()
        self.engine.dispose()

    def sign_up(self, subject: str = "auth0|alex", first_name: str = "Alex") -> dict:
        response = self.client.put(
            "/me", json={"first_name": first_name}, headers=bearer(make_token(subject))
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()
