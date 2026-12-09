"""Steps 3 and 4 of the daily loop: boosts for yesterday's challengers, and
fighters against the ones drawn the day before.

A challenger drawn on day D is boosted during day D + 1 and fought on day
D + 2. Every day, a player spreads the week's boost stars
(`app.boost_balance`) across a few of yesterday's challengers (`boost_targets`); once the day is over, chance
spreads the ones they left. The fight is decided as soon as the fighters are
picked: they win with more stars than the challenger with its boost stars
(`rules.fighters_win`). Players who pick no fighters get their strongest
team from their collection once the day is over, by rarity.

After winning their own fight, a player may risk it on One more fight
against another of the day's challengers (`one_more_challenger`), and again
after each win. The chain's rewards are held until it ends (`pay_held`); a
lost One more turns its earlier wins into losses (`forfeit_chain`). At most
`rules.MAX_ONE_MORE` a day. Once a player accepts a One more
(`accept_one_more`), they must fight it: if they leave instead, the chain's
held rewards are lost and chance sends a random team (`abandon_one_more`).
Not in speed mode.
"""

import random
import uuid
from dataclasses import dataclass

from sqlalchemy import delete, func, or_, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload
from sqlalchemy.orm.attributes import set_committed_value

from app import boost_balance, days, pulls, rules, speed, stars, upgrades, win_rates
from app.models import (
    Boost,
    Character,
    Fight,
    Fighter,
    PullGrant,
    Server,
    ServerSeat,
)
from app.request_cache import cached
from app.rules import (
    BOOST_CHALLENGERS,
    MAX_FIGHTERS,
    REST_DAYS,
    Rarity,
)

# The first days with challengers drawn the day before to boost, and two
# days before to fight.
FIRST_BOOST_DAY = 3
FIRST_FIGHT_DAY = 4


def _rng(*parts: object) -> random.Random:
    return random.Random(":".join(str(p) for p in parts))


def _drawn(session: Session, server: Server, day: int) -> dict[uuid.UUID, Character]:
    """The challengers drawn on `day`, by their artist's seat. Kept for the
    request (`app.request_cache`)."""

    def load() -> dict[uuid.UUID, Character]:
        return {
            c.artist_seat_id: c
            for c in session.scalars(
                select(Character).where(
                    Character.server_id == server.id,
                    Character.day == day,
                    Character.assignment_id.is_(None),
                )
            )
        }

    return dict(cached(session, ("drawn", server.id, day), load))


def _fight_offset(server: Server, day: int, players: int) -> int:
    return _rng(server.id, day, "fight-offset").randint(1, players - 1)


def _circle(server: Server, drawn_day: int) -> list[ServerSeat]:
    """The players in the order the boosts and fights of the challengers
    drawn on `drawn_day` go round: shuffled afresh for every day's
    challengers, the same for their boosts and their fights, so nobody
    boosts the one they fight."""
    seats = days.active_seats(server)
    _rng(server.id, drawn_day, "circle").shuffle(seats)
    return seats


def _circle_of(
    session: Session, server: Server, drawn_day: int, seat: ServerSeat
) -> list[ServerSeat]:
    """The circle `seat` goes round for the challengers drawn on
    `drawn_day`: the day's circle (`_circle`) without the players who drew
    none, if `seat` drew one, so every challenger is fought by one drawer
    and boosted by as many as each other one (#373); the whole circle if
    they drew none."""
    seats = _circle(server, drawn_day)
    drawn = _drawn(session, server, drawn_day)
    if seat.id not in drawn:
        return seats
    return [s for s in seats if s.id in drawn]


