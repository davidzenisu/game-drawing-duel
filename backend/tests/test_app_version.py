from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.app_version import (
    HEADER,
    LOWEST_SUPPORTED,
    configure_app_versions,
    is_supported,
)
from app.main import app
from tests.helpers import SeededTestCase


class AppVersionTests(SeededTestCase):
    def setUp(self) -> None:
        application = FastAPI()
        configure_app_versions(application, lowest="0.130.0")

        @application.get("/me")
        def me() -> str:
            return "Pat"

        self.client = TestClient(application)

    def _status(self, version: str, path: str = "/me") -> int:
        return self.client.get(path, headers={HEADER: version}).status_code

    def test_an_app_that_is_too_old_is_told_to_update(self) -> None:
        response = self.client.get("/me", headers={HEADER: "0.129.9"})
        self.assertEqual(response.status_code, 426)
        self.assertIn("too old", response.json()["detail"])
        self.assertEqual(self._status("0.99.0"), 426, "compared as numbers")

    def test_a_path_that_is_gone_tells_old_apps_to_update_too(self) -> None:
        self.assertEqual(self._status("0.129.0", "/gone"), 426)
        self.assertEqual(self._status("0.130.0", "/gone"), 404)

    def test_the_lowest_version_and_newer_ones_are_answered(self) -> None:
        for version in ("0.130.0", "0.130.1", "1.0.0"):
            self.assertEqual(self._status(version), 200, version)

    def test_the_web_app_and_unreadable_versions_are_answered(self) -> None:
        self.assertEqual(self.client.get("/me").status_code, 200)
        for version in ("", "dev", "0.129", "0.1.0-beta"):
            self.assertEqual(self._status(version), 200, version)

    def test_the_api_refuses_old_apps_before_their_sign_in(self) -> None:
        client = TestClient(app)
        self.assertEqual(client.get("/me", headers={HEADER: "0.0.1"}).status_code, 426)
        current = client.get("/me", headers={HEADER: app.version})
        self.assertNotEqual(current.status_code, 426)

    def test_the_lowest_version_is_one_players_can_have(self) -> None:
        self.assertTrue(is_supported(app.version, LOWEST_SUPPORTED))
