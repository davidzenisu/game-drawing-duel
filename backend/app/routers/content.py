"""The prompt hints, each a description with its premade title, and the
starter prompts of the setup drawings, for the accounts with the content
permission (`auth.CONTENT_PERMISSION`).

Both can also be added in batches of several themes or types at once, e.g.
from a CSV file of the Game content screen: every row is checked before
any is added, so a batch is added whole or not at all.

New hints are used from the day after they were added. Retiring a hint keeps
it for the rest of the day, so the picks of a day never change (see
`days.hints_on`); a retired hint stays in the database but isn't listed.
Starter prompts are given out from the next setup on, and retired ones not
anymore (see `setup.give_hints`).
"""

import uuid

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.auth import require_content_editor
from app.database import utc_now
from app.deps import DbSession
from app.models import SetupHint, ThemeHint
from app.rules import SetupPrompt, Theme
from app.schemas import (
    ContentAdd,
    ContentAdded,
    ContentBatchAdd,
    ContentItem,
    SetupHintAdd,
    SetupHintAdded,
    SetupHintBatchAdd,
    SetupHintItem,
)

router = APIRouter(
    prefix="/content",
    tags=["content"],
    dependencies=[Depends(require_content_editor)],
)


def _item(hint: ThemeHint) -> ContentItem:
    return ContentItem(
        id=hint.id,
        theme=Theme(hint.theme),
        text=hint.text,
        premade_title=hint.premade_title,
        created_at=hint.created_at,
    )


def _in_use(session: Session, theme: Theme | None) -> list[ThemeHint]:
    # The Christmas hints aren't a theme's: the Game content screen has none.
    query = select(ThemeHint).where(
        ThemeHint.retired_at.is_(None), ThemeHint.theme.in_(list(Theme))
    )
    if theme is not None:
        query = query.where(ThemeHint.theme == theme.value)
    return list(session.scalars(query.order_by(ThemeHint.theme, ThemeHint.created_at)))


@router.get("/hints", response_model=list[ContentItem])
def list_hints(session: DbSession, theme: Theme | None = None) -> list[ContentItem]:
    """The prompt hints in use, optionally of one theme."""
    return [_item(hint) for hint in _in_use(session, theme)]


@router.post("/hints", response_model=ContentAdded, status_code=status.HTTP_201_CREATED)
def add_hints(body: ContentAdd, session: DbSession) -> ContentAdded:
    """Adds prompt hints to a theme, each with its premade title, used from
    tomorrow on. Descriptions the theme has already are skipped."""
    known = {hint.text.casefold() for hint in _in_use(session, body.theme)}
    added, skipped = [], []
    for draft in body.hints:
        if draft.text.casefold() in known:
            skipped.append(draft.text)
            continue
        known.add(draft.text.casefold())
        hint = ThemeHint(
            theme=body.theme.value, text=draft.text, premade_title=draft.premade_title
        )
        session.add(hint)
        added.append(hint)
    session.commit()
    return ContentAdded(added=[_item(hint) for hint in added], skipped=skipped)


def _repeated_rows(keys: list[tuple[str, str]]) -> list[str]:
    """The problems of a batch whose rows repeat a description of the same
    theme or type (ignoring case), by row number from 1."""
    first: dict[tuple[str, str], int] = {}
    problems = []
    for row, (group, text) in enumerate(keys, start=1):
        key = (group, text.casefold())
        if key in first:
            problems.append(f"Row {row} repeats row {first[key]}: {text}")
        else:
            first[key] = row
    return problems


@router.post(
    "/hints/batch",
    response_model=ContentAdded,
    status_code=status.HTTP_201_CREATED,
)
def add_hints_batch(body: ContentBatchAdd, session: DbSession) -> ContentAdded:
    """Adds prompt hints to several themes at once, all or none: a row that
    repeats another one's description in the same theme rejects the batch.
    Descriptions a theme has already are skipped, as with `add_hints`."""
    problems = _repeated_rows([(draft.theme.value, draft.text) for draft in body.hints])
    if problems:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail=problems)
    known = {
        (hint.theme, hint.text.casefold()) for hint in _in_use(session, theme=None)
    }
    added, skipped = [], []
    for draft in body.hints:
        if (draft.theme.value, draft.text.casefold()) in known:
            skipped.append(draft.text)
            continue
        hint = ThemeHint(
            theme=draft.theme.value, text=draft.text, premade_title=draft.premade_title
        )
        session.add(hint)
        added.append(hint)
    session.commit()
    return ContentAdded(added=[_item(hint) for hint in added], skipped=skipped)


