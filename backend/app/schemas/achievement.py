from pydantic import BaseModel

from app.schemas.gacha import GachaResponse


class AchievementResponse(BaseModel):
    """One of your achievements (`app.achievements`) and its reward."""

    # Names it, e.g. "artist:2" or "wins:3"; collect it by it.
    key: str
    # "artist", "portrait", "rarity", "wins", "streak", "close" or "slayer".
    kind: str
    # The player of an artist or portrait achievement, by roster position.
    player_position: int | None
    # The rarity of a rarity achievement.
    rarity: str | None
    goal: int
    progress: int
    stars: int
    done: bool
    collected: bool


class AchievementsCollected(BaseModel):
    """Your achievements after collecting one, and your pulls and stars."""

    items: list[AchievementResponse]
    gacha: GachaResponse
