from pydantic import BaseModel


class ModerationResponse(BaseModel):
    """What the app needs for blocking players on a server."""

    # The seats of the players you blocked.
    blocked_positions: list[int]
