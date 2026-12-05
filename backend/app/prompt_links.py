"""Stores what used to be worked out again on every request (#431): the
premade prompts standing in for the ones nobody wrote, and the prompt each
challenger was drawn from. Run once by the migration that added them, while
the rules still work them out as they were shown to the players."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import days
from app.models import Character, Server


def store_all(session: Session) -> None:
    """Stores the premade prompts of every day that is over on every
    launched server (`days.prompts_of`), then links every challenger drawn
    so far to its prompt (`days.prompt_to_draw`). Commits."""
    servers = session.scalars(select(Server).where(Server.launched_at.is_not(None)))
    for server in servers.all():
        for prompt_day in range(1, days.current_day(server)):
            if days.prompts_on(server, prompt_day):
                days.prompts_of(session, server, prompt_day)
        challengers = session.scalars(
            select(Character).where(
                Character.server_id == server.id,
                Character.assignment_id.is_(None),
                Character.day.is_not(None),
                Character.prompt_id.is_(None),
            )
        ).all()
        for challenger in challengers:
            drawn = days.prompt_to_draw(
                session, server, challenger.day, challenger.artist
            )
            if drawn is not None:
                challenger.prompt_id = drawn.prompt_id
        session.commit()
