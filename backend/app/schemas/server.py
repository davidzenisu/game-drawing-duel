import uuid
from datetime import datetime
from typing import Annotated, Literal

from pydantic import BaseModel, StringConstraints, field_validator

from app.rules import MAX_PLAYERS, MIN_PLAYERS
from app.schemas.character import CharacterResponse

SeatName = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=50)
]


class ServerCreate(BaseModel):
    """The other players; the admin takes the first seat themselves."""

    other_names: list[SeatName]
    # Your name on this server; your account's first name when left out.
    your_name: SeatName | None = None
    # "speed" for a one-off session of about 20 minutes on timers.
    mode: Literal["regular", "speed"] = "regular"
    # A test session; only accounts with the admin permission make them.
    is_test: bool = False

    @field_validator("other_names")
    @classmethod
    def _check_count(cls, names: list[str]) -> list[str]:
        if not MIN_PLAYERS - 1 <= len(names) <= MAX_PLAYERS - 1:
            raise ValueError(
                f"A server has {MIN_PLAYERS} to {MAX_PLAYERS} players including you"
            )
        return names


class SeatResponse(BaseModel):
    position: int
    name: str
    joined: bool
    # Finished their setup drawings.
    setup_done: bool


class ServerResponse(BaseModel):
    code: str
    created_at: datetime
    mode: Literal["regular", "speed"]
    is_test: bool
    is_admin: bool
    # "lobby" while players join, "setup" once the admin started the setup,
    # "running" once everyone finished their setup drawings, "finished" once
    # a speed mode session is over, "cancelled" once a player cancelled it
    # and its game data was deleted.
    phase: Literal["lobby", "setup", "running", "finished", "cancelled"]
    # Speed mode: when the setup launches at the latest.
    setup_ends_at: datetime | None = None
    # The seat name of the player who cancelled the server.
    cancelled_by: str | None
    # Your seat, or null if you haven't joined (yet).
    your_position: int | None
    seats: list[SeatResponse]
    # Only in `GET /servers/mine`: whether the server waits on you, i.e. your
    # setup drawings or today's challenger title or drawing aren't done yet.
    waiting_on_you: bool = False


class AssignmentResponse(BaseModel):
    """A drawing you make during the initial setup."""

    id: uuid.UUID
    # An `app.rules.SetupPrompt`.
    prompt: str
    # The seat of the player to draw.
    subject_position: int
    # The assignment this one builds on (the alter is based on the basic).
    based_on: uuid.UUID | None
    # The starter prompt: what to show of the person drawn, e.g. "them by
    # night"; null if there was none for the prompt type.
    hint: str | None = None
    # Your drawing for it, once submitted.
    character: CharacterResponse | None


class CleanupResponse(BaseModel):
    """The codes of the servers that were deleted."""

    deleted: list[str]


class RecalculateResponse(BaseModel):
    """A server's stored markers after `POST /manage/servers/{code}/recalculate`
    (`Server.boosts_completed_through`, `Server.fights_completed_through`):
    null once cleared, the day completed through after `complete`."""

    boosts_completed_through: int | None
    fights_completed_through: int | None
