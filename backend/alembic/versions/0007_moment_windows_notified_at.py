"""SCRUM-82: remember when the IBA Moment push was sent for each window, so it is sent only once.

Revision ID: 0007
Revises: 0006
Create Date: 2026-12-06 10:00:00
"""
import sqlalchemy as sa
from alembic import op


revision = '0007'
down_revision = '0006'
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table('moment_windows', schema=None) as batch_op:
        batch_op.add_column(sa.Column('notified_at', sa.DateTime(timezone=True), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table('moment_windows', schema=None) as batch_op:
        batch_op.drop_column('notified_at')
