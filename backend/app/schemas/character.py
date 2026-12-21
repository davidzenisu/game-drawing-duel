import uuid
from typing import Annotated, Any, Literal

from pydantic import (
    BaseModel,
    Discriminator,
    Field,
    StringConstraints,
    Tag,
    model_validator,
)

from app.rules import MAX_TITLE_LENGTH

# Points are normalised to the canvas, see `Stroke` in the frontend.
Coordinate = Annotated[float, Field(ge=0, le=1)]

# Generous limits a drawing never reaches, to keep the files small.
MAX_STROKES = 5_000
MAX_POINTS = 200_000


def _require_pairs(points: list[float]) -> None:
    if len(points) % 2:
        raise ValueError("points must be pairs of x and y")


class StrokeData(BaseModel):
    # ARGB, e.g. 0xFF000000 for black.
    color: int = Field(ge=0, le=0xFFFFFFFF)
    # Relative to the canvas width.
    width: float = Field(gt=0, le=0.25)
    # x and y of every point, one after the other.
    points: list[Coordinate] = Field(min_length=2)

    @model_validator(mode="after")
    def _check_pairs(self) -> StrokeData:
        _require_pairs(self.points)
        return self

    @property
    def point_count(self) -> int:
        return len(self.points) // 2


class FillData(BaseModel):
    """An area filled with the bucket, see `Fill` in the frontend."""

    type: Literal["fill"]
    # ARGB, e.g. 0xFF000000 for black.
    color: int = Field(ge=0, le=0xFFFFFFFF)
    # Its outline and the outlines of its holes, each closed and at least
    # three points (x and y one after the other), filled by the even-odd rule.
    contours: list[Annotated[list[Coordinate], Field(min_length=6)]] = Field(
        min_length=1
    )

    @model_validator(mode="after")
    def _check_pairs(self) -> FillData:
        for contour in self.contours:
            _require_pairs(contour)
        return self

    @property
    def point_count(self) -> int:
        return sum(len(c) for c in self.contours) // 2


def _mark_kind(mark: Any) -> str:
    kind = mark.get("type") if isinstance(mark, dict) else getattr(mark, "type", None)
    return "fill" if kind == "fill" else "stroke"


# A stroke has no type, a fill has "type": "fill".
Mark = Annotated[
    Annotated[StrokeData, Tag("stroke")] | Annotated[FillData, Tag("fill")],
    Discriminator(_mark_kind),
]


class SketchData(BaseModel):
    # Strokes and fills, in the order they were drawn.
    strokes: list[Mark] = Field(min_length=1, max_length=MAX_STROKES)

    @model_validator(mode="after")
    def _check_size(self) -> SketchData:
        if sum(s.point_count for s in self.strokes) > MAX_POINTS:
            raise ValueError("The drawing has too many points")
        return self


Title = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=MAX_TITLE_LENGTH),
]


# The most drawings one request loads.
MAX_SKETCHES_AT_ONCE = 100


class SketchesRequest(BaseModel):
    """The characters whose drawings to load in one request."""

    ids: list[uuid.UUID] = Field(min_length=1, max_length=MAX_SKETCHES_AT_ONCE)


class DrawingSubmit(BaseModel):
    title: Title
    sketch: SketchData


class PromptSubmit(BaseModel):
    """Step 1: the person who fits the description best, and a title."""

    subject_position: int
    title: Title


class ChallengerSubmit(BaseModel):
    """The title comes with the prompt."""

    sketch: SketchData


class CharacterResponse(BaseModel):
    """A drawn character; its sketch is at `/characters/{id}/sketch`."""

    id: uuid.UUID
    title: str
    # An `app.rules.Rarity`.
    rarity: str
    # An `app.rules.SetupPrompt`, or "challenger".
    prompt: str
    artist_position: int
    subject_position: int
    # For challengers: the day they were drawn and their `app.rules.Theme`.
    day: int | None = None
    theme: str | None = None
    # For challengers in the pool and your collection: who wrote the prompt
    # it was drawn from, by roster position (`app.days.prompt_authors`);
    # `default_prompt` if they wrote none, so a premade title stood in.
    prompt_author_position: int | None = None
    default_prompt: bool = False
