"""The campaign: every finished week becomes a world, a gauntlet of one stage
per theme against that week's challengers, harder stage by stage: more
fights, and more stars in all. A fight can have more than one challenger.
In a stage, each hero fights once; a lost fight ends the attempt, and a
retry gives every hero back. See `docs/concept/campaign.md`.

A world is generated once the Arena of its challengers is decided
(`app.arena`) and saved with everything it needs (`CampaignWorld.data`):
its stages, its challengers' stars and Arena ratings, and the win rates
that Arena gave, so it never changes after that. The frontend implements
the same rules (`frontend/lib/game/rules/campaign.dart`), both checked
against `shared/rules.json`; the mockup generates its own worlds, the
server's are the ones that count online.

A stage's first clear gives its pull, and each medal its stars, once
(`app.routers.campaign`).

A player can share one of their heroes, and borrow another player's shared
hero as a supporting hero for an attempt at a stage: it fights as one of
theirs, once per stage like any hero. Their first clear of a stage with one
gives its owner `SUPPORT_STARS` stars, as a gift
(`app.campaign_support`).
"""

import math
import random
from dataclasses import dataclass, field
from enum import StrEnum

from app import rules

# The fights of the easiest stage, and of the hardest.
MIN_FIGHTS = 3
MAX_FIGHTS = 7
# The stars of all the easiest stage's fights together, at least, and of the
# hardest's: every stage's target rises between them.
FIRST_STAGE_STARS = 10
LAST_STAGE_STARS = 50
# The stars a hero brings at most: a legend's.
MAX_HERO_STARS = rules.Rarity.LEGEND.stars
# The most stars a fight has: four legends win it without win rates.
MAX_STARS = rules.MAX_FIGHTERS * MAX_HERO_STARS - 1
# The most challengers in one fight.
MAX_CHALLENGERS = 3
# The most different drawings of one player in a stage; one of them can
# come again.
MAX_DRAWINGS_PER_PLAYER = 3
# What clearing a stage earns, the first time.
STAGE_PULLS = 1
# What a player's first clear of a stage with a supporting hero gives the
# hero's owner.
SUPPORT_STARS = 1
# A world's crowd favourites: its rated challengers in the top this percent
# of them by their Arena rating get these extra stars (best first).
FAVOURITES = ((10, 2), (30, 1))


def arena_stars(ratings: list[float | None]) -> list[int]:
    """The extra stars each of a world's challengers gets as a crowd
    favourite, from their Arena `ratings`, in the same order: the top
    `FAVOURITES` percent of the rated ones (rounded to the nearest
    challenger, a half up), by rating, ties in their order. None without a
    rating (not enough matchups), and never fewer than none."""
    rated = sorted(
        (i for i, r in enumerate(ratings) if r is not None), key=lambda i: -ratings[i]
    )
    result = [0] * len(ratings)
    for percent, stars in reversed(FAVOURITES):
        for i in rated[: math.floor(len(rated) * percent / 100 + 0.5)]:
            result[i] = stars
    return result


def fight_counts(stages: int) -> list[int]:
    """The fights of each of `stages` stages, easiest first, rising evenly
    from `MIN_FIGHTS` to `MAX_FIGHTS`."""
    if stages == 1:
        return [MIN_FIGHTS]
    return [
        MIN_FIGHTS + _round((MAX_FIGHTS - MIN_FIGHTS) * i / (stages - 1))
        for i in range(stages)
    ]


def stage_stars(stage: int, stages: int) -> int:
    """The stars all fights of stage `stage` of `stages` (from 0) take
    together, at least, rising evenly from `FIRST_STAGE_STARS` to
    `LAST_STAGE_STARS`."""
    if stages <= 1:
        return FIRST_STAGE_STARS
    return _round(
        FIRST_STAGE_STARS
        + (LAST_STAGE_STARS - FIRST_STAGE_STARS) * stage / (stages - 1)
    )


def _round(x: float) -> int:
    """Rounds half away from zero, like Dart."""
    return math.floor(x + 0.5)