@router.delete("/hints/{hint_id}", status_code=status.HTTP_204_NO_CONTENT)
def retire_hint(hint_id: uuid.UUID, session: DbSession) -> None:
    """Retires a prompt hint: it's still used for the rest of the day."""
    hint = session.get(ThemeHint, hint_id)
    if hint is None or hint.retired_at is not None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such hint")
    hint.retired_at = utc_now()
    session.commit()


def _setup_item(hint: SetupHint) -> SetupHintItem:
    return SetupHintItem(
        id=hint.id,
        prompt=SetupPrompt(hint.prompt),
        text=hint.text,
        created_at=hint.created_at,
    )


def _setup_in_use(session: Session, prompt: SetupPrompt | None) -> list[SetupHint]:
    query = select(SetupHint).where(SetupHint.retired_at.is_(None))
    if prompt is not None:
        query = query.where(SetupHint.prompt == prompt.value)
    return list(session.scalars(query.order_by(SetupHint.prompt, SetupHint.created_at)))


@router.get("/setup-hints", response_model=list[SetupHintItem])
def list_setup_hints(
    session: DbSession, prompt: SetupPrompt | None = None
) -> list[SetupHintItem]:
    """The starter prompts in use, optionally of one setup prompt type."""
    return [_setup_item(hint) for hint in _setup_in_use(session, prompt)]


@router.post(
    "/setup-hints",
    response_model=SetupHintAdded,
    status_code=status.HTTP_201_CREATED,
)
def add_setup_hints(body: SetupHintAdd, session: DbSession) -> SetupHintAdded:
    """Adds starter prompts to a setup prompt type, given out from the next
    setup on. Texts the type has already are skipped."""
    known = {hint.text.casefold() for hint in _setup_in_use(session, body.prompt)}
    added, skipped = [], []
    for text in body.texts:
        if text.casefold() in known:
            skipped.append(text)
            continue
        known.add(text.casefold())
        hint = SetupHint(prompt=body.prompt.value, text=text)
        session.add(hint)
        added.append(hint)
    session.commit()
    return SetupHintAdded(added=[_setup_item(h) for h in added], skipped=skipped)


@router.post(
    "/setup-hints/batch",
    response_model=SetupHintAdded,
    status_code=status.HTTP_201_CREATED,
)
def add_setup_hints_batch(
    body: SetupHintBatchAdd, session: DbSession
) -> SetupHintAdded:
    """Adds starter prompts to several setup prompt types at once, all or
    none: a row that repeats another one's text for the same type rejects
    the batch. Texts a type has already are skipped, as with
    `add_setup_hints`."""
    problems = _repeated_rows(
        [(draft.prompt.value, draft.text) for draft in body.hints]
    )
    if problems:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail=problems)
    known = {
        (hint.prompt, hint.text.casefold())
        for hint in _setup_in_use(session, prompt=None)
    }
    added, skipped = [], []
    for draft in body.hints:
        if (draft.prompt.value, draft.text.casefold()) in known:
            skipped.append(draft.text)
            continue
        hint = SetupHint(prompt=draft.prompt.value, text=draft.text)
        session.add(hint)
        added.append(hint)
    session.commit()
    return SetupHintAdded(added=[_setup_item(h) for h in added], skipped=skipped)


@router.delete("/setup-hints/{hint_id}", status_code=status.HTTP_204_NO_CONTENT)
def retire_setup_hint(hint_id: uuid.UUID, session: DbSession) -> None:
    """Retires a starter prompt: setups started from now on don't get it."""
    hint = session.get(SetupHint, hint_id)
    if hint is None or hint.retired_at is not None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such starter prompt")
    hint.retired_at = utc_now()
    session.commit()
