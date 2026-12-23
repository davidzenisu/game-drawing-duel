"""Raising an army at the Trading Post (`docs/concept/trading-post.md`):
from week X + 3 on, each of week X's crowned heroes (the weekly hero and
the Arena's winners) has a call to arms, the army it asks for. It's drawn
once the week reaches the Trading Post and frozen then (`CallToArms`), the
same for every player, and every call can be answered: before it's frozen,
the hero's week's cards are searched for an army meeting it (`solve`), and
it's drawn again if none does.

An army is cards of the hero's week only, a card per theme, as many as the
hero's stars ask for
(`rules.ARMY_SIZES`; fewer while the cards have fewer themes), whose stars add up to the call's target (the size
times the average stars of the hero's week's cards, times
`rules.ARMY_TARGET_FACTORS`), with a boss among them, the call's wanted
cards (enemies or duds of the hero's week, of different themes) and its
orders met (`Order`). Sending one uses its cards up and brings a copy of the
hero (`Recruit`), once per call. Speed mode sessions have no weeks, and no
Trading Post."""

import math
import random
import uuid
from dataclasses import dataclass, field, replace
from enum import StrEnum

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import (
    arena,
    campaign,
    campaign_worlds,
    finale,
    pulls,
    rules,
    speed,
    trades,
    trading_post,
)
from app.models import (
    CallToArms,
    CampaignWorld,
    Card,
    Character,
    Recruit,
    Server,
    ServerSeat,
)


class Order(StrEnum):
    """An extra condition of a call to arms, on the characters of the army:

    - `MANY_FACES`: its cards portray at least `count` different players;
    - `MANY_HANDS`: they were drawn by at least `count` different artists;
    - `RIVAL`: a card portrays a player (`seats`) whose portraits clearly
      beat the hero's player's in its week's Arena (win rates);
    - `SETTLE_THE_SCORE`: a card portrays a player (`seats`) the hero's
      player's portraits clearly beat there;
    - `KIN`: a card portrays the hero's player (`seats`);
    - `ARTISTS_HAND`: a card was drawn by the hero's artist (`seats`)."""

    MANY_FACES = "many-faces"
    MANY_HANDS = "many-hands"
    RIVAL = "rival"
    SETTLE_THE_SCORE = "settle-the-score"
    KIN = "kin"
    ARTISTS_HAND = "artists-hand"


@dataclass(frozen=True)
class ArmyOrder:
    kind: Order
    count: int = 0
    seats: tuple[str, ...] = ()

    def met(self, cards: list[ArmyCard]) -> bool:
        match self.kind:
            case Order.MANY_FACES:
                return len({c.subject for c in cards}) >= self.count
            case Order.MANY_HANDS:
                return len({c.artist for c in cards}) >= self.count
            case Order.ARTISTS_HAND:
                return any(c.artist in self.seats for c in cards)
            case _:
                return any(c.subject in self.seats for c in cards)


@dataclass(frozen=True)
class ArmyCard:
    """A card as an army sees it: its challenger (`id`) as its world froze
    it, and who it portrays (`subject`) and who drew it (`artist`), by seat
    id."""

    id: str
    theme: str
    role: campaign.Role
    stars: int
    subject: str
    artist: str
    # The week of its challenger's world.
    week: int = 0


@dataclass(frozen=True)
class Call:
    """A call to arms' rules. `week` is the hero's week, the only one whose
    cards the army takes (none: any week's)."""

    hero_stars: int
    size: int
    target: int
    wanted: tuple[str, ...] = ()
    orders: tuple[ArmyOrder, ...] = field(default_factory=tuple)
    week: int | None = None


class Rule(StrEnum):
    """The rules an army must meet, as `problems` names the unmet ones (an
    order's by its kind)."""

    SIZE = "size"
    WEEK = "week"
    THEMES = "themes"
    STARS = "stars"
    BOSS = "boss"
    WANTED = "wanted"


def problems(call: Call, cards: list[ArmyCard]) -> list[str]:
    """The rules `cards` don't meet as an army for `call`, in order: the
    size, the hero's week's cards only, one per theme, the star target, a
    boss, the wanted cards, then each order unmet (by its kind). None: it can
    be sent."""
    result = []
    if len(cards) != call.size:
        result.append(Rule.SIZE.value)
    if call.week is not None and any(c.week != call.week for c in cards):
        result.append(Rule.WEEK.value)
    if len({c.theme for c in cards}) != len(cards):
        result.append(Rule.THEMES.value)
    if sum(c.stars for c in cards) < call.target:
        result.append(Rule.STARS.value)
    if not any(c.role == campaign.Role.BOSS for c in cards):
        result.append(Rule.BOSS.value)
    if not set(call.wanted) <= {c.id for c in cards}:
        result.append(Rule.WANTED.value)
    result.extend(o.kind.value for o in call.orders if not o.met(cards))
    return result


