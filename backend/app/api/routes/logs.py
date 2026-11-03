from __future__ import annotations

from datetime import date, datetime, time

from fastapi import APIRouter, Depends, Query
from sqlalchemy import String, asc, cast, desc, func, or_, select
from sqlalchemy.orm import Session

from app.api.deps import require_roles
from app.constants import RoleCode
from app.db.session import get_db
from app.models import ActionLog, Role, User
from app.schemas import ActionLogList, ActionLogRead


router = APIRouter()


@router.get("", response_model=ActionLogList)
def list_logs(
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(RoleCode.ADMIN)),
    search: str | None = Query(default=None),
    user: str | None = Query(default=None),
    role: str | None = Query(default=None),
    entity_type: str | None = Query(default=None),
    date_from: date | None = Query(default=None),
    date_to: date | None = Query(default=None),
    sort: str = Query(default="desc", pattern="^(asc|desc)$"),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
) -> ActionLogList:
    query = select(ActionLog).outerjoin(User, ActionLog.user_id == User.id).outerjoin(Role, User.role_id == Role.id)
    count_query = select(func.count(ActionLog.id)).outerjoin(User, ActionLog.user_id == User.id).outerjoin(Role, User.role_id == Role.id)

    filters = []
    if search:
        filters.append(ActionLog.action.ilike(f"%{search.strip()}%"))
    if user:
        user_search = f"%{user.strip()}%"
        filters.append(or_(User.email.ilike(user_search), cast(ActionLog.user_id, String).ilike(user_search)))
    if role:
        filters.append(Role.name == role)
    if entity_type:
        filters.append(ActionLog.entity_type == entity_type)
    if date_from:
        filters.append(ActionLog.created_at >= datetime.combine(date_from, time.min))
    if date_to:
        filters.append(ActionLog.created_at <= datetime.combine(date_to, time.max))

    for item in filters:
        query = query.where(item)
        count_query = count_query.where(item)

    ordering = asc(ActionLog.created_at) if sort == "asc" else desc(ActionLog.created_at)
    rows = db.scalars(query.order_by(ordering).offset((page - 1) * page_size).limit(page_size)).all()
    total = db.scalar(count_query) or 0

    items = [
        ActionLogRead(
            id=row.id,
            user_id=row.user_id,
            user_email=row.user.email if row.user else None,
            user_role=row.user.role.name if row.user and row.user.role else None,
            action=row.action,
            entity_type=row.entity_type,
            entity_id=row.entity_id,
            created_at=row.created_at,
        )
        for row in rows
    ]
    return ActionLogList(items=items, total=total, page=page, page_size=page_size)
