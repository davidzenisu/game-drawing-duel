import uuid

from pydantic import BaseModel

from app.schemas.character import CharacterResponse
from app.schemas.day import RankedChallenger, WinRate


class CampaignChallenger(BaseModel):
    """A challenger of a campaign world, as its world saw it: its entry in
    its week's ranking (its stars, prompt, boosts and fights), and its
    Arena rating (null without enough matchups) with the extra stars it
    gives it as a crowd favourite."""

    ranked: RankedChallenger
    rating: float | None
    arena_stars: int


class CampaignFighter(BaseModel):
    character: CharacterResponse
    # The upgrades it had when it was sent in (`app.rules.UpgradeEffect`).
    upgrades: list[str]
    element: str | None
    # Its win-rate stars against the fight's challengers, and the stars the
    # boss's ability takes from it (below 0).
    extra_stars: int
    ability_stars: int


class CampaignFightResponse(BaseModel):
    """A fight of a campaign stage: its challengers (by id, the first its
    lead), the fighters, and both sides' extra stars."""

    challenger_ids: list[uuid.UUID]
    fighters: list[CampaignFighter]
    # The challengers' win-rate stars against the fighters, and what the
    # boss's ability gives them.
    challenger_extra_stars: int
    boss_ability_stars: int
    # Ties go to the challengers.
    fighters_win: bool


class CampaignSharedHero(BaseModel):
    """A player's shared hero, which other players can borrow as a
    supporting hero for a stage: its owner (by position), the character,
    and the owner's upgrades and element for it. `owned`: whether you own a
    copy of it already, so can't borrow it."""

    owner_position: int
    character: CharacterResponse
    upgrades: list[str]
    element: str | None
    owned: bool = False


class CampaignStageResponse(BaseModel):
    number: int
    # An `app.rules.Theme`.
    theme: str
    name: str
    # Its fights, each its challengers' ids (the first its lead), weakest
    # first, the boss last.
    fights: list[list[uuid.UUID]]
    # Its theme's challengers it doesn't fight.
    gallery: list[uuid.UUID]
    # An `app.campaign.Ability` and an `app.campaign.Twist`.
    ability: str
    twist: str
    # The Thrifty medal's heroes.
    hero_par: int
    # Your progress: whether you cleared it, your medals
    # (`app.campaign.Medal`), and the fights of your current attempt.
    cleared: bool
    medals: list[str]
    attempt: list[CampaignFightResponse]
    # The supporting hero picked for the current attempt, as it was when
    # picked; None without one.
    support: CampaignSharedHero | None = None


class CampaignWorldResponse(BaseModel):
    """A week's campaign world, frozen when the Arena of its challengers
    was decided, with your progress."""

    # The last day of its challengers' week.
    week: int
    name: str
    # The week's first Arena winner, who presents it in its title; None
    # without one.
    presenter: CharacterResponse | None = None
    challengers: list[CampaignChallenger]
    # The win rates its Arena gave.
    win_rates: list[WinRate]
    stages: list[CampaignStageResponse]


class CampaignResponse(BaseModel):
    """The campaign's worlds, newest first, the hero you share (None for
    none) and the other players' shared heroes, by position."""

    worlds: list[CampaignWorldResponse]
    shared_hero: CampaignSharedHero | None = None
    shared_heroes: list[CampaignSharedHero] = []


class CampaignShareSubmit(BaseModel):
    """The hero you share, or None for none."""

    character_id: uuid.UUID | None


class CampaignSupportSubmit(BaseModel):
    """The player whose shared hero supports you in the next attempt, by
    position; None for none."""

    owner_position: int | None


class CampaignFightSubmit(BaseModel):
    fighter_ids: list[uuid.UUID]


class CampaignFightResult(BaseModel):
    """What a campaign fight did: the world after it, the fight, and, once
    it cleared the stage, the pulls of a first clear and the medals earned
    for the first time, given out with it, and `card_pack` once they
    complete the stage's three: its medal pack waits at the Trading Post
    (`app.trading_post.medal_packs`); `tickets` and `stars` are the pulls
    and stars you have after it."""

    world: CampaignWorldResponse
    fight: CampaignFightResponse
    cleared: bool
    pulls: int
    medals: list[str]
    card_pack: bool = False
    tickets: int
    stars: int
