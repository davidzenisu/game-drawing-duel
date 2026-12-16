import uuid

from pydantic import BaseModel

from app.schemas.character import CharacterResponse


class TradingPostStatus(BaseModel):
    """The Trading Post (`app.trading_post`) today."""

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
    # Its theme in its world, the one an army counts.
    theme: str


class WantedCardResponse(BaseModel):
    """A card a call to arms asks for by name: a challenger of the hero's
    week, as its world froze it."""

    character: CharacterResponse
    role: str
    stars: int
    rarity: str
    theme: str


class ArmyOrderResponse(BaseModel):
    """An extra condition of a call to arms (`app.armies.Order`)."""

    # "many-faces", "many-hands", "rival", "settle-the-score", "kin" or
    # "artists-hand".
    kind: str
    # For "many-faces" and "many-hands": the different players (or
    # artists) the army takes; 0 otherwise.
    count: int = 0
    # The players it names, by roster position: the rivals or the beaten
    # ones, the hero's player ("kin") or its artist ("artists-hand").
    positions: list[int] = []


class CallToArmsResponse(BaseModel):
    """A crowned hero's call to arms: the army it asks for
    (`app.armies`)."""

    id: uuid.UUID
    hero: CharacterResponse
    # The stars it was crowned with, and its week (its world's).
    hero_stars: int
    week: int
    # The cards the army takes, one per theme, and the stars they must add
    # up to at least.
    size: int
    target: int
    wanted: list[WantedCardResponse]
    orders: list[ArmyOrderResponse]
    # You answered it already: each player answers a call once.
    answered: bool


class TradingPostResponse(BaseModel):
    status: TradingPostStatus
    # Your cards, the latest pack's first.
    cards: list[TradingCardResponse]
    # The pack you just opened, in its order; empty otherwise.
    opened: list[TradingCardResponse] = []
    # The calls to arms, the newest week's first.
    calls: list[CallToArmsResponse] = []
    # The hero your army just recruited; None otherwise.
    recruited: CharacterResponse | None = None


class ArmyRequest(BaseModel):
    """The cards of an army for a call to arms, by card id."""

    card_ids: list[uuid.UUID]
