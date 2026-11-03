from __future__ import annotations

from sqlalchemy.orm import Session

from app.models import ActionLog, User


def log_action(
    db: Session,
    user: User | None,
    action: str,
    entity_type: str,
    entity_id: int | None = None,
    *,
    commit: bool = False,
) -> None:
    db.add(
        ActionLog(
            user_id=user.id if user else None,
            action=action,
            entity_type=entity_type,
            entity_id=entity_id,
        )
    )
    if commit:
        db.commit()

