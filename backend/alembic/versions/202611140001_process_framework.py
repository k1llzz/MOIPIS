"""Process framework: templates, instances, trajectory, SQL procedures.

Revision ID: 202611140001
Revises: 202605070001
Create Date: 2026-11-14
"""

from __future__ import annotations

from pathlib import Path

from alembic import op


revision = "202611140001"
down_revision = "202605070001"
branch_labels = None
depends_on = None

SQL_DIR = Path(__file__).resolve().parents[2] / "sql"

PROCESS_TABLES = [
    "trajectory",
    "process",
    "class_param",
    "formula",
    "predicat",
    "access_state",
    "decision",
    "state",
    "type_process",
    "gr_person",
    "type_decision",
    "type_state",
]

PROCESS_FUNCTIONS = [
    "ins_type_state(VARCHAR, VARCHAR)",
    "ins_decision(VARCHAR, VARCHAR, VARCHAR)",
    "ins_gr_person(VARCHAR, VARCHAR)",
    "ins_class_param(VARCHAR, VARCHAR, VARCHAR, SMALLINT, NUMERIC, NUMERIC)",
    "ins_type_process(VARCHAR, INTEGER, VARCHAR, INTEGER, SMALLINT, TEXT)",
    "ins_state(INTEGER, INTEGER, SMALLINT, SMALLINT)",
    "ins_state_decision(INTEGER, INTEGER, INTEGER)",
    "ins_access_state(INTEGER, INTEGER, INTEGER)",
    "ins_predicat(INTEGER, INTEGER, SMALLINT)",
    "ins_formula(INTEGER, INTEGER, INTEGER, INTEGER, INTEGER)",
    "copy_type_process(INTEGER, VARCHAR, VARCHAR)",
    "find_type_process(INTEGER)",
    "read_transitions(INTEGER)",
    "check_all_par(INTEGER)",
    "ins_process(INTEGER, INTEGER, INTEGER)",
    "make_decision(INTEGER, INTEGER, INTEGER, TEXT)",
    "available_decisions(INTEGER, INTEGER)",
    "has_access(INTEGER, INTEGER)",
    "eval_guard(INTEGER, INTEGER, INTEGER, INTEGER, SMALLINT)",
    "cur_position(INTEGER)",
    "read_trajectory(INTEGER)",
]


def _run_sql_file(name: str) -> None:
    # exec_driver_sql: без разбора ":param" и "%" — тела PL/pgSQL передаются как есть
    op.get_bind().exec_driver_sql((SQL_DIR / name).read_text(encoding="utf-8"))


def upgrade() -> None:
    _run_sql_file("01_process_schema.sql")
    _run_sql_file("02_process_procedures.sql")


def downgrade() -> None:
    bind = op.get_bind()
    for signature in PROCESS_FUNCTIONS:
        bind.exec_driver_sql(f"DROP FUNCTION IF EXISTS {signature} CASCADE")
    for table in PROCESS_TABLES:
        bind.exec_driver_sql(f"DROP TABLE IF EXISTS {table} CASCADE")
