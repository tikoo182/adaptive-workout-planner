"""add HealthKit workout identifiers

Revision ID: 2c01e644aa10
Revises: 8f59a2d7c1e4
Create Date: 2026-11-16

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "2c01e644aa10"
down_revision: Union[str, Sequence[str], None] = "8f59a2d7c1e4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("completed_workouts", sa.Column("healthkit_id", sa.String(36), nullable=True))
    op.add_column("completed_workouts", sa.Column("source_activity", sa.String(80), nullable=True))
    op.create_unique_constraint("uq_completed_workouts_healthkit_id", "completed_workouts", ["healthkit_id"])


def downgrade() -> None:
    op.drop_constraint("uq_completed_workouts_healthkit_id", "completed_workouts", type_="unique")
    op.drop_column("completed_workouts", "source_activity")
    op.drop_column("completed_workouts", "healthkit_id")
