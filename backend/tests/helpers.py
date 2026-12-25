import sys
import time
import unittest
import zlib
from collections.abc import Callable, Hashable, Iterable
from dataclasses import dataclass
from typing import Any, ClassVar

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app import campaign_worlds, randomness, rules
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


@dataclass
class _Played:
    """A stretch of a game, as `ApiTestCase.play_once` left it."""

    database: bytes
    files: dict[str, tuple[bytes, str, dict[str, str]]]
    result: Any


def _app_now() -> dict[tuple[str, str], Any]:
    """Everything the app's modules hold, but the rules (`_rules_now`) and
    the randomness, which every test seeds."""
    return {
        (module, name): value
        for module, contents in list(sys.modules.items())
        if module.startswith("app.") and contents not in (rules, randomness)
        for name, value in vars(contents).items()
    }


_APP = _app_now()


def _app_patched() -> bool:
    """Whether a test replaced something in the app's modules."""
    return any(_APP.get(at, value) is not value for at, value in _app_now().items())


def _rules_now() -> tuple[tuple[str, str], ...]:
    """The rules as they are now, so a test that patches one never gets a
    game played by others."""
    return tuple(
        (name, getattr(value, "__qualname__", None) or repr(value))
        for name, value in vars(rules).items()
        if not name.startswith("__")
    )


class ApiTestCase(SeededTestCase):
    """Runs the API against an in-memory database, trusting the test key."""

    # What `play_once` played in this process, by what led to it.
    _played: ClassVar[dict[Hashable, _Played]] = {}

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
        # What was played since the empty database, as long as nothing else
        # changed it (`play_once`).
        self._history: tuple[Hashable, ...] | None = ()
        self.files = MemoryFileStore()
        self._keep_state()
        self.play_once(self._create_tables)
        # Tests share the worlds of the games played once, by ID: what one
        # changes in them must not reach the next.
        campaign_worlds._kept.clear()
        self.session_factory = sessionmaker(bind=self.engine, expire_on_commit=False)

        def override_get_db():
            with self.session_factory() as session:
                yield session

        public_key = _KEY.public_key()
        app.dependency_overrides[get_db] = override_get_db
        app.dependency_overrides[get_file_store] = lambda: self.files
        app.dependency_overrides[get_token_verifier] = lambda: TokenVerifier(
            ISSUER, AUDIENCE, lambda _token: public_key
        )
        self.client = TestClient(app)

    def tearDown(self) -> None:
        app.dependency_overrides.clear()
        self.engine.dispose()

    def _create_tables(self) -> None:
        Base.metadata.create_all(self.engine)

    def play_once[**P, T](
        self, play: Callable[P, T], *args: P.args, **kwargs: P.kwargs
    ) -> T:
        """Calls `play`, a method of the test that plays a stretch of the
        game (a setup, some days), once per process: the next tests that ask
        for it from the same point get a copy of the database and the files
        it left, and what it returned, without playing it again.

        Playing takes most of the tests' time, so do it for every stretch
        several tests start with. It's the same game for all of them: its
        chance is seeded from the stretch instead of the test's name.

        `play` may only change the database and the files: anything a test
        keeps in `self` has to be returned (and never changed). It's simply
        called if the test did something else to its game before, or replaced
        one of its own methods or something in the app's modules. Games
        played by a subclass's methods or by other `rules` (patched ones)
        are kept apart. What it can't see is a patched attribute of one of
        the app's classes: such a test has to call `play` directly."""
        name = play.__name__
        owner = next(c for c in type(self).__mro__ if name in vars(c))
        if (
            self._history is None
            or self._state() != self._kept_state
            or any(hasattr(owner, n) for n in vars(self) if not n.startswith("_"))
            or _app_patched()
        ):
            self._history = None
            return play(*args, **kwargs)
        overridden = tuple(
            f"{method.__module__}.{method.__qualname__}"
            for n in dir(owner)
            if not n.startswith(("__", "test_"))
            and n != "setUp"
            and (method := getattr(type(self), n)) is not getattr(owner, n)
            and hasattr(method, "__qualname__")
        )
        step = (
            owner.__qualname__,
            name,
            args,
            tuple(sorted(kwargs.items())),
            overridden,
        )
        history = (*self._history, step)
        key = (history, _rules_now())
        played = self._played.get(key)
        connection = self.engine.raw_connection()
        try:
            database = connection.driver_connection
            if played is None:
                with randomness.seeded(zlib.crc32(repr(history).encode())):
                    result = play(*args, **kwargs)
                played = _Played(database.serialize(), dict(self.files.files), result)
                self._played[key] = played
            else:
                database.deserialize(played.database)
                self.files.files = dict(played.files)
        finally:
            connection.close()
        self._history = history
        self._keep_state()
        return played.result

    def _state(self) -> tuple[int, dict]:
        """Tells whether the game changed: the rows written so far, and the
        files."""
        connection = self.engine.raw_connection()
        try:
            return connection.driver_connection.total_changes, self.files.files
        finally:
            connection.close()

    def _keep_state(self) -> None:
        changes, files = self._state()
        self._kept_state = (changes, dict(files))

    def sign_up(self, subject: str = "auth0|alex", first_name: str = "Alex") -> dict:
        response = self.client.put(
            "/me", json={"first_name": first_name}, headers=bearer(make_token(subject))
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()
