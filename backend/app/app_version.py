"""Which versions of the installed app the API still answers.

The Android app sends its version with each request, as an installed app can
be older than the API for days, or for good. The web app sends none: it
always loads the version that was deployed with the API."""

import re

from fastapi import FastAPI, Request, status
from fastapi.responses import JSONResponse

HEADER = "X-App-Version"

# Raise it to the version that adapts the app to a breaking change of the API
# (see "Changing the API" in AGENTS.md), and only then: every player with an
# older app has to update before they can go on.
LOWEST_SUPPORTED = "0.122.0"


def _parts(version: str) -> tuple[int, ...] | None:
    if not re.fullmatch(r"[0-9]{1,9}(\.[0-9]{1,9}){2}", version):
        return None
    return tuple(int(part) for part in version.split("."))


def is_supported(version: str | None, lowest: str) -> bool:
    """Whether the API answers an app of `version`. One that can't be read is
    answered: better a possible error than a player locked out."""
    parts = _parts(version or "")
    return parts is None or parts >= _parts(lowest)


def configure_app_versions(
    application: FastAPI, lowest: str = LOWEST_SUPPORTED
) -> None:
    """Answers apps older than `lowest` with a 426, whatever they ask for:
    before the sign-in is checked, and for paths that are gone too."""

    @application.middleware("http")
    async def refuse_old_apps(request: Request, call_next):
        if is_supported(request.headers.get(HEADER), lowest):
            return await call_next(request)
        return JSONResponse(
            status_code=status.HTTP_426_UPGRADE_REQUIRED,
            content={
                "detail": "This version of the app is too old. Update it to go on."
            },
        )