def fight_challenger(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> Character | None:
    """The challenger `seat` picks fighters against on `day`, one drawn two
    days before: the one of the player `offset` seats on round their circle
    of players (`_circle_of`: the drawers' if they drew one), `offset` being
    picked per server, day and circle size. So every challenger has exactly
    one fight from the players who drew one, and nobody fights their own.
    Those who drew none go round the whole circle, where the next player on
    who drew one stands in for one who didn't. Kept for the request
    (`app.request_cache`)."""
    return cached(
        session,
        ("fight_challenger", server.id, day, seat.id),
        lambda: _fight_challenger(session, server, day, seat),
    )


def _fight_challenger(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> Character | None:
    if day < FIRST_FIGHT_DAY:
        return None
    seats = _circle_of(session, server, day - 2, seat)
    if len(seats) < 2 or seat not in seats:
        return None
    drawn = _drawn(session, server, day - 2)
    offset = _fight_offset(server, day, len(seats))
    position = seats.index(seat)
    for step in range(len(seats)):
        other = seats[(position + offset + step) % len(seats)]
        if other.id != seat.id and other.id in drawn:
            return drawn[other.id]
    return None


def missed_drawing(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> bool:
    """Whether `seat` skipped yesterday's challenger drawing, which costs
    them today's boosts."""
    return (
        day >= FIRST_BOOST_DAY
        and days.prompt_to_draw(session, server, day - 1, seat) is not None
        and days.drawn_challenger(session, seat, day - 1) is None
    )


def boost_targets(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> list[Character]:
    """The challengers `seat` may boost on `day`, in the order they see them:
    up to `rules.BOOST_CHALLENGERS` of yesterday's, never the one they drew
    or the one they fight tomorrow. Everyone gets the challengers of the
    players the same offsets on round their circle of players
    (`_circle_of`: the drawers' if they drew one), offsets picked per server
    and day, so every challenger is boosted by the same number of the
    players who drew one and comes first for one of them, also on days some
    drew none (#373). A seat that skipped yesterday's drawing boosts none
    (`missed_drawing`); one that had nothing to draw goes round the whole
    circle, where players who drew none are made up for by the next
    offsets."""
    if day < FIRST_BOOST_DAY:
        return []
    seats = _circle_of(session, server, day - 1, seat)
    if len(seats) < 2 or seat not in seats:
        return []
    if missed_drawing(session, server, day, seat):
        return []
    drawn = _drawn(session, server, day - 1)
    fight_offset = _fight_offset(server, day + 1, len(seats))
    offsets = [o for o in range(1, len(seats)) if o != fight_offset]
    _rng(server.id, day, "boost-offsets").shuffle(offsets)
    fought = fight_challenger(session, server, day + 1, seat)
    position = seats.index(seat)
    targets: list[Character] = []
    for offset in offsets:
        challenger = drawn.get(seats[(position + offset) % len(seats)].id)
        if (
            challenger is None
            or challenger.artist_seat_id == seat.id
            or (fought is not None and challenger.id == fought.id)
            or challenger in targets
        ):
            continue
        targets.append(challenger)
        if len(targets) == BOOST_CHALLENGERS:
            break
    return targets


def given_boosts(session: Session, seat: ServerSeat, day: int) -> dict[uuid.UUID, int]:
    """The boost stars `seat` gave on `day`, by challenger; chance's not
    included."""
    return dict(
        session.execute(
            select(Boost.challenger_id, Boost.stars).where(
                Boost.booster_seat_id == seat.id,
                Boost.day == day,
                Boost.by_chance.is_(False),
            )
        ).all()
    )


class InvalidBoost(Exception):
    pass


def set_boosts(
    session: Session,
    server: Server,
    day: int,
    seat: ServerSeat,
    stars: dict[uuid.UUID, int],
) -> None:
    """Replaces the boost stars `seat` gives on `day` with `stars`, by
    challenger. Commits."""
    if missed_drawing(session, server, day, seat):
        raise InvalidBoost("You didn't draw yesterday, so you can't boost today")
    targets = {c.id for c in boost_targets(session, server, day, seat)}
    if not targets:
        raise InvalidBoost("No challengers to boost today")
    if set(stars) - targets:
        raise InvalidBoost("You can't boost that challenger today")
    balance = boost_balance.balance(session, server, day)
    to_give = rules.BOOST_STARS if balance is None else balance.stars
    if any(n < 0 or n > to_give for n in stars.values()):
        raise InvalidBoost(f"A challenger takes up to {to_give} of your stars")
    if sum(stars.values()) > to_give:
        raise InvalidBoost(f"You have {to_give} stars to give")
    session.execute(
        delete(Boost).where(
            Boost.booster_seat_id == seat.id,
            Boost.day == day,
            Boost.by_chance.is_(False),
        )
    )
    session.add_all(
        Boost(booster_seat_id=seat.id, challenger_id=c, day=day, stars=n)
        for c, n in stars.items()
        if n > 0
    )
    session.commit()


def _completed(marker: int | None, day: int) -> bool:
    return marker is not None and day <= marker


def _mark_completed(session: Session, server: Server, column: str, day: int) -> None:
    """Moves the server's stored marker `column` (`Server.boosts_completed_through`
    or `Server.fights_completed_through`) up to `day`, never down, in the
    transaction that completes it."""
    marker = getattr(Server, column)
    session.execute(
        update(Server)
        .where(Server.id == server.id, or_(marker.is_(None), marker < day))
        .values({column: day})
    )
    if not _completed(getattr(server, column), day):
        set_committed_value(server, column, day)


def _spread_evenly(
    rng: random.Random,
    targets: list[uuid.UUID],
    given: dict[uuid.UUID, int],
    left: int,
    cap: int,
) -> dict[uuid.UUID, int]:
    """Spreads `left` boost stars across `targets` as evenly as possible:
    each star goes to the target with the fewest stars so far, the ones the
    player gave (`given`) included, up to `cap` stars a target. Ties go by
    `rng`, shuffled once, so no target is favoured by its place (#444)."""
    order = list(targets)
    rng.shuffle(order)
    stars = {c: given.get(c, 0) for c in order}
    chance: dict[uuid.UUID, int] = {}
    for _ in range(left):
        open_ = [c for c in order if stars[c] < cap]
        if not open_:
            break
        pick = min(open_, key=lambda c: stars[c])
        stars[pick] += 1
        chance[pick] = chance.get(pick, 0) + 1
    return chance


def complete_boosts(session: Session, server: Server, day: int) -> None:
    """Once `day` is over, spreads the boost stars everyone left that day
    evenly across their challengers (`_spread_evenly`), stored as chance's;
    those who skipped the drawing the day before have none. Commits.

    Returns at once for a day up to `Server.boosts_completed_through`,
    which it sets."""
    if day < FIRST_BOOST_DAY or _completed(server.boosts_completed_through, day):
        return
    if boost_balance.last_counted_day(server, day) == day - 1:
        # Sunday's stars are next week's, from the fights up to Saturday.
        _complete_fights(session, server, day - 1)
    to_give = boost_balance.stars(session, server, day)
    for seat in days.active_seats(server):
        given = given_boosts(session, seat, day)
        left = to_give - sum(given.values())
        if left <= 0:
            continue
        # Chance's boosts don't count as given: check whether it spread
        # them already before looking for the challengers.
        spread = session.scalar(
            select(func.count())
            .select_from(Boost)
            .where(
                Boost.booster_seat_id == seat.id,
                Boost.day == day,
                Boost.by_chance.is_(True),
            )
        )
        if spread:
            continue
        targets = boost_targets(session, server, day, seat)
        if not targets:
            continue
        rng = _rng(server.id, day, seat.id, "boosts")
        chance = _spread_evenly(rng, [c.id for c in targets], given, left, to_give)
        try:
            with session.begin_nested():
                session.add_all(
                    Boost(
                        booster_seat_id=seat.id,
                        challenger_id=c,
                        day=day,
                        stars=n,
                        by_chance=True,
                    )
                    for c, n in chance.items()
                )
        except IntegrityError:
            pass  # Someone else spread them at the same time.
    _mark_completed(session, server, "boosts_completed_through", day)
    session.commit()


def boost_stars(session: Session, challenger_id: uuid.UUID) -> int:
    """The boost stars the challenger got, chance's included."""
    return session.scalar(
        select(func.coalesce(func.sum(Boost.stars), 0)).where(
            Boost.challenger_id == challenger_id
        )
    )


# What a fight's response shows, loaded with it rather than one by one.
_FIGHT_RESPONSE = (
    selectinload(Fight.challenger),
    selectinload(Fight.fighters).selectinload(Fighter.character),
)


def characters(session: Session, ids: list[uuid.UUID]) -> list[Character]:
    """The characters with `ids`, in that order, in one query."""
    loaded = {
        c.id: c for c in session.scalars(select(Character).where(Character.id.in_(ids)))
    }
    return [loaded[i] for i in ids]


def fight_of(session: Session, seat: ServerSeat, day: int) -> Fight | None:
    """`seat`'s own fight of `day`, not its One more fights."""
    return session.scalar(
        select(Fight)
        .where(Fight.owner_seat_id == seat.id, Fight.day == day, Fight.one_more == 0)
        .options(*_FIGHT_RESPONSE)
    )


def chain_of(session: Session, seat: ServerSeat, day: int) -> list[Fight]:
    """`seat`'s fights of `day`: its own, then its One more fights in the
    order they were fought."""
    return list(
        session.scalars(
            select(Fight)
            .where(Fight.owner_seat_id == seat.id, Fight.day == day)
            .options(*_FIGHT_RESPONSE)
            .order_by(Fight.one_more)
        )
    )


def one_more_challenger(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> Character | None:
    """The challenger `seat` may fight One more against on `day`: offered
    while every fight of their chain is a win whose rewards are held, that
    is from their own fight's win until they stop or lose. One of `day`'s
    challengers (drawn two days before) they didn't draw and haven't fought
    that day, picked by chance, the same for the day and chain; none once
    there are none left, or after `rules.MAX_ONE_MORE` of them. Not in speed
    mode."""
    if speed.is_speed(server):
        return None
    chain = chain_of(session, seat, day)
    if (
        not chain
        or len(chain) > rules.MAX_ONE_MORE
        or not all(f.held for f in chain)
    ):
        return None
    fought = {f.challenger_id for f in chain}
    left = sorted(
        (
            c
            for c in _drawn(session, server, day - 2).values()
            if c.artist_seat_id != seat.id and c.id not in fought
        ),
        key=lambda c: c.id,
    )
    if not left:
        return None
    return _rng(server.id, day, seat.id, "one-more", len(chain)).choice(left)


def one_more_accepted(chain: list[Fight]) -> bool:
    """Whether the owner of `chain` (`chain_of`) accepted a One more they
    haven't fought yet."""
    return bool(chain) and chain[-1].one_more_accepted


def accept_one_more(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> bool:
    """`seat` accepts the One more offered on `day`: from now on they must
    fight it, or lose the chain's held rewards (`abandon_one_more`). Whether
    one was offered."""
    if one_more_challenger(session, server, day, seat) is None:
        return False
    chain_of(session, seat, day)[-1].one_more_accepted = True
    return True


def _random_fighters(
    rng: random.Random, owned: list[Character], challenger: Character
) -> list[Character]:
    """A random team out of the `owned` characters that may fight
    `challenger`: 1 to `MAX_FIGHTERS` of them, each portraying a different
    player, none of them the challenger's."""
    ready = sorted(
        (c for c in owned if c.subject_seat_id != challenger.subject_seat_id),
        key=lambda c: c.id,
    )
    rng.shuffle(ready)
    team: list[Character] = []
    for character in ready:
        if all(c.subject_seat_id != character.subject_seat_id for c in team):
            team.append(character)
    if not team:
        return []
    return team[: rng.randint(1, min(MAX_FIGHTERS, len(team)))]


def abandon_one_more(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> Fight | None:
    """`seat` left the One more they accepted on `day` without fighting it:
    the chain's held rewards are lost, and chance fights it with a random
    team of their ready characters (`_random_fighters`). A loss still turns
    the chain's earlier wins into losses. The fight, if chance had anyone to
    send; none without an accepted One more."""
    chain = chain_of(session, seat, day)
    if not one_more_accepted(chain):
        return None
    chain[-1].one_more_accepted = False
    challenger = one_more_challenger(session, server, day, seat)
    fight = None
    if challenger is not None:
        owned = set(pulls.copies(session, seat)) - set(
            resting(session, server, seat, day, sent_today=True)
        )
        fighters = _random_fighters(
            _rng(server.id, day, seat.id, "one-more-team", len(chain)),
            characters(session, sorted(owned)),
            challenger,
        )
        if fighters:
            fight = new_fight(
                session,
                seat,
                day,
                challenger,
                fighters,
                by_chance=True,
                one_more=len(chain),
            )
            session.flush()
            if not fight.fighters_win:
                forfeit_chain(session, seat, day)
    # Lost: none of the held rewards are paid.
    for earlier in chain:
        earlier.held = False
    return fight


def win_reason(day: int, fight: Fight) -> str:
    """What a won fight's stars (and outside speed mode, its pull) are
    granted for: `fight:day-N`, or for the n-th One more
    `fight:day-N:more-n`."""
    if fight.one_more == 0:
        return f"fight:day-{day}"
    return f"fight:day-{day}:more-{fight.one_more}"


def reward(session: Session, server: Server, seat: ServerSeat, fight: Fight) -> None:
    """Grants `seat` what its won `fight` earns: its pulls (`win_rewards`)
    and the challenger's stars."""
    session.add_all(
        PullGrant(seat_id=seat.id, reason=reason)
        for reason in win_rewards(server, fight.day, fight)
    )
    session.add(
        stars.grant(seat.id, win_reason(fight.day, fight), fight.challenger_stars)
    )


def hold_win(session: Session, server: Server, seat: ServerSeat, fight: Fight) -> None:
    """After `seat` won `fight`, its own or a One more: outside speed mode,
    its rewards are held while a One more is offered, and paid with the
    chain's at once when none is left; in speed mode, paid right away."""
    if speed.is_speed(server):
        reward(session, server, seat, fight)
        return
    fight.held = True
    session.flush()
    if one_more_challenger(session, server, fight.day, seat) is None:
        pay_held(session, server, seat, fight.day)


def pay_held(session: Session, server: Server, seat: ServerSeat, day: int) -> bool:
    """Ends `seat`'s One more chain of `day` by paying the rewards held for
    its wins. Whether there were any."""
    held = [f for f in chain_of(session, seat, day) if f.held]
    for fight in held:
        reward(session, server, seat, fight)
        fight.held = False
    return bool(held)


def forfeit_chain(session: Session, seat: ServerSeat, day: int) -> None:
    """After `seat` lost a One more on `day`: the chain's earlier wins are
    lost too, everywhere, and their held rewards never paid."""
    for fight in chain_of(session, seat, day):
        if fight.held:
            fight.held = False
            fight.forfeited = True
            fight.fighters_win = False


def pay_all_held(session: Session, server: Server, day: int) -> None:
    """Once `day` is over, ends every chain left open that day: a One more
    accepted but not fought is abandoned (`abandon_one_more`), else their
    players left without stopping, and the held rewards are paid."""
    owners = session.scalars(
        select(ServerSeat)
        .join(Fight, Fight.owner_seat_id == ServerSeat.id)
        .where(
            ServerSeat.server_id == server.id, Fight.day == day, Fight.held.is_(True)
        )
        .distinct()
    ).all()
    for seat in owners:
        abandon_one_more(session, server, seat, day)
        pay_held(session, server, seat, day)


def new_fight(
    session: Session,
    seat: ServerSeat,
    day: int,
    challenger: Character,
    fighters: list[Character],
    *,
    by_chance: bool = False,
    one_more: int = 0,
) -> Fight:
    """A fight with the fighters' upgrades as they are now, without the
    effects their owner switched off, decided right away with both sides'
    win rate extra stars (`app.win_rates`). The boosts of the day before
    must be complete (`complete_boosts`). `one_more`: the n-th One more of
    the day, 0 for the day's own fight."""
    unlocked = upgrades.unlocked(session, seat.id)
    fighter_stars = rules.team_stars([Rarity(c.rarity) for c in fighters])
    boosted = boost_stars(session, challenger.id)
    extra = win_rates.for_fight(session, seat, day, challenger, fighters)
    fight = Fight(
        owner_seat_id=seat.id,
        day=day,
        challenger_id=challenger.id,
        by_chance=by_chance,
        one_more=one_more,
        boosts=boosted,
        fighter_stars=fighter_stars,
        challenger_stars=rules.challenger_stars(boosted),
        challenger_extra_stars=extra.challenger,
        fighters_win=rules.fighters_win(
            fighter_stars,
            boosted,
            fighter_extra_stars=sum(extra.fighters),
            challenger_extra_stars=extra.challenger,
        ),
    )
    fight.fighters = [
        Fighter(
            position=i,
            character_id=c.id,
            upgrades=",".join(unlocked[c.id].shown),
            element=unlocked[c.id].element,
            extra_stars=extra.fighters[i],
        )
        for i, c in enumerate(fighters)
    ]
    session.add(fight)
    return fight


def surrender(
    session: Session, seat: ServerSeat, day: int, challenger: Character
) -> Fight:
    """`seat` gives up today's fight against `challenger` instead of picking
    fighters: a fight without fighters that the challenger wins with its own
    and boost stars, so it counts as a loss like any other (the boost
    balance, the week ranking, the artist's stars). The boosts of the day
    before must be complete (`complete_boosts`)."""
    boosted = boost_stars(session, challenger.id)
    fight = Fight(
        owner_seat_id=seat.id,
        day=day,
        challenger_id=challenger.id,
        surrendered=True,
        boosts=boosted,
        fighter_stars=0,
        challenger_stars=rules.challenger_stars(boosted),
        fighters_win=False,
    )
    session.add(fight)
    return fight


def unwinnable(fight: Fight) -> bool:
    """Whether `fight` was given up against an unwinnable challenger
    (`rules.unwinnable`): it still earned the win's pull, and Giant Slayer
    counts it as a win."""
    return (
        fight.surrendered
        and fight.boosts is not None
        and rules.unwinnable(fight.boosts)
    )


def resting(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    *,
    sent_today: bool = False,
) -> dict[uuid.UUID, int]:
    """The characters `seat` sent into a fight that still rest on `day`, with
    how many days they rest from `day` on (1: back tomorrow). After a fight,
    a character rests `rules.REST_DAYS` of its rarity, from 1 day for a
    basic one to 4 for a legend, fought by chance or not. With `sent_today`,
    the ones sent into `day`'s fight count too: they rest from tomorrow on,
    so they're back a day later than their rest days."""
    last_fights = session.execute(
        select(Fighter.character_id, Character.rarity, func.max(Fight.day))
        .join(Fight, Fight.id == Fighter.fight_id)
        .join(Character, Character.id == Fighter.character_id)
        .where(
            Fight.owner_seat_id == seat.id,
            Fight.day >= day - max(REST_DAYS.values()),
            Fight.day <= day if sent_today else Fight.day < day,
        )
        .group_by(Fighter.character_id, Character.rarity)
    ).all()
    left = {
        character_id: fought + REST_DAYS[Rarity(rarity)] + 1 - day
        for character_id, rarity, fought in last_fights
    }
    return {character_id: days for character_id, days in left.items() if days > 0}


def complete_fights(session: Session, server: Server, day: int) -> None:
    """Once `day` is over, picks fighters by chance for everyone who picked
    none: their strongest team out of their characters that don't rest
    (`resting`, `_chance_fighters`). The week before's last day first: its
    fights count for the week before's results (`app.boost_balance`,
    `app.finale`). Commits.

    Returns at once for a day up to `Server.fights_completed_through`,
    which it sets."""
    if not speed.is_speed(server):
        _complete_fights(session, server, days.week_start(server, day) - 1)
    _complete_fights(session, server, day)


def _complete_fights(session: Session, server: Server, day: int) -> None:
    if day < FIRST_FIGHT_DAY or _completed(server.fights_completed_through, day):
        return
    complete_boosts(session, server, day - 1)
    # Chains nobody stopped are paid: leaving was stopping.
    pay_all_held(session, server, day)
    for seat in days.active_seats(server):
        if fight_of(session, seat, day) is not None:
            continue
        challenger = fight_challenger(session, server, day, seat)
        owned = sorted(
            set(pulls.copies(session, seat)) - set(resting(session, server, seat, day))
        )
        if challenger is None or not owned:
            continue
        rng = _rng(server.id, day, seat.id, "fighters")
        fighters = _chance_fighters(
            rng,
            [
                c
                for c in characters(session, owned)
                if c.subject_seat_id != challenger.subject_seat_id
            ],
        )
        if not fighters:
            continue
        try:
            with session.begin_nested():
                new_fight(session, seat, day, challenger, fighters, by_chance=True)
        except IntegrityError:
            pass  # Someone else completed it at the same time.
    _mark_completed(session, server, "fights_completed_through", day)
    session.commit()


def _chance_fighters(rng: random.Random, owned: list[Character]) -> list[Character]:
    """Chance's team out of the `owned` characters: the strongest it can
    send, by rarity alone. For each player they portray, the rarest
    character portraying them; then the rarest of those, as many as there
    are up to `MAX_FIGHTERS`, each portraying a different player. Ties (the
    same rarity, for a player or for the last places) go by chance, `rng`
    keeping it the same for the day. None if there are none."""
    if not owned:
        return []

    def stars(character: Character) -> int:
        return Rarity(character.rarity).stars

    by_subject: dict[uuid.UUID, list[Character]] = {}
    for character in owned:
        by_subject.setdefault(character.subject_seat_id, []).append(character)
    best = []
    for subject in sorted(by_subject):
        top = max(stars(c) for c in by_subject[subject])
        best.append(rng.choice([c for c in by_subject[subject] if stars(c) == top]))
    rng.shuffle(best)
    # A stable sort: the shuffle orders the ones of the same rarity.
    best.sort(key=stars, reverse=True)
    return best[:MAX_FIGHTERS]


def fights_on(session: Session, server: Server, day: int) -> list[Fight]:
    return list(
        session.scalars(
            select(Fight)
            .join(ServerSeat, ServerSeat.id == Fight.owner_seat_id)
            .where(ServerSeat.server_id == server.id, Fight.day == day)
            .options(*_FIGHT_RESPONSE)
            .order_by(ServerSeat.position, Fight.one_more)
        )
    )


def win_rewards(server: Server, day: int, fight: Fight) -> list[str]:
    """The reasons of the pulls a won fight on `day` earns: one
    (`win_reason`), or in speed mode one per star of the challenger."""
    if not speed.is_speed(server):
        return [win_reason(day, fight)]
    return [f"fight:day-{day}:{n}" for n in range(1, fight.challenger_stars + 1)]


@dataclass(frozen=True)
class Outcome:
    fighter_stars: int
    # The challenger's boost stars.
    boosts: int
    challenger_stars: int
    fighters_win: bool
    # Both sides' win rate extra stars.
    fighter_extra_stars: int = 0
    challenger_extra_stars: int = 0


def outcome(session: Session, fight: Fight) -> Outcome:
    """The stars of the fighters and of the boosted challenger: as stored
    when the fight was decided, or under the current rules for fights
    picked before results were stored, which had no extra stars."""
    if fight.fighters_win is not None:
        return Outcome(
            fight.fighter_stars,
            fight.boosts,
            fight.challenger_stars,
            fight.fighters_win,
            sum(f.extra_stars for f in fight.fighters),
            fight.challenger_extra_stars,
        )
    team = [Rarity(f.character.rarity) for f in fight.fighters]
    fighter_stars = rules.team_stars(team)
    boosted = boost_stars(session, fight.challenger_id)
    return Outcome(
        fighter_stars,
        boosted,
        rules.challenger_stars(boosted),
        rules.fighters_win(fighter_stars, boosted),
    )


def decide_fights(session: Session, server: Server) -> None:
    """Stores the result of fights picked before results were stored right
    away, so later rule changes don't rewrite them. Commits."""
    undecided = session.scalars(
        select(Fight)
        .join(ServerSeat, ServerSeat.id == Fight.owner_seat_id)
        .where(ServerSeat.server_id == server.id, Fight.fighters_win.is_(None))
        .options(selectinload(Fight.fighters).selectinload(Fighter.character))
    ).all()
    if not undecided:
        return
    for fight in undecided:
        result = outcome(session, fight)
        fight.boosts = result.boosts
        fight.fighter_stars = result.fighter_stars
        fight.challenger_stars = result.challenger_stars
        fight.fighters_win = result.fighters_win
    session.commit()


def complete_through_yesterday(session: Session, server: Server) -> None:
    """Completes the boosts and fights chance gives for the days up to
    yesterday and stores the results of fights picked before results were
    stored, like `GET /servers/{code}/today` does. Commits. Nothing before
    the launch."""
    if server.launched_at is None:
        return
    yesterday = days.current_day(server) - 1
    complete_boosts(session, server, yesterday)
    complete_fights(session, server, yesterday)
    decide_fights(session, server)


def owned_characters(
    session: Session, seat: ServerSeat, ids: list[uuid.UUID]
) -> list[Character] | None:
    """The characters with `ids` if the seat owns them all."""
    owned = pulls.copies(session, seat)
    if any(i not in owned for i in ids):
        return None
    return characters(session, ids)


@dataclass(frozen=True)
class ChallengerRecord:
    challenger: Character
    # Decided fights against it, and how many it won.
    fights: int
    wins: int
    # The decided fights it won, with the challenger's stars in each.
    won: tuple[tuple[Fight, int], ...] = ()


def your_fight(fight: Fight, seat: ServerSeat) -> bool:
    """Whether `seat` may replay `fight`: one they picked the fighters for,
    or one against a challenger they drew."""
    return (
        fight.owner_seat_id == seat.id
        and (not fight.by_chance or fight.one_more > 0)
    ) or fight.challenger.artist_seat_id == seat.id


def encountered_challengers(
    session: Session, server: Server, seat: ServerSeat
) -> list[ChallengerRecord]:
    """The challengers `seat` drew, newest first, with their record in
    decided fights. (Only their own for now: not the ones they fought
    against or boosted.)"""
    challengers = session.scalars(
        select(Character)
        .where(
            Character.server_id == server.id,
            Character.artist_seat_id == seat.id,
            Character.assignment_id.is_(None),
        )
        .options(selectinload(Character.artist), selectinload(Character.subject))
        .order_by(Character.day.desc(), Character.created_at.desc())
    ).all()
    # Like the results, a challenger's fights count once their day is over.
    today = days.current_day(server)
    records = []
    for challenger in challengers:
        decided = session.scalars(
            select(Fight)
            .where(Fight.challenger_id == challenger.id, Fight.day < today)
            .options(selectinload(Fight.fighters), selectinload(Fight.challenger))
        ).all()
        won = tuple(
            (f, result.challenger_stars)
            for f in decided
            if not (result := outcome(session, f)).fighters_win
        )
        records.append(ChallengerRecord(challenger, len(decided), len(won), won))
    return records
