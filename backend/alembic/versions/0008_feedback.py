"""SCRUM-81: feedback / app ratings sent from Settings (POST /feedback).

Revision ID: 0008
Revises: 0007
Create Date: 2026-12-13 20:30:00
"""
import sqlalchemy as sa
from alembic import op


revision = '0008'
down_revision = '0007'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'feedback',
        sa.Column('id', sa.Integer(), nullable=False),
        sa.Column('student_id', sa.Integer(), nullable=False),
        sa.Column('rating', sa.Integer(), nullable=True),
        sa.Column('message', sa.Text(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(['student_id'], ['students.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index('ix_feedback_student_id', 'feedback', ['student_id'])


def downgrade() -> None:
    op.drop_index('ix_feedback_student_id', table_name='feedback')
    op.drop_table('feedback')
