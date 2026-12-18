import uuid

from pydantic import BaseModel, Field

from app.gacha import Banner
from app.rules import Element, UpgradeEffect
from app.schemas.character import CharacterResponse


class GachaResponse(BaseModel):
    """Your pulls and pity progress."""

    tickets: int
    total_pulls: int
    # Pulls left until a legend is guaranteed.
    pulls_until_legend: int
    # Standard banner pulls left within the beginner window, or null once it
    # no longer applies.
    beginner_pulls_left: int | None
    # This week's rate-up characters on the weekly banner, see
    # `app.pulls.rate_up`; none until the first finale, and no weekly banner.
    rate_up: list[uuid.UUID] = []
    # The Arena banner's rate-up characters, see `app.pulls.arena_rate_up`;
    # none until the first Arena crowns winners, and no Arena banner.
    arena_rate_up: list[uuid.UUID] = []
    # The starter legend you rate up on the standard banner, see
    # `app.pulls.standard_rate_up`: null before you choose one, and once you
    # pulled it; then every legend is equally likely.
    standard_rate_up: uuid.UUID | None = None
    # The legend you chose and pulled since, which used your rate-up up;
    # null until then.
    standard_rate_up_pulled: uuid.UUID | None = None
    # Whether you can still choose it: once, never in speed mode.
    can_choose_standard_rate_up: bool = False
    # Your stars, the currency (`app.stars`).
    stars: int = 0
    # The same: what older apps still read, from before victory stars became
    # stars.
    victory_stars: int = 0


class PullRequest(BaseModel):
    count: int = Field(ge=1, le=10)
    # The weekly banner opens with the first finale, the Arena banner with
    # the first Arena's winners.
    banner: Banner = Banner.STANDARD
    # Buy the pulls you're short of with stars first.
    top_up: bool = False


class StandardRateUpRequest(BaseModel):
    # One of the setup legends (the starter heroes) you don't own yet.
    character_id: uuid.UUID


class BuyPullsRequest(BaseModel):
    count: int = Field(default=1, ge=1, le=10)


class PullOutcomeResponse(BaseModel):
    character: CharacterResponse
    # Pulled for the first time.
    is_new: bool
    # How many you own now.
    copies: int


class PullsResponse(BaseModel):
    outcomes: list[PullOutcomeResponse]
    gacha: GachaResponse


class OwnedCharacterResponse(BaseModel):
    character: CharacterResponse
    copies: int
    # Unlocked upgrades in path order (`app.rules.UpgradeEffect`).
    upgrades: list[str]
    # The element chosen for the element upgrade, if unlocked.
    element: str | None
    # Unlocked upgrades switched off, so they aren't shown.
    hidden: list[str] = []


class EffectsRequest(BaseModel):
    """The unlocked effects to switch off; all others are switched on."""

    hidden: list[UpgradeEffect]


class ElementRequest(BaseModel):
    """The element to change the element upgrade to."""

    element: Element


class UpgradeRequest(BaseModel):
    """Only needed when the next upgrade is the element."""

    element: Element | None = None
