"""SCRUM-85: campus calendar events (GET /events, POST /events, DELETE /events/{id}).

Revision ID: 0009
Revises: 0008
Create Date: 2026-12-15 18:00:00
"""
import sqlalchemy as sa
from alembic import op


revision = '0009'
down_revision = '0008'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'events',
        sa.Column('id', sa.Integer(), nullable=False),
        sa.Column('title', sa.String(length=100), nullable=False),
        sa.Column('description', sa.Text(), nullable=True),
        sa.Column('starts_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('ends_at', sa.DateTime(timezone=True), nullable=True),
        sa.Column('location_tag_id', sa.Integer(), nullable=True),
        sa.Column('society_id', sa.Integer(), nullable=True),
        sa.Column('created_by', sa.Integer(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(['location_tag_id'], ['location_tags.id'], ondelete='SET NULL'),
        sa.ForeignKeyConstraint(['society_id'], ['societies.id'], ondelete='SET NULL'),
        sa.ForeignKeyConstraint(['created_by'], ['students.id'], ondelete='SET NULL'),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index('ix_events_starts_at', 'events', ['starts_at'])
    op.create_index('ix_events_society_id', 'events', ['society_id'])


def downgrade() -> None:
    op.drop_index('ix_events_society_id', table_name='events')
    op.drop_index('ix_events_starts_at', table_name='events')
    op.drop_table('events')