class Ability(StrEnum):
    """A stage boss's ability: it changes its fight, the last of the stage."""

    GIANT_SLAYER = "giant_slayer"
    MIMIC = "mimic"
    CROWD = "crowd"
    LEGEND_HUNTER = "legend_hunter"
    SHIELD = "shield"
    RIVAL = "rival"

    @property
    def max_boss_stars(self) -> int:
        """The most stars a boss with it has, so four heroes can still beat
        it without win rates."""
        return 15 if self in (Ability.SHIELD, Ability.RIVAL) else 11

    @property
    def par_stars(self) -> int:
        """The stars it adds to the boss for the Thrifty medal's par."""
        return 4 if self in (Ability.GIANT_SLAYER, Ability.MIMIC, Ability.CROWD) else 0

    def boss_stars(
        self,
        fighters: list[rules.Rarity],
        subjects: list[str],
        fighter_subjects: list[str],
    ) -> int:
        """The stars it gives the boss against fighters of `fighters`'
        rarities portraying `fighter_subjects`, in a fight against
        challengers portraying `subjects`. Rival's (its win-rate stars once
        more) are counted in `fight`, which has the win rates."""
        match self:
            case Ability.MIMIC:
                return min((r.stars for r in fighters), default=0)
            case Ability.CROWD:
                return len(fighters)
            case Ability.LEGEND_HUNTER:
                return 2 * sum(r == rules.Rarity.LEGEND for r in fighters)
            case _:
                return 0


class Twist(StrEnum):
    """A stage's 2 ★ medal, picked when its world is generated."""

    LONE_WOLF = "lone_wolf"
    RAINBOW = "rainbow"
    HUMBLE_BEGINNINGS = "humble_beginnings"
    WIN_RATE_WIZARD = "win_rate_wizard"
    NO_LEGENDS = "no_legends"


class Medal(StrEnum):
    """A stage's medals, each earned once with a clear: 1, 2 and 3 stars."""

    PHOTO_FINISH = "photo_finish"
    TWIST = "twist"
    THRIFTY = "thrifty"

    @property
    def stars(self) -> int:
        return {Medal.PHOTO_FINISH: 1, Medal.TWIST: 2, Medal.THRIFTY: 3}[self]


class Role(StrEnum):
    """What a world made of each of its challengers, kept in their rarity
    (`Character.rarity`; the API shows them as heroes,
    `rules.card_rarity`): a stage's boss, another challenger it fights, or
    one it doesn't fight."""

    BOSS = "boss"
    ENEMY = "enemy"
    DUD = "dud"


def roles(data: dict) -> dict[str, Role]:
    """The role of each of a world's challengers, by character id, from its
    frozen `data` (`CampaignWorld.data`): its stages' boss fights' first
    challengers are bosses, even where another stage fights them too; the
    other challengers fought are enemies, and the ones of `foes` fought in
    no stage are duds. Its crowned challengers aren't among them."""
    result = {id: Role.DUD for id in data["foes"]}
    for stage in data["stages"]:
        for fight in stage["fights"]:
            for id in fight:
                if result.get(id) != Role.BOSS:
                    result[id] = Role.ENEMY
    for stage in data["stages"]:
        if stage["fights"]:
            result[stage["fights"][-1][0]] = Role.BOSS
    return result


@dataclass(frozen=True)
class Foe:
    """A challenger as its world saw it: its own and boost stars, its Arena
    rating (None without enough matchups) and its extra stars as a crowd
    favourite (`arena_stars`)."""

    id: str
    subject: str
    theme: str
    stars: int
    rating: float | None
    arena_stars: int = 0

    @property
    def total(self) -> int:
        """Its stars before win rates: its own, boost and Arena stars, at
        most `MAX_STARS`, so even a challenger boosted past it can be a boss
        that four legends beat."""
        return min(self.stars + self.arena_stars, MAX_STARS)

    @property
    def strength(self) -> float:
        """What orders a theme's challengers: its rating, an average
        drawing's (1) without one."""
        return 1.0 if self.rating is None else self.rating


