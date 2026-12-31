"""Deletes a player's Auth0 user, through Auth0's Management API.

Needs a machine-to-machine client that may only delete users
(`delete:users`), from the infrastructure repository. The domain is the
tenant's own: the API isn't served on a custom domain."""

import json
import logging
import os
from typing import Annotated, Protocol
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import Request, urlopen

from fastapi import Depends, HTTPException, status

logger = logging.getLogger("app")

_TIMEOUT = 10


class AccountsUnavailable(Exception):
    pass


class Accounts(Protocol):
    def delete(self, auth0_id: str) -> None:
        """Deletes the user. One that's already gone is fine. Raises
        `AccountsUnavailable`."""


class Auth0Accounts:
    def __init__(self, domain: str, client_id: str, client_secret: str) -> None:
        self._api = f"https://{domain}/api/v2/"
        self._token_url = f"https://{domain}/oauth/token"
        self._client_id = client_id
        self._client_secret = client_secret

    def _token(self) -> str:
        body = {
            "grant_type": "client_credentials",
            "client_id": self._client_id,
            "client_secret": self._client_secret,
            "audience": self._api,
        }
        request = Request(
            self._token_url,
            data=json.dumps(body).encode(),
            headers={"Content-Type": "application/json"},
        )
        with urlopen(request, timeout=_TIMEOUT) as response:
            return json.load(response)["access_token"]

    def delete(self, auth0_id: str) -> None:
        try:
            request = Request(
                f"{self._api}users/{quote(auth0_id, safe='')}",
                method="DELETE",
                headers={"Authorization": f"Bearer {self._token()}"},
            )
            with urlopen(request, timeout=_TIMEOUT):
                pass
        except HTTPError as error:
            error.close()
            # The status only: the answer could name the user.
            raise AccountsUnavailable(f"Auth0 answered {error.code}") from error
        except (OSError, ValueError, KeyError) as error:
            raise AccountsUnavailable("No usable answer from Auth0") from error


def get_accounts() -> Accounts:
    domain = os.getenv("AUTH0_MANAGEMENT_DOMAIN")
    client_id = os.getenv("AUTH0_MANAGEMENT_CLIENT_ID")
    client_secret = os.getenv("AUTH0_MANAGEMENT_CLIENT_SECRET")
    if not domain or not client_id or not client_secret:
        raise HTTPException(
            status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Deleting accounts is not configured",
        )
    return Auth0Accounts(domain, client_id, client_secret)


Auth0Users = Annotated[Accounts, Depends(get_accounts)]
