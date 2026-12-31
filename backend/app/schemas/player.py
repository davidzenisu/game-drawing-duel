import uuid
from datetime import datetime
from typing import Annotated

from pydantic import BaseModel, ConfigDict, StringConstraints

FirstName = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=50)
]


class PlayerUpdate(BaseModel):
    first_name: FirstName
    # Whether they accept the current terms of use, and are 16 or older.
    # Leaving it out keeps what they accepted before.
    accept_terms: bool = False


class PlayerResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    first_name: str
    created_at: datetime


class MeResponse(PlayerResponse):
    """The signed-in player."""

    # Whether they may manage the prompt hints and premade titles
    # (`auth.CONTENT_PERMISSION`).
    can_edit_content: bool
    # Whether they may manage servers (`auth.ADMIN_PERMISSION`), which also
    # opens the offline mockup in the app.
    can_manage_servers: bool = False
    # Whether they accepted the current terms of use: the app asks them first.
    terms_accepted: bool = True
    # The tutorials they saw, by key, oldest first; see `PUT /me/tutorials`.
    tutorials_seen: list[str]