def target(hero_stars: int, week_stars: list[int], size: int | None = None) -> int:
    """A call's star target: its size (`rules.ARMY_SIZES`, unless given)
    times the average stars of its week's cards times its factor, rounded
    half up."""
    size = rules.ARMY_SIZES[hero_stars] if size is None else size
    average = sum(week_stars) / len(week_stars)
    return math.floor(size * average * rules.ARMY_TARGET_FACTORS[hero_stars] + 0.5)


# The armies `solve` tries at most before it gives up on a call.
SOLVE_BUDGET = 20_000


def solve(
    call: Call, pool: list[ArmyCard], budget: int = SOLVE_BUDGET
) -> list[ArmyCard] | None:
    """An army of `pool`'s cards that meets `call`, or None if there's none
    (or it took more than `budget` steps to find one)."""
    by_id = {c.id: c for c in pool}
    if not all(id in by_id for id in call.wanted):
        return None
    fixed = [by_id[id] for id in call.wanted]
    if len({c.theme for c in fixed}) != len(fixed) or len(fixed) > call.size:
        return None
    taken = {c.theme for c in fixed}
    # A theme's cards that could make a difference: the strongest of each
    # player, artist and role.
    options: dict[str, list[ArmyCard]] = {}
    for c in sorted(pool, key=lambda c: -c.stars):
        if c.theme in taken or c.id in call.wanted:
            continue
        cards = options.setdefault(c.theme, [])
        key = (c.subject, c.artist, c.role == campaign.Role.BOSS)
        if all(
            (o.subject, o.artist, o.role == campaign.Role.BOSS) != key for o in cards
        ):
            cards.append(c)
    themes = sorted(options, key=lambda t: -options[t][0].stars)
    best = [options[t][0].stars for t in themes]
    distinct = [
        o for o in call.orders if o.kind in (Order.MANY_FACES, Order.MANY_HANDS)
    ]
    steps = 0

    def search(i: int, army: list[ArmyCard], stars: int) -> list[ArmyCard] | None:
        nonlocal steps
        steps += 1
        if steps > budget:
            return None
        slots = call.size - len(army)
        if slots == 0:
            return None if problems(call, army) else army
        left = len(themes) - i
        if left < slots:
            return None
        if stars + sum(sorted(best[i:], reverse=True)[:slots]) < call.target:
            return None
        for o in distinct:
            have = len(
                {c.subject if o.kind == Order.MANY_FACES else c.artist for c in army}
            )
            if o.count - have > slots:
                return None
        for c in options[themes[i]]:
            found = search(i + 1, [*army, c], stars + c.stars)
            if found is not None or steps > budget:
                return found
        if left > slots:
            return search(i + 1, army, stars)
        return None

    return search(0, fixed, sum(c.stars for c in fixed))


@dataclass(frozen=True)
class Hero:
    """A crowned hero with a call to arms: its character id, the stars it
    was crowned with, and who it portrays and who drew it, by seat id."""

    id: str
    stars: int
    subject: str
    artist: str


# How often a call's wanted cards and orders are drawn again before fewer
# orders are tried.
DRAWS = 12


