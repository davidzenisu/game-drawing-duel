"""campaign shared heroes

The hero each player shares in the campaign, the supporting hero borrowed
for an attempt at a stage, and the reason of a gift the game sends only
once: the stars a first clear with a supporting hero gives its owner
(#471).

Revision ID: abeec70f71ef
Revises: 500ea0d05aeb
Create Date: 2026-12-07 15:22:55.595510

"""
from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = 'abeec70f71ef'
down_revision: str | Sequence[str] | None = '500ea0d05aeb'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table('campaign_shared_hero',
    sa.Column('id', sa.Uuid(), nullable=False),
    sa.Column('seat_id', sa.Uuid(), nullable=False),
    sa.Column('character_id', sa.Uuid(), nullable=False),
    sa.ForeignKeyConstraint(['character_id'], ['game.character.id'], ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['seat_id'], ['game.server_seat.id'], ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id'),
    sa.UniqueConstraint('seat_id'),
    schema='game'
    )
    op.create_index(op.f('ix_campaign_shared_hero_character_id'), 'campaign_shared_hero', ['character_id'], unique=False, schema='game')
    op.add_column('campaign_progress', sa.Column('support', sa.JSON(), nullable=True), schema='game')
    op.add_column('gift', sa.Column('reason', sa.Text(), nullable=True), schema='game')
    op.create_unique_constraint('gift_reason_key', 'gift', ['reason'], schema='game')


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_constraint('gift_reason_key', 'gift', schema='game', type_='unique')
    op.drop_column('gift', 'reason', schema='game')
    op.drop_column('campaign_progress', 'support', schema='game')
    op.drop_index(op.f('ix_campaign_shared_hero_character_id'), table_name='campaign_shared_hero', schema='game')
    op.drop_table('campaign_shared_hero', schema='game')
