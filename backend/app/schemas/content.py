import uuid
from datetime import datetime
from typing import Annotated

from pydantic import BaseModel, Field, StringConstraints

from app.rules import MAX_TITLE_LENGTH, HintPool, SetupPrompt

Text = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)]
Title = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=MAX_TITLE_LENGTH),
]


class ContentItem(BaseModel):
    """A prompt hint in use: a description and the premade title that stands
    in if the player who got it writes none."""

    id: uuid.UUID
    theme: HintPool
    text: str
    premade_title: str
    # It's used from the day after.
    created_at: datetime


class HintDraft(BaseModel):
    text: Text
    premade_title: Title


class ContentAdd(BaseModel):
    """Hints to add to a theme, or to the Christmas days."""

    theme: HintPool
    hints: list[HintDraft] = Field(min_length=1, max_length=200)


# The most rows one upload (a CSV file of the Game content screen) adds.
MAX_UPLOAD_ROWS = 1000


class ThemedHintDraft(HintDraft):
    """A hint with the theme it's added to."""

    theme: HintPool


class ContentBatchAdd(BaseModel):
    """Hints to add to several themes at once, e.g. from a CSV file: all of
    them or none."""

    hints: list[ThemedHintDraft] = Field(min_length=1, max_length=MAX_UPLOAD_ROWS)


class ContentAdded(BaseModel):
    added: list[ContentItem]
    # Descriptions left out: the theme has them already (ignoring case), or
    # they came twice.
    skipped: list[str]


class SetupHintItem(BaseModel):
    """A starter prompt in use: what a setup drawing of its prompt type
    shows of the person drawn, e.g. "Them by night" for the alter."""

    id: uuid.UUID
    prompt: SetupPrompt
    text: str
    # It's given out from the next setup on.
    created_at: datetime


class SetupHintAdd(BaseModel):
    """Starter prompts to add to a setup prompt type."""

    prompt: SetupPrompt
    texts: list[Text] = Field(min_length=1, max_length=200)


class SetupHintAdded(BaseModel):
    added: list[SetupHintItem]
    # Texts left out: the prompt type has them already (ignoring case), or
    # they came twice.
    skipped: list[str]


class SetupHintDraft(BaseModel):
    """A starter prompt with the setup prompt type it's added to."""

    prompt: SetupPrompt
    text: Text


class SetupHintBatchAdd(BaseModel):
    """Starter prompts to add to several setup prompt types at once, e.g.
    from a CSV file: all of them or none."""

    hints: list[SetupHintDraft] = Field(min_length=1, max_length=MAX_UPLOAD_ROWS)
