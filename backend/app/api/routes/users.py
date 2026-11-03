from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import require_roles
from app.constants import RoleCode
from app.core.security import get_password_hash
from app.db.session import get_db
from app.models import Employee, Role, User
from app.schemas import UserCreate, UserRead, UserUpdate
from app.services.audit import log_action


router = APIRouter()


def _get_role(db: Session, role_name: str) -> Role:
    role = db.scalar(select(Role).where(Role.name == role_name))
    if role is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Роль не найдена")
    return role


@router.get("", response_model=list[UserRead])
def list_users(
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(RoleCode.ADMIN)),
) -> list[User]:
    return db.scalars(select(User).order_by(User.id)).all()


@router.post("", response_model=UserRead, status_code=status.HTTP_201_CREATED)
def create_user(
    payload: UserCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.ADMIN)),
) -> User:
    existing = db.scalar(select(User).where(User.email == payload.email))
    if existing:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Пользователь с таким email уже существует")

    role = _get_role(db, payload.role_name)
    employee_id = payload.employee_id
    if payload.employee:
        employee = Employee(**payload.employee.model_dump())
        db.add(employee)
        db.flush()
        employee_id = employee.id

    user = User(
        email=payload.email,
        password_hash=get_password_hash(payload.password),
        role_id=role.id,
        employee_id=employee_id,
        is_active=payload.is_active,
    )
    db.add(user)
    db.flush()
    log_action(db, current_user, "Создан пользователь", "user", user.id)
    db.commit()
    db.refresh(user)
    return user


@router.patch("/{user_id}", response_model=UserRead)
def update_user(
    user_id: int,
    payload: UserUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.ADMIN)),
) -> User:
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Пользователь не найден")

    role_changed = False
    if payload.role_name:
        old_role_name = user.role.name
        user.role_id = _get_role(db, payload.role_name).id
        role_changed = old_role_name != payload.role_name
    if payload.is_active is not None:
        user.is_active = payload.is_active

    log_action(db, current_user, "Изменен пользователь", "user", user.id)
    if role_changed:
        log_action(db, current_user, f"Назначена роль: {payload.role_name}", "user", user.id)
    db.commit()
    db.refresh(user)
    return user