def net_win_rates(rates: list[WinRate]) -> dict[str, float]:
    """How many more stars win rates give a challenger of each player's
    against a full team (`rules.MAX_FIGHTERS` heroes) than its heroes get
    against it, on average: every hero meets every challenger, so it's the
    win-rate stars the player's portraits get against each other player's,
    less the ones each other player's get against theirs, averaged over
    every player of `rates` and taken for each hero of a full team."""
    players = sorted({r.player for r in rates} | {r.against for r in rates})
    net = {p: 0 for p in players}
    for r in rates:
        net[r.player] += r.extra_stars
        net[r.against] -= r.extra_stars
    return {p: rules.MAX_FIGHTERS * n / len(players) for p, n in net.items()}


def effective_stars(foe: Foe, net: dict[str, float]) -> float:
    """How hard `foe` is to beat: its stars before win rates and its
    player's net win-rate stars (`net_win_rates`)."""
    return foe.total + net.get(foe.subject, 0.0)


def _fight_stars(fight: list[Foe]) -> int:
    return sum(f.total for f in fight)


def _stage_stars(fights: list[list[Foe]]) -> int:
    return sum(_fight_stars(f) for f in fights)


@dataclass(frozen=True)
class WinRate:
    """A player's extra stars against another's, from the world's Arena;
    players are seat ids (as strings)."""

    player: str
    against: str
    matchups: int
    wins: int
    voters: int

    @property
    def extra_stars(self) -> int:
        return rules.win_rate_extra_stars(self.wins, self.matchups, self.voters)


def extra_stars(rates: list[WinRate], player: str, against: str) -> int:
    return next(
        (r.extra_stars for r in rates if r.player == player and r.against == against),
        0,
    )


def reachable(
    twist: Twist,
    fights: list[list[Foe]],
    rates: list[WinRate],
    ability: Ability | None = None,
) -> bool:
    """Whether `twist` can be met against `fights` at all, the last one
    the boss's with its `ability`: the best team the twist allows, of one
    rarity, wins a fight when its stars, plus a win-rate star for each hero
    whose player has one against a challenger's (none of the challengers'
    players), beat the fight's and what the ability gives the boss against
    it."""
    last = len(fights) - 1

    def bonus(fight: list[Foe]) -> int:
        subjects = {f.subject for f in fight}
        return len(
            {
                r.player
                for r in rates
                if r.against in subjects
                and r.player not in subjects
                and r.extra_stars > 0
            }
        )

    def wins(i: int, heroes: int, rarities: list[rules.Rarity]) -> bool:
        fight = fights[i]
        boss = ability if i == last else None

        def margin(rarity: rules.Rarity) -> int:
            # Giant slayer ignores one of them; Shield their win rates.
            counted = heroes - 1 if boss == Ability.GIANT_SLAYER else heroes
            extra = 0 if boss == Ability.SHIELD else min(counted, bonus(fight))
            against = _fight_stars(fight) + (
                0
                if boss is None
                else boss.boss_stars([rarity] * heroes, [f.subject for f in fight], [])
            )
            return counted * rarity.stars + extra - against

        return any(margin(r) > 0 for r in rarities)

    every = list(range(len(fights)))
    match twist:
        case Twist.LONE_WOLF:
            return any(wins(i, 1, list(rules.Rarity)) for i in every)
        case Twist.RAINBOW:
            # A stage has 3 fights at least, for up to 4 heroes each.
            return True
        case Twist.HUMBLE_BEGINNINGS:
            return any(wins(i, rules.MAX_FIGHTERS, [rules.Rarity.BASIC]) for i in every)
        case Twist.WIN_RATE_WIZARD:
            # Heroes' win-rate stars don't count against a Shield boss.
            return any(
                bonus(fights[i]) >= 2 and not (i == last and ability == Ability.SHIELD)
                for i in every
            )
        case Twist.NO_LEGENDS:
            return all(
                wins(
                    i,
                    rules.MAX_FIGHTERS,
                    [r for r in rules.Rarity if r != rules.Rarity.LEGEND],
                )
                for i in every
            )


def thrifty_par(fights: list[list[Foe]], ability: Ability | None = None) -> int:
    """The Thrifty medal's heroes: as few as legends alone could win each
    fight with (the boss's ability counted in), and one to spare."""
    last = len(fights) - 1
    return (
        sum(
            math.ceil(
                (
                    _fight_stars(f)
                    + 1
                    + (ability.par_stars if ability and i == last else 0)
                )
                / MAX_HERO_STARS
            )
            for i, f in enumerate(fights)
        )
        + 1
    )


