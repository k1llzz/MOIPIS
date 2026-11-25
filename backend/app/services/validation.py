from __future__ import annotations

import re
from datetime import date
from pathlib import Path
from typing import Any

from app.constants import DEFAULT_DOCUMENT_TYPES
from app.models import DocumentRequest, DocumentType


MAX_FILE_SIZE = 10 * 1024 * 1024
ALLOWED_FILE_EXTENSIONS = {".pdf", ".doc", ".docx", ".jpg", ".jpeg", ".png"}
PHONE_RE = re.compile(r"^\+?[0-9\s()\-]{7,20}$")
NAME_RE = re.compile(r"^[A-Za-zА-Яа-яЁё\s\-]+$")


class ValidationError(Exception):
    def __init__(self, errors: dict[str, str]) -> None:
        self.errors = errors
        super().__init__("Ошибка проверки данных")


def strip_text(value: Any) -> str:
    return "" if value is None else str(value).strip()


def parse_date(value: Any) -> date | None:
    try:
        return date.fromisoformat(strip_text(value))
    except ValueError:
        return None


def document_definition(document_type: DocumentType) -> dict[str, Any]:
    return next((item for item in DEFAULT_DOCUMENT_TYPES if item["code"] == document_type.code), {})


def fields_from_request(request: DocumentRequest) -> dict[str, str]:
    return {item.field_name: item.field_value or "" for item in request.fields}


def validate_person_name(value: str, field_name: str, errors: dict[str, str]) -> None:
    if not strip_text(value):
        errors[field_name] = "Поле обязательно"
    elif not NAME_RE.fullmatch(strip_text(value)):
        errors[field_name] = "Допустимы только буквы, пробелы и дефисы"


def validate_phone(value: str | None, field_name: str, errors: dict[str, str]) -> None:
    if value and not PHONE_RE.fullmatch(strip_text(value)):
        errors[field_name] = "Введите корректный телефон"


def validate_file_name_and_size(file_name: str, size: int | None) -> dict[str, str]:
    errors: dict[str, str] = {}
    extension = Path(file_name).suffix.lower()
    if extension not in ALLOWED_FILE_EXTENSIONS:
        errors["attached_file"] = "Разрешены только PDF, DOC, DOCX, JPG, JPEG, PNG"
    if size is not None and size > MAX_FILE_SIZE:
        errors["attached_file"] = "Размер файла не должен превышать 10 МБ"
    return errors


def validate_request_fields(
    document_type: DocumentType,
    fields: dict[str, Any],
    *,
    has_required_file: bool = True,
) -> None:
    definition = document_definition(document_type)
    code = document_type.code
    errors: dict[str, str] = {}

    for field in definition.get("fields", []):
        name = field["name"]
        if field.get("required") and not strip_text(fields.get(name)):
            errors[name] = "Поле обязательно"

    def require_text(name: str) -> None:
        if not strip_text(fields.get(name)):
            errors[name] = "Поле обязательно"

    def require_date(name: str) -> date | None:
        require_text(name)
        if name in errors:
            return None
        parsed = parse_date(fields.get(name))
        if parsed is None:
            errors[name] = "Введите корректную дату"
        return parsed

    def require_positive_number(name: str) -> None:
        require_text(name)
        if name in errors:
            return
        try:
            if float(strip_text(fields.get(name))) <= 0:
                errors[name] = "Значение должно быть положительным"
        except ValueError:
            errors[name] = "Введите число"

    if code in {"scheduled_vacation", "unscheduled_vacation", "unpaid_vacation"}:
        start = require_date("start_date")
        end = require_date("end_date")
        require_positive_number("days_count")
        if "days_count" not in errors and float(strip_text(fields.get("days_count"))) > 365:
            errors["days_count"] = "Не более 365 календарных дней"
        if start and end and end < start:
            errors["end_date"] = "Дата окончания не может быть раньше даты начала"

    if code == "sick_leave":
        start = require_date("sick_start_date")
        end = require_date("sick_end_date")
        if start and end and end < start:
            errors["sick_end_date"] = "Дата окончания не может быть раньше даты начала"
        if not has_required_file:
            errors["attached_file"] = "Для документа о нетрудоспособности требуется файл"

    if code == "dismissal":
        require_date("dismissal_date")

    if code == "transfer":
        current_position = strip_text(fields.get("current_position"))
        current_department = strip_text(fields.get("current_department"))
        new_position = strip_text(fields.get("new_position"))
        new_department = strip_text(fields.get("new_department"))
        require_date("transfer_date")
        if new_position and new_department and current_position == new_position and current_department == new_department:
            errors["new_position"] = "Новая должность или подразделение должны отличаться от текущих"

    if code == "personal_data_change":
        old_value = strip_text(fields.get("old_value"))
        new_value = strip_text(fields.get("new_value"))
        if old_value and new_value and old_value == new_value:
            errors["new_value"] = "Новое значение должно отличаться от прежнего"

    if code == "order":
        require_date("order_date")

    if errors:
        raise ValidationError(errors)


def validate_request_for_download(request: DocumentRequest) -> None:
    validate_request_fields(
        request.document_type,
        fields_from_request(request),
        has_required_file=bool(request.files),
    )
