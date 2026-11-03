from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.constants import DEFAULT_DOCUMENT_TYPES, RegistrationStatus, RequestStatus
from app.db.session import get_db
from app.models import Role, User
from app.schemas import RoleRead, StatusCatalog, UserRead


router = APIRouter()


@router.get("/statuses", response_model=StatusCatalog)
def get_statuses(_: User = Depends(get_current_user)) -> StatusCatalog:
    return StatusCatalog(
        request_statuses=[status.value for status in RequestStatus],
        registration_statuses=[status.value for status in RegistrationStatus],
    )


@router.get("/roles", response_model=list[RoleRead])
def get_roles(db: Session = Depends(get_db), _: User = Depends(get_current_user)) -> list[Role]:
    return db.scalars(select(Role).order_by(Role.id)).all()


@router.get("/managers", response_model=list[UserRead])
def get_managers(db: Session = Depends(get_db), _: User = Depends(get_current_user)) -> list[User]:
    return db.scalars(select(User).join(Role).where(Role.name == "manager").order_by(User.email)).all()


@router.get("/document-form-definitions")
def get_form_definitions(_: User = Depends(get_current_user)) -> list[dict]:
    return DEFAULT_DOCUMENT_TYPES