@dataclass
class Stage:
    number: int
    theme: str
    name: str
    # Each fight's challengers, by id, the first its lead; weakest first, the
    # boss last.
    fights: list[list[str]]
    # The theme's challengers it doesn't fight.
    gallery: list[str]
    ability: Ability
    twist: Twist
    hero_par: int


@dataclass
class World:
    name: str
    stages: list[Stage] = field(default_factory=list)


THEME_ORDER = list(rules.Theme)


def generate(
    foes: list[Foe],
    rates: list[WinRate],
    seed: str,
    names: CampaignNames | None = None,
    themes: list[str] | None = None,
) -> World:
    """A world from its week's `foes` (crowned ones left out), with the win
    rates its Arena gave. Every theme of `themes` (the themes of the days its
    week had fights, `fight_themes`; season 1's seven by default) is a stage,
    easiest first: the
    average effective stars of its challengers (`effective_stars`: their
    own, boost and Arena stars and their player's net win-rate stars), a
    theme without any counting as an average one. A
    stage fights its theme's best-rated challengers first, one fight each,
    then for the fights it has too few for, the ones of other themes the
    least used in the world (never twice in a stage while another isn't in
    it), never more than `MAX_DRAWINGS_PER_PLAYER` different drawings of a
    player (lower-ranked ones or one again instead). While its fights are
    short of its stars (effective ones), they take
    more challengers, the weakest fight first, up to `MAX_CHALLENGERS` and
    `MAX_STARS` a fight and `LAST_STAGE_STARS` a stage (stars before win
    rates, so a fight stays winnable). The boss fight, last, is the one of
    its top-rated challenger (its theme's best-rated, or its first borrowed
    one); the others go weakest first, by effective stars. No challengers,
    no stages."""
    rng = random.Random(seed)
    names = names or DEFAULT_NAMES
    world_names = list(names.worlds)
    rng.shuffle(world_names)
    world = World(name=world_names[0] if world_names else "The Unnamed Realm")
    ranked = sorted(foes, key=lambda f: -f.strength)
    if not ranked:
        return world
    by_theme: dict[str, list[Foe]] = {t.value: [] for t in rules.Theme}
    for f in ranked:
        by_theme.setdefault(f.theme, []).append(f)

    net = net_win_rates(rates)

    def effective(fight: list[Foe]) -> float:
        return sum(effective_stars(f, net) for f in fight)

    def stage_effective(fights: list[list[Foe]]) -> float:
        return sum(effective(f) for f in fights)

    def difficulty(group: list[Foe]) -> float:
        return effective(group) / len(group)

    average = difficulty(ranked)
    themes = sorted(
        themes if themes is not None else (t.value for t in rules.SEASON_THEMES[0]),
        key=lambda t: (
            difficulty(by_theme[t]) if by_theme[t] else average,
            THEME_ORDER.index(rules.Theme(t)),
        ),
    )
    counts = fight_counts(len(themes))

    uses: dict[str, int] = {}

    def use(f: Foe) -> None:
        uses[f.id] = uses.get(f.id, 0) + 1

    def allowed(stage: list[Foe], f: Foe) -> bool:
        """Whether `f` can join `stage`'s challengers: its player has fewer
        than `MAX_DRAWINGS_PER_PLAYER` other drawings in it."""
        drawings = {s.id for s in stage if s.subject == f.subject}
        return f.id in drawings or len(drawings) < MAX_DRAWINGS_PER_PLAYER

    leads: dict[str, list[Foe]] = {}
    for i, t in enumerate(themes):
        group: list[Foe] = []
        for f in by_theme[t]:
            if len(group) < counts[i] and allowed(group, f):
                group.append(f)
        leads[t] = group
    for group in leads.values():
        for f in group:
            use(f)

    for i, theme in enumerate(themes):
        stage = leads[theme]
        while len(stage) < counts[i]:
            stage.append(
                min(
                    (f for f in ranked if allowed(stage, f)),
                    key=lambda f: (
                        sum(s.id == f.id for s in stage),
                        uses.get(f.id, 0),
                        -f.strength,
                    ),
                )
            )
            use(stage[-1])
        fights = [[f] for f in stage]
        target = stage_stars(i, len(themes))

        while stage_effective(fights) < target:
            missing = target - stage_effective(fights)
            fitting = sorted(
                (
                    f
                    for f in ranked
                    if _stage_stars(fights) + f.total <= LAST_STAGE_STARS
                    and allowed([s for fight in fights for s in fight], f)
                ),
                key=lambda f: (
                    effective_stars(f, net) > missing,
                    uses.get(f.id, 0),
                    abs(effective_stars(f, net) - missing),
                ),
            )
            placed = False
            for candidate in fitting:
                room = sorted(
                    (
                        fight
                        for fight in fights
                        if len(fight) < MAX_CHALLENGERS
                        and _fight_stars(fight) + candidate.total <= MAX_STARS
                    ),
                    key=lambda fight: (
                        any(f.id == candidate.id for f in fight),
                        effective(fight),
                    ),
                )
                if room:
                    room[0].append(candidate)
                    use(candidate)
                    placed = True
                    break
            if not placed:
                break
        # The boss leads the first fight: the stage's top-rated challenger.
        boss, rest = fights[0], fights[1:]
        rest.sort(key=lambda fight: (effective(fight), _fight_stars(fight)))
        fights = [*rest, boss]

        abilities = [a for a in Ability if _fight_stars(fights[-1]) <= a.max_boss_stars]
        ability = abilities[rng.randrange(len(abilities))]
        twists = [t for t in Twist if reachable(t, fights, rates, ability)]
        twist = twists[rng.randrange(len(twists))] if twists else Twist.RAINBOW
        stage_names = names.stages.get(theme, [])
        fought = {f.id for fight in fights for f in fight}
        world.stages.append(
            Stage(
                number=i + 1,
                theme=theme,
                name=stage_names[rng.randrange(len(stage_names))]
                if stage_names
                else theme,
                fights=[[f.id for f in fight] for fight in fights],
                gallery=[f.id for f in by_theme[theme] if f.id not in fought],
                ability=ability,
                twist=twist,
                hero_par=thrifty_par(fights, ability),
            )
        )
    return world