def draw(
    hero: Hero,
    week_cards: list[ArmyCard],
    rates: list[campaign.WinRate],
    rng: random.Random,
    week: int | None = None,
) -> Call | None:
    """A call to arms for `hero` of `week`, its week's cards (`week_cards`,
    its world's challengers, the only ones its army takes), with its week's
    win rates: one that `week_cards` hold an army for. Fewer orders, and
    then fewer wanted cards, if none does with all of them, and a lower
    target if not even the strongest army reaches it; None if no army can be
    raised at all (no boss)."""
    if hero.stars not in rules.ARMY_SIZES or not week_cards:
        return None
    pool = week_cards
    # One card per theme: fewer if the week has fewer themes (the first
    # week has fights from day 4 on only).
    size = min(rules.ARMY_SIZES[hero.stars], len({c.theme for c in pool}))
    goal = target(hero.stars, [c.stars for c in week_cards], size)
    count = min(rules.ARMY_DISTINCT[hero.stars], size)
    rivals = sorted(
        {r.player for r in rates if r.against == hero.subject and r.extra_stars > 0}
    )
    beaten = sorted(
        {r.against for r in rates if r.player == hero.subject and r.extra_stars > 0}
    )
    orders = [
        ArmyOrder(Order.MANY_FACES, count=count),
        ArmyOrder(Order.MANY_HANDS, count=count),
        *([ArmyOrder(Order.RIVAL, seats=tuple(rivals))] if rivals else []),
        *([ArmyOrder(Order.SETTLE_THE_SCORE, seats=tuple(beaten))] if beaten else []),
        ArmyOrder(Order.KIN, seats=(hero.subject,)),
        ArmyOrder(Order.ARTISTS_HAND, seats=(hero.artist,)),
    ]
    wanted_by_theme: dict[str, list[str]] = {}
    for c in week_cards:
        if c.role != campaign.Role.BOSS and c.id != hero.id:
            wanted_by_theme.setdefault(c.theme, []).append(c.id)
    wanted_count = min(rules.ARMY_WANTED, len(wanted_by_theme), size - 1)

    def wanted(n: int) -> tuple[str, ...]:
        themes = rng.sample(sorted(wanted_by_theme), n)
        return tuple(rng.choice(wanted_by_theme[t]) for t in themes)

    def drawn(n: int, k: int, goal: int) -> Call:
        return Call(
            hero_stars=hero.stars,
            size=size,
            target=goal,
            wanted=wanted(n),
            orders=tuple(sorted(rng.sample(orders, k), key=orders.index)),
            week=week,
        )

    tries = [
        (n, k)
        for n in range(wanted_count, -1, -1)
        for k in range(min(rules.ARMY_ORDERS[hero.stars], len(orders)), -1, -1)
    ]
    for n, k in tries:
        for _ in range(DRAWS):
            call = drawn(n, k, goal)
            if solve(call, pool) is not None:
                return call
    # Not even the cards' strongest army reaches the target (a small week
    # of evenly boosted challengers): the most stars one of them reaches.
    for n, k in tries:
        for _ in range(DRAWS):
            call = drawn(n, k, 0)
            if solve(call, pool) is None:
                continue
            low, high = 0, goal
            while low < high:
                middle = (low + high + 1) // 2
                if solve(replace(call, target=middle), pool) is not None:
                    low = middle
                else:
                    high = middle - 1
            return replace(call, target=low)
    return None


def call_data(call: Call) -> dict:
    return {
        "size": call.size,
        "target": call.target,
        "wanted": list(call.wanted),
        "orders": [
            {"kind": o.kind.value, "count": o.count, "seats": list(o.seats)}
            for o in call.orders
        ],
    }


def call_of(row: CallToArms) -> Call:
    data = row.data
    return Call(
        week=row.week,
        hero_stars=row.stars,
        size=data["size"],
        target=data["target"],
        wanted=tuple(data["wanted"]),
        orders=tuple(
            ArmyOrder(Order(o["kind"]), count=o["count"], seats=tuple(o["seats"]))
            for o in data["orders"]
        ),
    )


def crowned(session: Session, server: Server, week: int) -> dict[uuid.UUID, int]:
    """The heroes `week` crowned, its weekly heroes' and its Arena's, with
    the stars they were crowned with (the most, if crowned twice)."""
    result: dict[uuid.UUID, int] = {}
    crowns = [
        (h.character_id, h.rarity)
        for h in finale.heroes_of(session, server, week).values()
    ] + [(w.character_id, w.rarity) for w in arena.winners_of(session, server, week)]
    for id, rarity in crowns:
        if id is None or rarity is None:
            continue
        result[id] = max(result.get(id, 0), rules.Rarity(rarity).stars)
    return result


def _cards(
    session: Session, worlds: list[CampaignWorld]
) -> tuple[dict[int, list[ArmyCard]], dict[uuid.UUID, Character]]:
    """The cards of each of `worlds` by week, and their challengers."""
    ids = [id for w in worlds for id in campaign_worlds.character_ids(w)]
    characters = (
        {
            c.id: c
            for c in session.scalars(select(Character).where(Character.id.in_(ids)))
        }
        if ids
        else {}
    )
    result = {}
    for w in worlds:
        roles = campaign.roles(w.data)
        result[w.week] = [
            ArmyCard(
                id=id,
                theme=foe.theme,
                role=roles[id],
                stars=foe.total,
                subject=foe.subject,
                artist=str(characters[uuid.UUID(id)].artist_seat_id),
                week=w.week,
            )
            for id, foe in campaign_worlds.foes_of(w).items()
        ]
    return result, characters


