from __future__ import annotations

from logging.config import fileConfig

from alembic import context
from sqlalchemy import engine_from_config, pool

from app.core.config import settings
from app.db.base import Base
from app import models  # noqa: F401


config = context.config
config.set_main_option("sqlalchemy.url", settings.database_url)

if config.config_file_name is not None:
    fileConfig(config.config_file_name)

target_metadata = Base.metadata

# Таблицы каркаса процессов создаются SQL-скриптами (sql/01_process_schema.sql),
# а не ORM-моделями — autogenerate не должен предлагать их удалить.
PROCESS_TABLES = {
    "type_state", "type_decision", "gr_person", "type_process", "state", "decision",
    "access_state", "predicat", "formula", "class_param", "process", "trajectory",
    "role_pr", "proc_link", "state_action", "process_event",
}


def include_object(obj, name, type_, reflected, compare_to):
    if type_ == "table" and name in PROCESS_TABLES:
        return False
    return True


def run_migrations_offline() -> None:
    context.configure(
        url=settings.database_url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
    )

    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    connectable = engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )

    with connectable.connect() as connection:
        context.configure(connection=connection, target_metadata=target_metadata, include_object=include_object)
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()