@dataclass(frozen=True)
class Hero:
    """A hero sent into a campaign fight: its character id, the player it
    portrays (seat id) and its rarity."""

    id: str
    subject: str
    rarity: rules.Rarity


@dataclass(frozen=True)
class FightResult:
    """A campaign fight's stars, both sides: the fighters' rarities, their
    win-rate stars (by hero) and the stars the boss's ability takes from
    them (by hero, below 0), and the challengers' own, boost and Arena
    stars, their win-rate stars and the boss's ability's."""

    fighter_extra: list[int]
    fighter_ability: list[int]
    challenger_extra: int
    boss_ability: int
    fighter_stars: int
    challenger_stars: int

    @property
    def fighter_total(self) -> int:
        return self.fighter_stars + sum(self.fighter_extra) + sum(self.fighter_ability)

    @property
    def challenger_total(self) -> int:
        return self.challenger_stars + self.challenger_extra + self.boss_ability

    @property
    def fighters_win(self) -> bool:
        """Ties go to the challenger."""
        return self.fighter_total > self.challenger_total


def fight(
    foes: list[Foe],
    heroes: list[Hero],
    rates: list[WinRate],
    ability: Ability | None = None,
) -> FightResult:
    """The fight of `heroes` against `foes`: every hero meets every
    challenger, and each side gets its win-rate stars for each meeting. A
    boss fight has its boss's `ability`."""
    subjects = [f.subject for f in foes]
    ignored = None
    if ability == Ability.GIANT_SLAYER and heroes:
        # The first of the rarest.
        ignored = max(range(len(heroes)), key=lambda i: (heroes[i].rarity.stars, -i))

    challenger_extra = sum(
        extra_stars(rates, s, h.subject)
        for s in subjects
        for i, h in enumerate(heroes)
        if i != ignored
    )

    def hero_gets(i: int) -> int:
        if ability == Ability.SHIELD or i == ignored:
            return 0
        return sum(extra_stars(rates, heroes[i].subject, s) for s in subjects)

    return FightResult(
        fighter_extra=[hero_gets(i) for i in range(len(heroes))],
        fighter_ability=[
            -h.rarity.stars if i == ignored else 0 for i, h in enumerate(heroes)
        ],
        challenger_extra=challenger_extra,
        boss_ability=0
        if ability is None
        else challenger_extra
        if ability == Ability.RIVAL
        else ability.boss_stars(
            [h.rarity for h in heroes], subjects, [h.subject for h in heroes]
        ),
        fighter_stars=sum(h.rarity.stars for h in heroes),
        challenger_stars=_fight_stars(foes),
    )