def settle(session: Session, server: Server, day: int) -> None:
    """Draws the calls to arms of every week that reached the Trading Post
    by `day` and has none yet. Commits."""
    if speed.is_speed(server) or day < trading_post.first_day(server):
        return
    weeks = trading_post.open_weeks(session, server, day)
    done = set(
        session.scalars(
            select(CallToArms.week).where(CallToArms.server_id == server.id)
        )
    )
    # On every Trading Post request: the worlds only once there's one to do.
    if weeks <= done:
        return
    worlds = trading_post.open_worlds(session, server, day)
    todo = [w for w in worlds if w.week not in done]
    heroes_by_week = {w.week: crowned(session, server, w.week) for w in todo}
    todo = [w for w in todo if heroes_by_week[w.week]]
    if not todo:
        return
    # Each call's army takes its own week's cards only.
    cards, _ = _cards(session, todo)
    hero_ids = {id for heroes in heroes_by_week.values() for id in heroes}
    heroes = {
        c.id: c
        for c in session.scalars(select(Character).where(Character.id.in_(hero_ids)))
    }
    calls = []
    for world in sorted(todo, key=lambda w: w.week):
        for id, stars in sorted(
            heroes_by_week[world.week].items(), key=lambda h: str(h[0])
        ):
            character = heroes[id]
            hero = Hero(
                id=str(id),
                stars=stars,
                subject=str(character.subject_seat_id),
                artist=str(character.artist_seat_id),
            )
            rng = random.Random(f"{server.id}:{world.week}:{id}")
            call = draw(hero, cards[world.week], campaign_worlds.rates_of(world), rng)
            if call is None:
                continue
            calls.append(
                CallToArms(
                    server_id=server.id,
                    character_id=id,
                    week=world.week,
                    stars=stars,
                    data=call_data(call),
                )
            )
    if not calls:
        return
    session.add_all(calls)
    try:
        session.commit()
    except IntegrityError:
        session.rollback()  # Someone else drew them at the same time.


def calls_of(session: Session, server: Server) -> list[CallToArms]:
    """The server's calls to arms, the newest week's first."""
    return list(
        session.scalars(
            select(CallToArms)
            .where(CallToArms.server_id == server.id)
            .order_by(CallToArms.week.desc(), CallToArms.stars.desc(), CallToArms.id)
        )
    )


def answered(session: Session, seat: ServerSeat) -> set[uuid.UUID]:
    """The calls `seat` answered."""
    return set(
        session.scalars(select(Recruit.call_id).where(Recruit.seat_id == seat.id))
    )


class ArmyError(Exception):
    pass


def send(
    session: Session,
    server: Server,
    seat: ServerSeat,
    call_id: uuid.UUID,
    card_ids: list[uuid.UUID],
    day: int,
) -> Recruit:
    """Answers a call to arms with an army of `seat`'s cards: uses them up
    and brings the hero, for players who don't have it yet. Doesn't commit; the seat is locked, so
    the same cards can't be sent twice at once."""
    pulls.lock(session, seat.id)
    row = session.get(CallToArms, call_id)
    if row is None or row.server_id != server.id:
        raise ArmyError("No such call to arms")
    if call_id in answered(session, seat):
        raise ArmyError("You already answered this call")
    if row.character_id in pulls.copies(session, seat):
        raise ArmyError("You already have this hero")
    if len(set(card_ids)) != len(card_ids):
        raise ArmyError("A card can only be sent once")
    # Yours, not used up in an army already, and not sleeved.
    owned = (
        list(
            session.scalars(
                select(Card).where(
                    Card.id.in_(card_ids),
                    Card.owner_id == seat.id,
                    Card.recruit_id.is_(None),
                    Card.sleeve_id.is_(None),
                )
            )
        )
        if card_ids
        else []
    )
    if len(owned) != len(card_ids):
        if (
            card_ids
            and session.scalars(
                select(Card.id).where(
                    Card.id.in_(card_ids), Card.sleeve_id.is_not(None)
                )
            ).first()
        ):
            raise ArmyError("Sleeved cards stay in their sleeve: send a duplicate")
        raise ArmyError("Those aren't all your cards")
    worlds = [
        w
        for w in campaign_worlds.worlds(session, server)
        if w.week in {c.week for c in owned}
    ]
    cards_by_week, _ = _cards(session, worlds)
    by_id = {c.id: c for cs in cards_by_week.values() for c in cs}
    army = [by_id[str(c.character_id)] for c in owned]
    unmet = problems(call_of(row), army)
    if unmet:
        raise ArmyError(f"The army doesn't meet the call: {', '.join(unmet)}")
    recruit = Recruit(
        seat_id=seat.id,
        call_id=row.id,
        character_id=row.character_id,
        cards=[str(c.character_id) for c in owned],
        day=day,
    )
    session.add(recruit)
    session.flush()
    # Used up, but kept: their packs stay opened.
    for card in owned:
        card.recruit_id = recruit.id
    session.flush()
    trades.cancel_holding(session, [c.id for c in owned], day)
    return recruit
