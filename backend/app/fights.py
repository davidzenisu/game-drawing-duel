"""Steps 3 and 4 of the daily loop: boosts for yesterday's challengers, and
fighters against the ones drawn the day before.

A challenger drawn on day D is boosted during day D + 1 and fought on day
D + 2. Every day, a player spreads the week's boost stars
(`app.boost_balance`) across a few of yesterday's challengers (`boost_targets`); once the day is over, chance
spreads the ones they left. The fight is decided as soon as the fighters are
picked: they win with more stars than the challenger with its boost stars
(`rules.fighters_win`). Players who pick no fighters get their strongest
team from their collection once the day is over, by rarity.

After a win, a player may risk it on One more fight (`one_more_challenger`):
its rewards are held until they stop, and a loss loses the chain's wins.
"""

import random
import uuid
from collections import defaultdict
from dataclasses import dataclass

from sqlalchemy import delete, func, or_, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, load_only, selectinload
from sqlalchemy.orm.attributes import set_committed_value

from app import (
    boost_balance,
    days,
    handout,
    pulls,
    rules,
    speed,
    stars,
    upgrades,
    win_rates,
)
from app.models import (
    Boost,
    Character,
    Fight,
    Fighter,
    PullGrant,
    Server,
    ServerSeat,
)
from app.models.fight import ACCEPTED, FORFEITED, HELD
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