def twist_met(
    twist: Twist, fights: list[tuple[list[Foe], list[Hero], FightResult]]
) -> bool:
    """Whether a clear with `fights` (challengers, heroes and outcome)
    meets `twist`."""
    match twist:
        case Twist.LONE_WOLF:
            return any(len(heroes) == 1 for _, heroes, _ in fights)
        case Twist.RAINBOW:
            return {h.rarity for _, heroes, _ in fights for h in heroes} == set(
                rules.Rarity
            )
        case Twist.HUMBLE_BEGINNINGS:
            return any(
                all(h.rarity == rules.Rarity.BASIC for h in heroes)
                for _, heroes, _ in fights
            )
        case Twist.WIN_RATE_WIZARD:
            return any(sum(result.fighter_extra) >= 2 for _, _, result in fights)
        case Twist.NO_LEGENDS:
            return all(
                h.rarity != rules.Rarity.LEGEND
                for _, heroes, _ in fights
                for h in heroes
            )


def medals(
    stage: Stage, fights: list[tuple[list[Foe], list[Hero], FightResult]]
) -> set[Medal]:
    """The medals a clear of `stage` with `fights` earns."""
    earned = set()
    if all(r.fighter_total == r.challenger_total + 1 for _, _, r in fights):
        earned.add(Medal.PHOTO_FINISH)
    if twist_met(stage.twist, fights):
        earned.add(Medal.TWIST)
    if sum(len(heroes) for _, heroes, _ in fights) <= stage.hero_par:
        earned.add(Medal.THRIFTY)
    return earned


class FightRejected(Exception):
    """A team that can't fight the next fight of a stage."""


def problem(
    stage: Stage,
    attempt: list[dict],
    used: set[str],
    heroes: list[Hero],
    challengers: set[str],
) -> str | None:
    """Why `heroes` can't fight the next fight of `stage`, with the current
    `attempt` (its fights so far), the heroes it `used` and the players of
    the next fight's `challengers`; None if they can."""
    if attempt and not attempt[-1]["won"]:
        return "This attempt is over: try the stage again."
    if len(attempt) >= len(stage.fights):
        return "Every fight of this stage is won."
    if not 1 <= len(heroes) <= rules.MAX_FIGHTERS:
        return f"Pick between 1 and {rules.MAX_FIGHTERS} fighters."
    if len({h.id for h in heroes}) < len(heroes):
        return "Pick every fighter once."
    if len({h.subject for h in heroes}) < len(heroes):
        return "Pick fighters of different players."
    if any(h.subject in challengers for h in heroes):
        return "Pick fighters of other players than the challengers'."
    if any(h.id in used for h in heroes):
        return "Each hero fights once per stage."
    return None


@dataclass(frozen=True)
class CampaignNames:
    """The funny names worlds and stages are drawn from: premade lists, one
    per theme for the stages."""

    worlds: tuple[str, ...]
    stages: dict[str, list[str]]


