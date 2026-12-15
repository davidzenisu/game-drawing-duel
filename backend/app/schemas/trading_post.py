import uuid

from pydantic import BaseModel

from app.schemas.character import CharacterResponse


class TradingPostStatus(BaseModel):
    """The Trading Post (`app.trading_post`) today; null in speed mode."""

    # The day it opens (or opened): when the first week's cards come.
    opens_on: int
    open: bool
    # Today's pack is there to open.
    pack_ready: bool


class TradingCardResponse(BaseModel):
    """A card you own: a challenger as its campaign world froze it."""

    id: uuid.UUID
    character: CharacterResponse
    # The week of its challenger (its world's), and the day you got it.
    week: int
    day: int
    # Its role in its world (`app.campaign.Role`): boss, enemy or dud.
    role: str
    # Its challenger's own, boost and Arena stars in its world.
    stars: int
    # Its rarity by those stars (`app.rules.CardRarity`).
    rarity: str


class TradingPostResponse(BaseModel):
    status: TradingPostStatus
    # Your cards, the latest pack's first.
    cards: list[TradingCardResponse]
    # The pack you just opened, in its order; empty otherwise.
    opened: list[TradingCardResponse] = []
