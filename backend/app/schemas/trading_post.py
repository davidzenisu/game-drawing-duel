import uuid

from pydantic import BaseModel

from app.schemas.arena import ArenaStanding
from app.schemas.character import CharacterResponse


class TradingPostStatus(BaseModel):
    """The Trading Post (`app.trading_post`) today."""

    # The day it opens (or opened): when the first week's cards come.
    opens_on: int
    open: bool
    # A pack is there to open (`packs` > 0).
    pack_ready: bool
    # The packs waiting to be opened: those of the last few days you haven't
    # opened (`app.trading_post.waiting_packs`).
    packs: int = 0
    # The week (its last day) today's pack's rate up is for: the newest one
    # whose cards reached it; none until it opens.
    rate_up_week: int | None = None
    # The same for each pack waiting, oldest (the next to open) first: its own
    # day's.
    pack_rate_up_weeks: list[int] = []
    # The trade offers other players made you that wait for your answer
    # (`app.trades`); for now only for accounts that manage servers.
    trade_offers: int = 0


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
    # Its number in the album (`app.album`): its season and its number in
    # it, printed on the card as `#season-number`.
    season: int
    number: int
    # Its boost and Arena stars in its world, as its fights showed them:
    # the card colours its stars by them.
    boost_stars: int
    arena_stars: int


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


class TradeResponse(BaseModel):
    """A trade between two players (`app.trades`): the cards its sender
    gives and those it asks for in return, either side empty."""

    id: uuid.UUID
    # Its sender and receiver, by roster position; one of them is you.
    sender_position: int
    receiver_position: int
    offered: list[TradingCardResponse]
    asked: list[TradingCardResponse]
    # "open", "accepted", "declined", "withdrawn", "expired" or "cancelled"
    # (one of its cards went elsewhere).
    status: str
    # The day it was sent, the day an open one expires, and the day it was
    # answered.
    day: int
    expires_on: int
    answered_day: int | None = None


class TraderResponse(BaseModel):
    """A player you can trade with, and the cards they have."""

    position: int
    cards: list[TradingCardResponse]


class TradesResponse(BaseModel):
    """Your trades with other players (`app.trades`)."""

    # The trades you may still take part in today.
    trades_left: int
    # Your open offers, made or received, and those answered in the last
    # few days, newest first.
    trades: list[TradeResponse]
    # Your cards, and those of each player you can trade with.
    cards: list[TradingCardResponse]
    traders: list[TraderResponse]


class TradeRequest(BaseModel):
    """A trade offer: your cards you give, and theirs you ask for, by card
    id."""

    receiver_position: int
    offered: list[uuid.UUID] = []
    asked: list[uuid.UUID] = []


class ArmyRequest(BaseModel):
    """The cards of an army for a call to arms, by card id."""

    card_ids: list[uuid.UUID]


class AlbumEntryResponse(BaseModel):
    """An entry of the card album (`app.album`): a card, a crowned hero or
    a setup drawing, with its number by season (`#season-number`)."""

    season: int
    number: int
    # "card", "hero" (a weekly hero or Arena winner) or "starter" (a setup
    # drawing). Only cards trade and go in armies.
    kind: str
    # The day it was fought and its week's last day; 0 for a setup drawing.
    day: int
    week: int
    # Its name, shown even as a blank: who it portrays and its title.
    subject_position: int
    title: str
    # Its theme, for a challenger.
    theme: str | None = None
    # How many you have: your cards of it, or your copies of a hero or
    # setup drawing. The character (and its drawing) only once you have one.
    copies: int
    character: CharacterResponse | None = None
    # A card's role, stars and rarity in its world (`app.rules.CardRarity`);
    # a hero's or setup drawing's rarity (`app.rules.Rarity`).
    role: str | None = None
    stars: int | None = None
    rarity: str
    # Its details, only once you have it. Who wrote its prompt, by roster
    # position (`app.days.prompt_author`), `default_prompt` when a premade
    # title stood in; null for a setup drawing.
    prompt_author_position: int | None = None
    default_prompt: bool = False
    # A card's boost and Arena stars in its world (its own are
    # `app.rules.CHALLENGER_STARS`), as its fights showed them.
    boost_stars: int | None = None
    arena_stars: int | None = None
    # How a hero was crowned: "week" (a weekly hero) or "arena" (an Arena
    # winner), with its place there.
    crown: str | None = None
    crown_place: int | None = None
    # Its standing in its week's decided Arena: everyone's, and yours by
    # your votes (null for your own drawing, which you never vote on); both
    # null for a weekly hero (it isn't in the Arena) and a setup drawing.
    arena: ArenaStanding | None = None
    arena_mine: ArenaStanding | None = None
    # How many challengers each of those rankings holds, for "5 of 14";
    # null with its standing.
    arena_total: int | None = None
    arena_mine_total: int | None = None
    # Whether you drew it.
    own: bool = False


class AlbumResponse(BaseModel):
    """The card album: season 0 (the setup drawings), then every season's
    entries, oldest first, each day in its order (the lowest-ranked
    first)."""

    entries: list[AlbumEntryResponse]