# The same lists as the frontend's (`CampaignNames.defaults`).
DEFAULT_NAMES = CampaignNames(
    worlds=(
        "The Kingdom of Questionable Snacks",
        "The Realm of Unread Group Chats",
        "The Duchy of Lost Socks",
        "The Empire of Almost Weekend",
        "The Republic of Reply-All",
        "The Land of Five More Minutes",
        "The Shire of Snoozed Alarms",
        "The Principality of Leftover Pizza",
        "The Archipelago of Tangled Earbuds",
        "The Commonwealth of Unfolded Laundry",
    ),
    stages={
        "forest": [
            "The Mossy Commute",
            "Grove of the Missed Bus",
            "The Squirrel Tax Office",
            "Thicket of Tangled Leashes",
            "The Allotment of Doom",
        ],
        "beach": [
            "Sunburn Shallows",
            "The Sandy Sandwich Dunes",
            "Lagoon of Lost Flip-Flops",
            "The Kiddie Pool Abyss",
            "The Sunbed Reservation Wars",
        ],
        "volcano": [
            "The Simmering Sock Drawer",
            "Mount Burnt Toast",
            "The Sauna of Regret",
            "Caldera of Cold Coffee",
            "The Hot Sauce Gauntlet",
        ],
        "snow": [
            "The Freezer Aisle Expanse",
            "Brain-Freeze Ridge",
            "Glacier of Forgotten Leftovers",
            "The Windshield Wastes",
            "Cold Shower Summit",
        ],
        "jungle": [
            "The Tangled Cable Canopy",
            "The Houseplant Uprising",
            "Swamp of the Sticky Floor",
            "The Steamy Bathroom Rainforest",
            "The Festival Mud Marsh",
        ],
        "space": [
            "The Showroom Maze Nebula",
            "Treadmill Orbit",
            "The Waiting Room Black Hole",
            "The Endless Spin Cycle",
            "The Flat-Pack Asteroid Belt",
        ],
        "castle": [
            "The Blanket Fort Citadel",
            "Hall of the Sunday Roast",
            "The Board Game Dungeon",
            "Throne of the Sofa",
            "Breakfast-in-Bed Keep",
        ],
        "sunken": [
            "The Soggy Sock Trench",
            "Puddle Reef of the 7:42",
            "The Drowned Laundromat",
            "Shipwreck of the Leaky Roof",
            "The Endless Shower Abyss",
        ],
        "bazaar": [
            "The Express Lane Dunes",
            "Oasis of the Free Samples",
            "The Wonky Trolley Caravan",
            "Market of Final Offers",
            "The Parcel Mirage",
        ],
        "swamp": [
            "The Leftover Bog",
            "Mire of the Endless Meeting",
            "The Sourdough Marshes",
            "Hump Day Hollow",
            "The Overflowing Bin Fen",
        ],
        "temple": [
            "The Junk Drawer Catacombs",
            "Shrine of the Lost Receipt",
            "The All-Nighter Archives",
            "Hall of Unread Emails",
            "The Ancient Remote Sanctum",
        ],
        "frontier": [
            "The Post Office Showdown",
            "Last Bus Gulch",
            "The Split Bill Saloon",
            "Vending Machine Canyon",
            "The Friday Clock-Out Trail",
        ],
        "sky": [
            "The Armrest Archipelago",
            "Security Line Summit",
            "The Window Seat Isles",
            "Lost Luggage Lagoon",
            "The Weekend Plan Heights",
        ],
        "candy": [
            "The Mixing Bowl Mountains",
            "Office Cake Plaza",
            "The Sugar Rush Rapids",
            "Midnight Snack Palace",
            "The Last Diet-Free Day",
        ],
    },
)


# What worlds generated before they were replaced keep: Home turf and
# Mirror Match needed heroes of a challenger's player, which a team can't
# have any more.
_RENAMED = {"home_turf": Ability.RIVAL.value, "mirror_match": Twist.RAINBOW.value}


def stage_from(data: dict) -> Stage:
    return Stage(
        number=data["number"],
        theme=data["theme"],
        name=data["name"],
        fights=data["fights"],
        gallery=data["gallery"],
        ability=Ability(_RENAMED.get(data["ability"], data["ability"])),
        twist=Twist(_RENAMED.get(data["twist"], data["twist"])),
        hero_par=data["hero_par"],
    )


def stage_data(stage: Stage) -> dict:
    return {
        "number": stage.number,
        "theme": stage.theme,
        "name": stage.name,
        "fights": stage.fights,
        "gallery": stage.gallery,
        "ability": stage.ability.value,
        "twist": stage.twist.value,
        "hero_par": stage.hero_par,
    }
