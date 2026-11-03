from __future__ import annotations

from datetime import date, datetime
from typing import Literal
import re

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator

from app.constants import RegistrationStatus, RequestStatus


NAME_RE = re.compile(r"^[A-Za-zА-Яа-яЁё\s\-]+$")
PHONE_RE = re.compile(r"^\+?[0-9\s()\-]{7,20}$")


def not_blank(value: str | None, label: str = "Поле") -> str | None:
    if value is None:
        return value
    stripped = value.strip()
    if not stripped:
        raise ValueError(f"{label} не должно быть пустым")
    return stripped


def valid_name(value: str | None, label: str = "ФИО") -> str | None:
    stripped = not_blank(value, label)
    if stripped and not NAME_RE.fullmatch(stripped):
        raise ValueError(f"{label}: допустимы только буквы, пробелы и дефисы")
    return stripped


class RoleRead(BaseModel):
    id: int
    name: str
    label: str | None = None

    model_config = ConfigDict(from_attributes=True)


class EmployeeBase(BaseModel):
    last_name: str
    first_name: str
    middle_name: str | None = None
    position: str
    department: str
    personnel_number: str | None = None
    email: EmailStr
    phone: str | None = None

    @field_validator("last_name", "first_name", "middle_name")
    @classmethod
    def validate_name_parts(cls, value: str | None) -> str | None:
        return valid_name(value, "ФИО")

    @field_validator("position", "department")
    @classmethod
    def validate_required_text(cls, value: str) -> str:
        return not_blank(value, "Поле") or ""

    @field_validator("phone")
    @classmethod
    def validate_phone(cls, value: str | None) -> str | None:
        if value and not PHONE_RE.fullmatch(value.strip()):
            raise ValueError("Введите корректный телефон")
        return value.strip() if value else value


class EmployeeRead(EmployeeBase):
    id: int
    created_at: datetime
    full_name: str

    model_config = ConfigDict(from_attributes=True)


class UserRead(BaseModel):
    id: int
    email: EmailStr
    role: RoleRead
    employee: EmployeeRead | None = None
    is_active: bool
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class LoginRequest(BaseModel):
    email: EmailStr
    password: str


class Token(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: UserRead


class UserCreate(BaseModel):
    email: EmailStr
    password: str = Field(min_length=6)
    role_name: str
    employee: EmployeeBase | None = None
    employee_id: int | None = None
    is_active: bool = True


class UserUpdate(BaseModel):
    role_name: str | None = None
    is_active: bool | None = None


class RegistrationRequestCreate(BaseModel):
    last_name: str
    first_name: str
    middle_name: str | None = None
    position: str
    department: str
    email: EmailStr
    phone: str | None = None
    requested_role: str
    comment: str | None = None

    @field_validator("last_name", "first_name", "middle_name")
    @classmethod
    def validate_name_parts(cls, value: str | None) -> str | None:
        return valid_name(value, "ФИО")

    @field_validator("position", "department", "requested_role")
    @classmethod
    def validate_required_text(cls, value: str) -> str:
        return not_blank(value, "Поле") or ""

    @field_validator("phone")
    @classmethod
    def validate_phone(cls, value: str | None) -> str | None:
        if value and not PHONE_RE.fullmatch(value.strip()):
            raise ValueError("Введите корректный телефон")
        return value.strip() if value else value


class RegistrationRequestReview(BaseModel):
    decision: Literal["approve", "reject"]
    password: str | None = Field(default=None, min_length=6)
    role_name: str | None = None
    personnel_number: str | None = None
    comment: str | None = None


class RegistrationRequestRead(BaseModel):
    id: int
    last_name: str
    first_name: str
    middle_name: str | None = None
    position: str
    department: str
    email: EmailStr
    phone: str | None = None
    requested_role: str
    status: str
    created_by: int
    created_at: datetime
    reviewed_by: int | None = None
    reviewed_at: datetime | None = None
    comment: str | None = None

    model_config = ConfigDict(from_attributes=True)


class FieldDefinition(BaseModel):
    name: str
    label: str
    type: str
    required: bool = False


class DocumentTypeRead(BaseModel):
    id: int
    code: str
    name: str
    description: str | None = None
    requires_file: bool = False
    fields: list[FieldDefinition] = []

    model_config = ConfigDict(from_attributes=True)


class RequestFieldRead(BaseModel):
    id: int
    field_name: str
    field_value: str | None = None

    model_config = ConfigDict(from_attributes=True)


class AttachedFileRead(BaseModel):
    id: int
    request_id: int
    file_name: str
    file_path: str
    uploaded_by: int
    uploaded_at: datetime

    model_config = ConfigDict(from_attributes=True)


class OrderCreate(BaseModel):
    manager_id: int | None = None
    order_date: date | None = None
    order_title: str | None = None
    order_basis: str | None = None
    content: str | None = None
    responsible_person: str | None = None

    @field_validator("order_title", "order_basis", "content", "responsible_person")
    @classmethod
    def validate_optional_text(cls, value: str | None) -> str | None:
        return not_blank(value, "Поле") if value is not None else value


class OrderRead(BaseModel):
    id: int
    request_id: int
    order_number: str
    order_date: date
    order_title: str | None = None
    order_basis: str | None = None
    content: str
    responsible_person: str | None = None
    created_by: int
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class DocumentRequestCreate(BaseModel):
    document_type_id: int
    fields: dict[str, str | int | float | bool | None] = {}
    status: str = RequestStatus.DRAFT
    comment: str | None = None

    @field_validator("status")
    @classmethod
    def validate_initial_status(cls, value: str) -> str:
        allowed = {RequestStatus.DRAFT.value, RequestStatus.SUBMITTED.value}
        if value not in allowed:
            raise ValueError("Начальный статус должен быть «Черновик» или «Отправлена»")
        return value


class DocumentRequestUpdate(BaseModel):
    fields: dict[str, str | int | float | bool | None] | None = None
    comment: str | None = None


class HrDecision(BaseModel):
    action: Literal["take", "return", "send_to_manager", "complete"]
    comment: str | None = None
    manager_id: int | None = None


class ManagerDecision(BaseModel):
    action: Literal["approve", "reject"]
    comment: str | None = None


class DocumentRequestRead(BaseModel):
    id: int
    document_type: DocumentTypeRead
    employee: EmployeeRead
    status: str
    created_by: int
    assigned_to: int | None = None
    manager_id: int | None = None
    created_at: datetime
    updated_at: datetime
    comment: str | None = None
    fields: list[RequestFieldRead] = []
    files: list[AttachedFileRead] = []
    order: OrderRead | None = None

    model_config = ConfigDict(from_attributes=True)


class ActionLogRead(BaseModel):
    id: int
    user_id: int | None = None
    user_email: str | None = None
    user_role: str | None = None
    action: str
    entity_type: str
    entity_id: int | None = None
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class ActionLogList(BaseModel):
    items: list[ActionLogRead]
    total: int
    page: int
    page_size: int


class StatusCatalog(BaseModel):
    request_statuses: list[str]
    registration_statuses: list[str]
