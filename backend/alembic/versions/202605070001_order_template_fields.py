"""Add order template fields.

Revision ID: 202605070001
Revises: 202605050001
Create Date: 2026-05-07
"""

from __future__ import annotations

from alembic import op
import sqlalchemy as sa


revision = "202605070001"
down_revision = "202605050001"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Колонки уже есть в начальной миграции; добавляем только для БД, созданных до нее.
    existing = {column["name"] for column in sa.inspect(op.get_bind()).get_columns("orders")}
    if "order_title" not in existing:
        op.add_column("orders", sa.Column("order_title", sa.String(length=255), nullable=True))
    if "order_basis" not in existing:
        op.add_column("orders", sa.Column("order_basis", sa.Text(), nullable=True))
    if "responsible_person" not in existing:
        op.add_column("orders", sa.Column("responsible_person", sa.String(length=255), nullable=True))


def downgrade() -> None:
    op.drop_column("orders", "responsible_person")
    op.drop_column("orders", "order_basis")
    op.drop_column("orders", "order_title")
