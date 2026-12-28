import uuid
from datetime import datetime

from pydantic import BaseModel

from app.schemas.arena import ArenaStanding
from app.schemas.character import CharacterResponse


class AcceptedTradeResponse(BaseModel):
    """A trade of yours someone accepted, which you haven't seen yet
    (`app.trades.unseen`)."""

    id: uuid.UUID
    # Who accepted it, by roster position.
    receiver_position: int
    # The titles of the card you gave and the one you got for it.
    gave: str
    got: str


class TradingPostStatus(BaseModel):
    """The Trading Post (`app.trading_post`) today."""

    # The day it opens (or opened): when the first week's cards come.
    opens_on: int
    open: bool
    # A pack is there to open (`packs` > 0).
    pack_ready: bool
    # The packs waiting to be opened: those of the last few days you haven't
    # opened (`app.trading_post.waiting_packs`), then your stages' medal packs
    # (`app.trading_post.medal_packs`).
    packs: int = 0
    # How many of `packs` are medal packs, the last ones.
    medal_packs: int = 0
    # The week (its last day) today's pack holds the cards of: the newest one
    # whose cards reached it; none until it opens.
    pack_week: int | None = None
    # The same for each pack waiting, oldest (the next to open) first: a
    # daily pack's own day's, a medal pack's its stage's world's.
    pack_weeks: list[int] = []
    # The next week whose calls to arms are to come (its last day), and the
    # day they come: a week after its cards (`app.trading_post.next_calls`).
    # None without one.
    next_calls_week: int | None = None
    next_calls_on: int | None = None
    # The open trades of other players you could accept: you have the card
    # they want (`app.trades`).
    trade_offers: int = 0
    # Your trades that were accepted, until you've seen it, the latest first.
    accepted_trades: list[AcceptedTradeResponse] = []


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
    # Its rarity: its role (`app.rules.CardRarity`).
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
    # Sleeved with its day's other cards (`app.sleeves`): yours for good,
    # it doesn't trade or go in an army.
    sleeved: bool = False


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
    # You have the hero, other than by answering this call (a call you
    # answered isn't listed): shown greyed out, no army can be sent for it.
    owned: bool = False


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


class AlbumEntryResponse(BaseModel):
    """An entry of the card album (`app.album`): a card, a crowned hero or
    a setup drawing, with its number by season (`#season-number`)."""

    season: int
    number: int
    # Its challenger, hero or setup drawing's id, even before you have one:
    # the card a trade asks for (`TradeRequest`).
    id: uuid.UUID
    # "card", "hero" (a weekly hero or Arena winner) or "starter" (a setup
    # drawing). Only cards trade and go in armies.
    kind: str
    # The day it was fought and its week's last day; 0 for a setup drawing.
    day: int
    week: int
    # Its name, shown even as a blank: who it portrays, who drew it (by
    # roster position) and its title.
    subject_position: int
    artist_position: int
    title: str
    # Its theme, for a challenger.
    theme: str | None = None
    # How many you have: your cards of it, or your copies of a hero or
    # setup drawing. The character (and its drawing) only once you have one.
    copies: int
    character: CharacterResponse | None = None
    # A card: how many other players could give one in a trade now
    # (`app.trades.holders`), never who. Only in the album; null for the rest.
    holders: int | None = None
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
    # A card you sleeved a copy of, or a hero crowned from a day you
    # sleeved (`app.sleeves`).
    sleeved: bool = False


class AlbumResponse(BaseModel):
    """The card album: season 0 (the setup drawings), then every season's
    entries, oldest first, each day in its order (the lowest-ranked
    first)."""

    entries: list[AlbumEntryResponse]
    # The album days you sleeved (`app.sleeves`), like an entry's `day`.
    sleeved_days: list[int] = []


class SleeveResponse(BaseModel):
    """An album day you just sleeved (`app.sleeves`): the stars it brought,
    the trades it withdrew (their card was your last copy), and the album."""

    day: int
    stars: int
    withdrawn: int
    album: AlbumResponse


class TradeResponse(BaseModel):
    """A trade a player put up (`app.trades`): one of their cards for a
    copy of a card they want, for anyone who has one to accept."""

    id: uuid.UUID
    # Who put it up, by roster position, and whether it's yours.
    sender_position: int
    mine: bool
    # The card put up, and the card wanted, as the album shows it to you
    # (its drawing only if you have one).
    offered: TradingCardResponse
    wanted: AlbumEntryResponse
    # "open", "accepted", "withdrawn", "expired" or "cancelled" (its card
    # went into an army).
    status: str
    # When an open one expires.
    expires_at: datetime
    # You can accept it: it's open, someone else's, and you have a copy of
    # the wanted card to give (not up in a trade of yours).
    can_accept: bool = False
    # Once accepted: who accepted it, by roster position, and the card they
    # gave; and the day it closed.
    receiver_position: int | None = None
    received: TradingCardResponse | None = None
    answered_day: int | None = None


class TradesResponse(BaseModel):
    """The trades of your server (`app.trades`)."""

    # The trades you may still take part in today.
    trades_left: int
    # Every open trade, and yours closed in the last few days, newest
    # first.
    trades: list[TradeResponse]
    # Your cards, to put one up.
    cards: list[TradingCardResponse]
    # As in the status (`TradingPostStatus.accepted_trades`), as of now.
    accepted: list[AcceptedTradeResponse] = []
    # The stars you just earned by accepting a trade; 0 for anything else.
    stars: int = 0


class TradeRequest(BaseModel):
    """A trade to put up: your card, for a copy of the card you want (its
    album entry's id)."""

    card_id: uuid.UUID
    wanted_id: uuid.UUID


class TradeNeedsResponse(BaseModel):
    """Which of your cards the players who have a card you want could use
    (`app.trades.needs`): only how many, never who."""

    # How many other players could give the wanted card in a trade now, as
    # its album entry's `holders`.
    holders: int
    # How many of those don't have each of your cards, by its challenger's
    # id.
    needs: dict[uuid.UUID, int]


class SeenTradesRequest(BaseModel):
    """The trades of yours you saw were accepted, by id."""

    trade_ids: list[uuid.UUID]
