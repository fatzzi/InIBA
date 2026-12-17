"""SCRUM-50: allow reporting again after a decision (API doc 3.9 / 5.5: 409 only for a *pending* report)

0001 made (reporter, post) and (reporter, student) unique forever, so after the team ignored a
report the same student could never report that post or account again (it would crash with a 500).
The "one pending report" rule is now checked in app/services/reports.py; plain indexes keep the
lookup fast.

Revision ID: 0006
Revises: 0005
Create Date: 2026-12-02 20:00:00
"""
from alembic import op


revision = '0006'
down_revision = '0005'
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table('reports', schema=None) as batch_op:
        batch_op.drop_constraint('uq_report_reporter_post', type_='unique')
        batch_op.drop_constraint('uq_report_reporter_student', type_='unique')
        batch_op.create_index('ix_reports_reporter_post', ['reporter_id', 'post_id'], unique=False)
        batch_op.create_index('ix_reports_reporter_student', ['reporter_id', 'reported_student_id'], unique=False)


def downgrade() -> None:
    with op.batch_alter_table('reports', schema=None) as batch_op:
        batch_op.drop_index('ix_reports_reporter_student')
        batch_op.drop_index('ix_reports_reporter_post')
        batch_op.create_unique_constraint('uq_report_reporter_student', ['reporter_id', 'reported_student_id'])
        batch_op.create_unique_constraint('uq_report_reporter_post', ['reporter_id', 'post_id'])
