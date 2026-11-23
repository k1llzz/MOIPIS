"""Process interaction: roles, links, state actions, async events.

Revision ID: 202611150001
Revises: 202611140001
Create Date: 2026-11-15
"""

from __future__ import annotations

from pathlib import Path

from alembic import op


revision = "202611150001"
down_revision = "202611140001"
branch_labels = None
depends_on = None

SQL_DIR = Path(__file__).resolve().parents[2] / "sql"


def _run_sql_file(name: str) -> None:
    # напрямую через psycopg без параметров: '%' в PL/pgSQL (%ROWTYPE) не разбирается как плейсхолдер
    op.get_bind().connection.driver_connection.execute((SQL_DIR / name).read_text(encoding="utf-8"))


def upgrade() -> None:
    _run_sql_file("05_interaction_schema.sql")
    _run_sql_file("06_interaction_procedures.sql")


def downgrade() -> None:
    bind = op.get_bind()
    for signature in (
        "ins_role(VARCHAR, VARCHAR, INTEGER, VARCHAR, INTEGER, INTEGER, INTEGER, INTEGER, INTEGER)",
        "ins_state_action(INTEGER, INTEGER, INTEGER, VARCHAR, INTEGER, INTEGER)",
        "ins_predicat_ex(INTEGER, INTEGER, SMALLINT, INTEGER, VARCHAR, VARCHAR)",
        "tr_last(INTEGER)",
        "cmp_op(INTEGER, INTEGER, VARCHAR)",
        "eval_predicat(INTEGER, INTEGER, INTEGER, INTEGER, SMALLINT)",
        "eval_guard(INTEGER, INTEGER, INTEGER, INTEGER, INTEGER, SMALLINT)",
        "predicat_text(INTEGER)",
        "run_state_actions(INTEGER, INTEGER, INTEGER)",
        "exec_decision(INTEGER, INTEGER, INTEGER, TEXT, BOOLEAN)",
        "assign_member(INTEGER, INTEGER, INTEGER, INTEGER)",
        "dispatch_events(INTEGER)",
        "main_process(INTEGER)",
        "read_links(INTEGER)",
        "read_events(INTEGER)",
    ):
        bind.exec_driver_sql(f"DROP FUNCTION IF EXISTS {signature} CASCADE")
    for table in ("process_event", "state_action", "proc_link"):
        bind.exec_driver_sql(f"DROP TABLE IF EXISTS {table} CASCADE")
    bind.exec_driver_sql("ALTER TABLE predicat DROP CONSTRAINT IF EXISTS predicat_role_quant")
    bind.exec_driver_sql("ALTER TABLE predicat DROP COLUMN IF EXISTS id_role, DROP COLUMN IF EXISTS quant, DROP COLUMN IF EXISTS op")
    bind.exec_driver_sql("DROP TABLE IF EXISTS role_pr CASCADE")
    bind.exec_driver_sql("ALTER TABLE type_decision DROP COLUMN IF EXISTS is_system")
    # процедуры задания 3-1-1 (make_decision, available_decisions, find_type_process, read_transitions,
    # ins_predicat) восстанавливаются повторным выполнением 02_process_procedures.sql
    _run_sql_file("02_process_procedures.sql")