def _handout(
    session: Session, server: Server, drawn_day: int
) -> handout.Handout | None:
    """Who fights and boosts the challengers drawn on `drawn_day`
    (`handout.hand_out`): at random, but the same every time it's asked.
    None for a day before `rules.UNSEEN_CHALLENGERS_FROM`, whose challengers
    still go round the day's circle (`_circle_of`). Kept for the request
    (`app.request_cache`)."""
    if days.calendar_date(server, drawn_day) < rules.UNSEEN_CHALLENGERS_FROM:
        return None

    def load() -> handout.Handout:
        drawn = _drawn(session, server, drawn_day)
        seats = [s.id for s in days.active_seats(server)]
        authors = days.written_prompt_authors(session, server, drawn_day, drawn_day)
        return handout.hand_out(
            seats,
            [s for s in seats if s in drawn],
            {artist_id: author_id for (artist_id, _), author_id in authors.items()},
            BOOST_CHALLENGERS,
            _rng(server.id, drawn_day, "handout"),
        )

    return cached(session, ("handout", server.id, drawn_day), load)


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
    days before: never their own, and one from a prompt they wrote only if
    there's no other (`_handout`).

    One drawn before `rules.UNSEEN_CHALLENGERS_FROM` is the one of the
    player `offset` seats on round their circle of players (`_circle_of`:
    the drawers' if they drew one), `offset` being picked per server, day
    and circle size. Those who drew none go round the whole circle, where
    the next player on who drew one stands in for one who didn't.

    Either way, every challenger has exactly one fight from the players who
    drew one. Kept for the request (`app.request_cache`)."""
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
    handed_out = _handout(session, server, day - 2)
    if handed_out is not None:
        artist_id = handed_out.fights.get(seat.id)
        if artist_id is None:
            return None
        return _drawn(session, server, day - 2)[artist_id]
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
    or the one they fight tomorrow, and one from a prompt they wrote only if
    there aren't enough others (`_handout`). Every challenger is boosted by
    the same number of the players who drew one and comes first for one of
    them, also on days some drew none (#373). A seat that skipped
    yesterday's drawing boosts none (`missed_drawing`).

    Of the ones drawn before `rules.UNSEEN_CHALLENGERS_FROM`, everyone gets
    the challengers of the players the same offsets on round their circle of
    players (`_circle_of`: the drawers' if they drew one), offsets picked per
    server and day; one that had nothing to draw goes round the whole circle,
    where players who drew none are made up for by the next offsets."""
    if day < FIRST_BOOST_DAY:
        return []
    handed_out = _handout(session, server, day - 1)
    if handed_out is not None:
        if missed_drawing(session, server, day, seat):
            return []
        drawn = _drawn(session, server, day - 1)
        return [drawn[artist_id] for artist_id in handed_out.boosts.get(seat.id, [])]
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
    """`seat`'s fights of `day`: its own, then its One more fights."""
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
    """The challenger One more offers `seat` on `day`, while their fights are
    all held wins: one of the day's they didn't draw or fight yet. None after
    `rules.MAX_ONE_MORE`, or in speed mode."""
    if speed.is_speed(server):
        return None
    chain = chain_of(session, seat, day)
    if not chain or len(chain) > rules.MAX_ONE_MORE or not all(f.held for f in chain):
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
    """Whether a One more was accepted after `chain` and not fought yet."""
    return bool(chain) and chain[-1].chain_status == ACCEPTED


def accept_one_more(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> bool:
    """Accepts the One more offered: it must be fought now. Whether one was
    offered."""
    if one_more_challenger(session, server, day, seat) is None:
        return False
    chain_of(session, seat, day)[-1].chain_status = ACCEPTED
    return True


def abandon_one_more(session: Session, seat: ServerSeat, day: int) -> bool:
    """`seat` left an accepted One more without fighting it: the held rewards
    are lost. Whether there was one."""
    chain = chain_of(session, seat, day)
    if not one_more_accepted(chain):
        return False
    for fight in chain:
        if fight.held:
            fight.chain_status = None
    return True


def win_reason(day: int, fight: Fight) -> str:
    """What a won fight's rewards are granted for: `fight:day-N`, or
    `fight:day-N:more-n` for the n-th One more."""
    if fight.one_more == 0:
        return f"fight:day-{day}"
    return f"fight:day-{day}:more-{fight.one_more}"


def reward(session: Session, server: Server, seat: ServerSeat, fight: Fight) -> None:
    """Grants a won fight's pulls and its victory stars (none after a win
    by the fewest stars it takes)."""
    session.add_all(
        PullGrant(seat_id=seat.id, reason=reason)
        for reason in win_rewards(server, fight.day, fight)
    )
    session.add(
        stars.grant(seat.id, win_reason(fight.day, fight), victory_stars(fight))
    )


def hold_win(session: Session, server: Server, seat: ServerSeat, fight: Fight) -> None:
    """Holds a win's rewards while One more is offered, else pays the chain's.
    Speed mode pays right away."""
    if speed.is_speed(server):
        reward(session, server, seat, fight)
        return
    fight.chain_status = HELD
    session.flush()
    if one_more_challenger(session, server, fight.day, seat) is None:
        pay_held(session, server, seat, fight.day)


def pay_held(session: Session, server: Server, seat: ServerSeat, day: int) -> bool:
    """Pays the chain's held rewards. Whether there were any."""
    held = [f for f in chain_of(session, seat, day) if f.held]
    for fight in held:
        reward(session, server, seat, fight)
        fight.chain_status = None
    return bool(held)


def forfeit_chain(session: Session, seat: ServerSeat, day: int) -> None:
    """After a lost One more: the chain's held wins become losses, unpaid."""
    for fight in chain_of(session, seat, day):
        if fight.held:
            fight.chain_status = FORFEITED
            fight.fighters_win = False


def pay_all_held(session: Session, server: Server, day: int) -> None:
    """Once `day` is over, ends its open chains: an accepted One more is
    abandoned, other held rewards are paid."""
    owners = session.scalars(
        select(ServerSeat)
        .join(Fight, Fight.owner_seat_id == ServerSeat.id)
        .where(
            ServerSeat.server_id == server.id,
            Fight.day == day,
            Fight.chain_status.in_((HELD, ACCEPTED)),
        )
        .distinct()
    ).all()
    for seat in owners:
        abandon_one_more(session, seat, day)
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
    must be complete (`complete_boosts`)."""
    unlocked = upgrades.unlocked(session, seat.id)
    fighter_stars = rules.team_stars([Rarity(c.rarity) for c in fighters])
    boosted = boost_stars(session, challenger.id)
    extra = win_rates.for_fight(session, seat, day, challenger, fighters)
    fighter_total = fighter_stars + sum(extra.fighters)
    challenger_total = rules.challenger_stars(boosted) + extra.challenger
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
        victory_stars=rules.victory_stars(fighter_total, challenger_total),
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
        victory_stars=rules.victory_stars(0, rules.challenger_stars(boosted)),
    )
    session.add(fight)
    return fight


def victory_stars(fight: Fight) -> int:
    """The stars a decided fight pays its winner (`rules.victory_stars`);
    the challenger's stars for fights decided before victory stars."""
    if fight.victory_stars is not None:
        return fight.victory_stars
    return fight.challenger_stars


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


def fights_on(
    session: Session, server: Server, day: int, seat: ServerSeat | None = None
) -> list[Fight]:
    """The fights of `day`, in roster order of the fighters' players; with
    `seat`, only theirs and the ones against a challenger they drew."""
    query = (
        select(Fight)
        .join(ServerSeat, ServerSeat.id == Fight.owner_seat_id)
        .where(ServerSeat.server_id == server.id, Fight.day == day)
        .options(*_FIGHT_RESPONSE)
        .order_by(ServerSeat.position, Fight.one_more)
    )
    if seat is not None:
        query = query.join(Character, Character.id == Fight.challenger_id).where(
            or_(Fight.owner_seat_id == seat.id, Character.artist_seat_id == seat.id)
        )
    return list(session.scalars(query))


def win_rewards(server: Server, day: int, fight: Fight) -> list[str]:
    """The reasons of the pulls a won fight on `day` earns: one, or in speed
    mode one per star of the challenger."""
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
    # The stars it pays its winner: the challenger's stars for fights
    # decided before victory stars (`victory_stars`).
    victory_stars: int = 0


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
            victory_stars(fight),
        )
    team = [Rarity(f.character.rarity) for f in fight.fighters]
    fighter_stars = rules.team_stars(team)
    boosted = boost_stars(session, fight.challenger_id)
    return Outcome(
        fighter_stars,
        boosted,
        rules.challenger_stars(boosted),
        rules.fighters_win(fighter_stars, boosted),
        victory_stars=rules.challenger_stars(boosted),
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
    # The decided fights it won, with the stars each paid (`victory_stars`).
    won: tuple[tuple[Fight, int], ...] = ()


def your_fight(fight: Fight, seat: ServerSeat) -> bool:
    """Whether `seat` may replay `fight`: one they picked the fighters for,
    or one against a challenger they drew."""
    return (
        fight.owner_seat_id == seat.id and not fight.by_chance
    ) or fight.challenger.artist_seat_id == seat.id


def encountered_challengers(
    session: Session, server: Server, seat: ServerSeat
) -> list[ChallengerRecord]:
    """The challengers `seat` drew, newest first, with their record in
    decided fights. (Only their own for now: not the ones they fought
    against or boosted.)

    One query for all of their fights, however many challengers (#611), with
    only what the record needs of them: no fighters."""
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
    fought: defaultdict[uuid.UUID, list[Fight]] = defaultdict(list)
    for fight in session.scalars(
        select(Fight)
        .where(Fight.challenger_id.in_([c.id for c in challengers]), Fight.day < today)
        .order_by(Fight.day, Fight.id)
        .options(
            load_only(
                Fight.challenger_id,
                Fight.fighters_win,
                Fight.challenger_stars,
                Fight.victory_stars,
            )
        )
    ):
        fought[fight.challenger_id].append(fight)
    records = []
    for challenger in challengers:
        decided = fought[challenger.id]
        won = tuple(
            (f, stars_won)
            for f in decided
            if (stars_won := _stars_against_fighters(session, f)) is not None
        )
        records.append(ChallengerRecord(challenger, len(decided), len(won), won))
    return records


def _stars_against_fighters(session: Session, fight: Fight) -> int | None:
    """The stars `fight` pays its challenger's artist, None if the fighters
    won. As `outcome`, which loads the fighters: only needed for fights
    picked before results were stored (`decide_fights`)."""
    if fight.fighters_win is None:
        result = outcome(session, fight)
        return None if result.fighters_win else result.victory_stars
    return None if fight.fighters_win else victory_stars(fight)
