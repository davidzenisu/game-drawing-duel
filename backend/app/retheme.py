"""Re-themes a week's challengers to the themes their days have now.

A challenger keeps the theme it was written for (`ChallengerPrompt.theme`,
`Character.theme`): the theme of the day it's fought. When the themes of a
season change after a server's week has started (season 2's themes shipping
after its week 7 began), that week's challengers were given the old ones.
This gives every challenger fought in the week the theme its fight day has
now (`days.challenger_theme`), its prompt and its drawing alike; prompts
already handed out keep their descriptions. Run it once, from `backend/`,
with the server's code and the week (week 0 is the launch week):

    uv run python -m app.retheme 123456 7 --dry-run
    uv run python -m app.retheme 123456 7
"""

import argparse
import os
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import days
from app.database import _get_session_factory
from app.models import ChallengerPrompt, Character, Server, ServerSeat
from app.rules import CHALLENGER


@dataclass(frozen=True)
class Rethemed:
    """How many prompts and drawings changed theme."""

    prompts: int
    characters: int


def fight_days(server: Server, week: int) -> range:
    """The days of the game in `week` (week 0 is the launch week)."""
    first = days.week_start(server, 1) + 7 * week
    return range(first, first + 7)


def retheme_week(session: Session, server: Server, week: int) -> Rethemed:
    """Gives every challenger fought in `week` the theme of its fight day,
    its prompt and its drawing; adds the changes to the session."""
    fought = fight_days(server, week)
    seats = select(ServerSeat.id).where(ServerSeat.server_id == server.id)
    prompts = 0
    for prompt in session.scalars(
        select(ChallengerPrompt).where(
            ChallengerPrompt.author_seat_id.in_(seats),
            ChallengerPrompt.day >= fought.start - days.FIGHT_DAY_OFFSET,
            ChallengerPrompt.day < fought.stop - days.FIGHT_DAY_OFFSET,
        )
    ):
        theme = days.challenger_theme(server, prompt.day).value
        if prompt.theme != theme:
            prompt.theme = theme
            prompts += 1
    characters = 0
    for character in session.scalars(
        select(Character).where(
            Character.artist_seat_id.in_(seats),
            Character.prompt == CHALLENGER,
            Character.day >= fought.start - days.FIGHT_AFTER_DRAWING,
            Character.day < fought.stop - days.FIGHT_AFTER_DRAWING,
        )
    ):
        theme = days.theme_of(server, character.day + days.FIGHT_AFTER_DRAWING)
        if character.theme != theme.value:
            character.theme = theme.value
            characters += 1
    return Rethemed(prompts, characters)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("code", help="the server's 6-digit code")
    parser.add_argument("week", type=int, help="the week (0 is the launch week)")
    parser.add_argument(
        "--dry-run", action="store_true", help="count the changes, save nothing"
    )
    args = parser.parse_args()
    database_url = os.environ["DATABASE_URL"]
    with _get_session_factory(database_url)() as session:
        server = session.scalar(select(Server).where(Server.code == args.code))
        if server is None:
            raise SystemExit(f"No server with code {args.code}.")
        done = retheme_week(session, server, args.week)
        print(
            f"Week {args.week} of {args.code}: {done.prompts} prompts and "
            f"{done.characters} drawings re-themed."
        )
        if args.dry_run:
            session.rollback()
            print("Dry run: nothing saved.")
        else:
            session.commit()


if __name__ == "__main__":
    main()
