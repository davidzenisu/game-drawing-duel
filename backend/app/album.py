"""The card album (`docs/concept/trading-post.md`): every card of every
week whose campaign world opened once the Trading Post is open
(`trading_post.card_worlds`), the week's crowned heroes and the setup
drawings included, each with a number of its own by season
(`rules.season_of`): `#season-n`, from 1 in each season, season 0 holding
the setup drawings.

A season's cards are numbered week by week and day by day (the day each was
fought, whose theme it has), oldest first, and each day in its order:
lowest-ranked first, so the challengers without an Arena rating, then the
rated ones from the lowest rating up, then the Arena's winners (3rd, 2nd,
1st), then the weekly hero last. Season 0 goes by artist (roster
position), then rarity from basic to legend. Only cards that exist get a
number, and a season's numbers never shift once its weeks are in it: a
new week's cards come after them. Nothing is stored: the
numbers come from the frozen worlds, the crowns and the setup drawings.
Speed mode sessions have no weeks, and no album."""

import uuid
from collections import Counter
from dataclasses import dataclass, replace
from enum import StrEnum

from sqlalchemy import select
from sqlalchemy.orm import Session, defer, selectinload

from app import (
    campaign,
    campaign_worlds,
    days,
    player_stats,
    pulls,
    rules,
    trading_post,
)
from app.models import (
    ArenaHero,
    CampaignWorld,
    Card,
    Character,
    Server,
    ServerSeat,
    WeeklyHero,
)


class Kind(StrEnum):
    """What an entry is: a card of the Trading Post, a crowned hero (the
    weekly hero or an Arena winner) or a setup drawing. Only cards trade
    and go in armies."""

    CARD = "card"
    HERO = "hero"
    STARTER = "starter"


class Crown(StrEnum):
    """How a hero was crowned: one of its week's heroes, or one of its
    Arena's winners."""

    WEEK = "week"
    ARENA = "arena"


@dataclass(frozen=True)
class Entry:
    season: int
    number: int
    kind: Kind
    character: Character
    # The day it was fought (0 for a setup drawing) and its week's last
    # day (0 for a setup drawing).
    day: int
    week: int
    # A card's role and stars in its world; None for the others.
    role: campaign.Role | None = None
    stars: int | None = None
    # A card's boost and Arena stars in its world, as its fights showed
    # them (`campaign.Foe`); None for the others.
    boost_stars: int | None = None
    arena_stars: int | None = None
    # How a hero was crowned: as a weekly hero or by the Arena, with its
    # place there; None for the others.
    crown: Crown | None = None
    crown_place: int | None = None

    @property
    def label(self) -> str:
        return f"#{self.season}-{self.number}"


def _setup(session: Session, server: Server) -> list[Character]:
    """The server's setup drawings, by artist, then rarity from basic to
    legend (and the setup prompts' order)."""
    drawings = session.scalars(
        select(Character)
        .where(Character.server_id == server.id, Character.assignment_id.is_not(None))
        .options(selectinload(Character.artist), selectinload(Character.subject))
    ).all()
    rarities = list(rules.Rarity)
    prompts = list(rules.SetupPrompt)

    def order(c: Character) -> tuple:
        rarity = (
            rarities.index(rules.Rarity(c.rarity))
            if c.rarity in set(rules.Rarity)
            else 0
        )
        prompt = (
            prompts.index(rules.SetupPrompt(c.prompt))
            if c.prompt in set(rules.SetupPrompt)
            else 0
        )
        return (c.artist.position, rarity, prompt, str(c.id))

    return sorted(drawings, key=order)


def _crowns(
    session: Session, server: Server, weeks: list[int]
) -> dict[int, list[tuple[uuid.UUID, tuple, Crown, int]]]:
    """The crowned heroes of each of `weeks`, with their rank in their day,
    how they were crowned and their place: the weekly heroes last, after the
    Arena's winners (3rd, 2nd, 1st). In two queries."""
    crowns: dict[int, list[tuple[uuid.UUID, tuple, Crown, int]]] = {
        week: [] for week in weeks
    }
    for week, id, place in session.execute(
        select(ArenaHero.week, ArenaHero.character_id, ArenaHero.place).where(
            ArenaHero.server_id == server.id,
            ArenaHero.week.in_(weeks),
            ArenaHero.character_id.is_not(None),
        )
    ):
        crowns[week].append((id, (2, -(place or 0)), Crown.ARENA, place or 0))
    for week, id, place in session.execute(
        select(WeeklyHero.day, WeeklyHero.character_id, WeeklyHero.place).where(
            WeeklyHero.server_id == server.id,
            WeeklyHero.day.in_(weeks),
            WeeklyHero.character_id.is_not(None),
        )
    ):
        crowns[week].append((id, (3, 0), Crown.WEEK, place or 1))
    return crowns


