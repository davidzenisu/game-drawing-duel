import uuid
from datetime import datetime
from typing import Annotated, Literal

from pydantic import BaseModel, StringConstraints, model_validator


class ReportSubmit(BaseModel):
    """A report of something another player of your server made or wrote."""

    # "drawing", "message" (a hurry's, to you), "suggestion", "comment" or
    # "player".
    kind: Literal["drawing", "message", "suggestion", "comment", "player"]
    # The id of what you report; for a player, their `position` instead.
    content_id: uuid.UUID | None = None
    position: int | None = None
    # Why, if you like.
    reason: Annotated[str, StringConstraints(strip_whitespace=True, max_length=500)] = (
        ""
    )

    @model_validator(mode="after")
    def _names_one(self) -> ReportSubmit:
        if self.kind == "player":
            if self.position is None:
                raise ValueError("Say which player")
        elif self.content_id is None:
            raise ValueError("Say what you report")
        return self


class ReportedContent(BaseModel):
    """Something reported, with all its reports, for the admins."""

    # The id of one of its reports, to decide them all.
    id: uuid.UUID
    server_code: str
    # Like `ReportSubmit.kind`; newer kinds may follow.
    kind: str
    # The id of the character, for its drawing.
    content_id: uuid.UUID
    # Who made or wrote it, by their name on the server.
    author: str
    # What it said when it was reported: a drawing's title, a player's name.
    text: str
    # How many players reported it, and what they said.
    reports: int
    reasons: list[str]
    # When it was reported last.
    reported_at: datetime
    # "removed" or "kept", once decided.
    decision: str | None


class ReportDecision(BaseModel):
    """Whether to remove what was reported, or keep it."""

    remove: bool


class ReceivedMessage(BaseModel):
    """A message another player sent you with a hurry lately."""

    id: uuid.UUID
    by_position: int
    day: int
    text: str


class ModerationResponse(BaseModel):
    """What the app needs for reporting and blocking on a server."""

    # The seats of the players you blocked.
    blocked_positions: list[int]
    # The messages you got lately, newest first, without blocked players'.
    messages: list[ReceivedMessage]
    # The characters whose drawing an admin removed: a kept copy is stale.
    removed_drawings: list[uuid.UUID]
    # Whether you decide about this server's reports, and how many wait.
    can_review: bool
    open_reports: int
