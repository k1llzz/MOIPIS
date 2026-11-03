from __future__ import annotations

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import desc, select
from sqlalchemy.orm import Session

from app.api.deps import require_roles
from app.constants import RegistrationStatus, RoleCode
from app.core.security import get_password_hash
from app.db.session import get_db
from app.models import Employee, RegistrationRequest, Role, User
from app.schemas import RegistrationRequestCreate, RegistrationRequestRead, RegistrationRequestReview
from app.services.audit import log_action


router = APIRouter()


@router.get("", response_model=list[RegistrationRequestRead])
def list_registration_requests(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.HR, RoleCode.ADMIN)),
) -> list[RegistrationRequest]:
    query = select(RegistrationRequest).order_by(desc(RegistrationRequest.created_at))
    if current_user.role.name == RoleCode.HR:
        query = query.where(RegistrationRequest.created_by == current_user.id)
    return db.scalars(query).all()


@router.post("", response_model=RegistrationRequestRead, status_code=status.HTTP_201_CREATED)
def create_registration_request(
    payload: RegistrationRequestCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.HR)),
) -> RegistrationRequest:
    request = RegistrationRequest(
        **payload.model_dump(),
        status=RegistrationStatus.NEW,
        created_by=current_user.id,
    )
    db.add(request)
    db.flush()
    log_action(db, current_user, "Создана заявка на регистрацию пользователя", "registration_request", request.id)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/review", response_model=RegistrationRequestRead)
def review_registration_request(
    request_id: int,
    payload: RegistrationRequestReview,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.ADMIN)),
) -> RegistrationRequest:
    request = db.get(RegistrationRequest, request_id)
    if request is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Заявка не найдена")
    if request.status != RegistrationStatus.NEW:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Заявка уже рассмотрена")

    request.reviewed_by = current_user.id
    request.reviewed_at = datetime.now(timezone.utc)
    request.comment = payload.comment

    if payload.decision == "reject":
        request.status = RegistrationStatus.REJECTED
        log_action(db, current_user, "Отклонена заявка на регистрацию пользователя", "registration_request", request.id)
        db.commit()
        db.refresh(request)
        return request

    role_name = payload.role_name or request.requested_role
    role = db.scalar(select(Role).where(Role.name == role_name))
    if role is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Роль не найдена")

    existing_user = db.scalar(select(User).where(User.email == request.email))
    if existing_user:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Пользователь с таким email уже существует")

    employee = Employee(
        last_name=request.last_name,
        first_name=request.first_name,
        middle_name=request.middle_name,
        position=request.position,
        department=request.department,
        personnel_number=payload.personnel_number,
        email=request.email,
        phone=request.phone,
    )
    db.add(employee)
    db.flush()

    user = User(
        email=request.email,
        password_hash=get_password_hash(payload.password or "ChangeMe123"),
        role_id=role.id,
        employee_id=employee.id,
        is_active=True,
    )
    db.add(user)
    request.status = RegistrationStatus.APPROVED
    db.flush()
    log_action(db, current_user, "Одобрена заявка на регистрацию пользователя", "registration_request", request.id)
    log_action(db, current_user, "Создан пользователь по заявке на регистрацию", "user", user.id)
    db.commit()
    db.refresh(request)
    return request