def entries(session: Session, server: Server, day: int) -> list[Entry]:
    """The album by `day`: season 0, then each season's cards, oldest
    first, numbered."""
    result = [
        Entry(season=0, number=n, kind=Kind.STARTER, character=c, day=0, week=0)
        for n, c in enumerate(_setup(session, server), 1)
    ]
    worlds = sorted(
        trading_post.card_worlds(session, server, day), key=lambda w: w.week
    )
    return result + _numbered(session, server, worlds, worlds)


def entries_of(session: Session, server: Server, day: int, week: int) -> list[Entry]:
    """The entries of `week` alone, numbered as in the album (`entries`),
    without loading the other weeks' characters."""
    season = rules.season_of(player_stats.week_number(server, week))
    worlds = sorted(
        (
            w
            for w in trading_post.card_worlds(session, server, day)
            if w.week <= week
            and rules.season_of(player_stats.week_number(server, w.week)) == season
        ),
        key=lambda w: w.week,
    )
    return _numbered(session, server, worlds, [w for w in worlds if w.week == week])


def _numbered(
    session: Session,
    server: Server,
    worlds: list[CampaignWorld],
    shown: list[CampaignWorld],
) -> list[Entry]:
    """The entries of the worlds `shown`, numbered by season after those of
    the `worlds` before them, which are only counted. Oldest first, as
    `worlds` has to be."""
    if not shown:
        return []
    result: list[Entry] = []
    ids = [id for w in shown for id in campaign_worlds.character_ids(w)]
    crowns = _crowns(session, server, [w.week for w in worlds])
    crowned = [id for w in shown for id, *_ in crowns[w.week]]
    weeks_shown = {w.week for w in shown}
    characters = {
        c.id: c
        for c in session.scalars(
            select(Character)
            .where(Character.id.in_(ids + crowned))
            .options(
                selectinload(Character.artist),
                selectinload(Character.subject),
                # Every drawing of the server, and nothing shows these (#628).
                defer(Character.server_id),
                defer(Character.assignment_id),
                defer(Character.created_at),
            )
        )
    }
    numbers: Counter[int] = Counter()
    for w in worlds:
        season = rules.season_of(player_stats.week_number(server, w.week))
        if w.week not in weeks_shown:
            numbers[season] += len(campaign_worlds.foes_of(w)) + len(crowns[w.week])
            continue
        roles = campaign.roles(w.data)
        foes = campaign_worlds.foes_of(w)
        week: list[tuple[tuple, Entry]] = []

        def fought(c: Character) -> int:
            return (c.day or 0) + days.FIGHT_AFTER_DRAWING

        for id, foe in foes.items():
            c = characters[uuid.UUID(id)]
            # Unrated first, then by rating, lowest first.
            rank = (0, 0.0) if foe.rating is None else (1, foe.rating)
            week.append(
                (
                    (fought(c), rank, foe.total, str(c.id)),
                    Entry(
                        season=season,
                        number=0,
                        kind=Kind.CARD,
                        character=c,
                        day=fought(c),
                        week=w.week,
                        role=roles[id],
                        stars=foe.total,
                        boost_stars=foe.stars - rules.CHALLENGER_STARS,
                        arena_stars=foe.arena_stars,
                    ),
                )
            )
        for id, rank, crown, place in crowns[w.week]:
            c = characters[id]
            week.append(
                (
                    (fought(c), rank, 0, str(c.id)),
                    Entry(
                        season=season,
                        number=0,
                        kind=Kind.HERO,
                        character=c,
                        day=fought(c),
                        week=w.week,
                        crown=crown,
                        crown_place=place,
                    ),
                )
            )
        for _, entry in sorted(week, key=lambda e: e[0]):
            numbers[season] += 1
            result.append(replace(entry, number=numbers[season]))
    return result


def owned(
    session: Session, seat: ServerSeat
) -> tuple[Counter[uuid.UUID], dict[uuid.UUID, int]]:
    """Your cards by challenger, and your copies of each character (heroes
    and setup drawings)."""
    cards = Counter(
        session.scalars(
            select(Card.character_id).where(
                Card.owner_id == seat.id, Card.recruit_id.is_(None)
            )
        )
    )
    return cards, pulls.copies(session, seat)


def sleeved(session: Session, seat: ServerSeat) -> set[uuid.UUID]:
    """The challengers you sleeved a card of (`app.sleeves`)."""
    return set(
        session.scalars(
            select(Card.character_id).where(
                Card.owner_id == seat.id,
                Card.recruit_id.is_(None),
                Card.sleeve_id.is_not(None),
            )
        )
    )


def copies_of(
    entry: Entry, cards: Counter[uuid.UUID], copies: dict[uuid.UUID, int]
) -> int:
    """How many of `entry` you have: its cards, or your copies of a hero or
    setup drawing."""
    if entry.kind == Kind.CARD:
        return cards.get(entry.character.id, 0)
    return copies.get(entry.character.id, 0)
