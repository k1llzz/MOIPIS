from __future__ import annotations

import re
from datetime import date
from pathlib import Path

from docx import Document
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.shared import Pt
from sqlalchemy.orm import Session

from app.constants import field_label
from app.core.config import settings
from app.models import DocumentRequest
from app.services.validation import fields_from_request, validate_request_for_download


ORGANIZATION_NAME = "ООО «ВЛК-Ойл»"
DIRECTOR_TITLE = "Генеральный директор"
DIRECTOR_NAME_DATIVE = "Орловой И.А."
DIRECTOR_NAME = "Орлова И.А."
CITY = "г. Санкт-Петербург"


def format_ru_date(value: str | date | None) -> str:
    if not value:
        return ""
    if isinstance(value, date):
        parsed = value
    else:
        try:
            parsed = date.fromisoformat(str(value))
        except ValueError:
            return str(value)
    return parsed.strftime("%d.%m.%Y")


def safe_filename(value: str) -> str:
    cleaned = re.sub(r"[\\/:*?\"<>|]+", "_", value)
    cleaned = re.sub(r"\s+", "_", cleaned.strip())
    return cleaned[:160] or "document"


def download_filename(request: DocumentRequest) -> str:
    last_name = request.employee.last_name.lower()
    if request.order:
        number = request.order.order_number.replace("/", "_")
        return f"prikaz_{safe_filename(last_name)}_{safe_filename(number)}.docx"
    return f"{safe_filename(request.document_type.name)}_{safe_filename(request.employee.full_name)}.docx"


def _field_map(request: DocumentRequest) -> dict[str, str]:
    employee = request.employee
    fields = fields_from_request(request)
    data = {
        **fields,
        "organization_name": ORGANIZATION_NAME,
        "director_title": DIRECTOR_TITLE,
        "director_name": DIRECTOR_NAME,
        "director_name_dative": DIRECTOR_NAME_DATIVE,
        "employee_full_name": employee.full_name,
        "position": employee.position,
        "current_position": fields.get("current_position") or employee.position,
        "current_department": fields.get("current_department") or employee.department,
        "department": employee.department,
        "document_date": format_ru_date(date.today()),
        "attached_file_name": request.files[0].file_name if request.files else "",
    }
    for key in (
        "start_date",
        "end_date",
        "sick_start_date",
        "sick_end_date",
        "dismissal_date",
        "transfer_date",
        "order_date",
    ):
        data[key] = format_ru_date(data.get(key))
    if request.order:
        data.update(
            {
                "order_number": request.order.order_number,
                "order_date": format_ru_date(request.order.order_date),
                "order_title": request.order.order_title or request.document_type.name,
                "order_basis": request.order.order_basis or "утвержденной кадровой заявки",
                "order_content": request.order.content,
                "responsible_person": request.order.responsible_person or "сотрудника кадрового отдела",
            }
        )
    return data


DOCUMENT_TEMPLATES = {
    "scheduled_vacation": [
        "Генеральному директору\nООО «ВЛК-Ойл»\nОрловой И.А.\n\nот {position}\n{employee_full_name}",
        "ЗАЯВЛЕНИЕ",
        "Прошу предоставить мне ежегодный оплачиваемый отпуск по графику отпусков\nс {start_date} по {end_date} продолжительностью\n{days_count} календарных дней.",
        "{document_date} г.                ____________ / {employee_full_name} /",
    ],
    "unscheduled_vacation": [
        "Генеральному директору\nООО «ВЛК-Ойл»\nОрловой И.А.\n\nот {position}\n{employee_full_name}",
        "ЗАЯВЛЕНИЕ",
        "Прошу предоставить мне ежегодный оплачиваемый отпуск вне графика отпусков\nс {start_date} по {end_date} продолжительностью\n{days_count} календарных дней.",
        "Основание предоставления отпуска вне графика:\n{reason}.",
        "{document_date} г.                ____________ / {employee_full_name} /",
    ],
    "unpaid_vacation": [
        "Генеральному директору\nООО «ВЛК-Ойл»\nОрловой И.А.\n\nот {position}\n{employee_full_name}",
        "ЗАЯВЛЕНИЕ",
        "Прошу предоставить мне отпуск без сохранения заработной платы\nс {start_date} по {end_date} продолжительностью\n{days_count} календарных дней.",
        "Причина предоставления отпуска:\n{reason}.",
        "{document_date} г.                ____________ / {employee_full_name} /",
    ],
    "sick_leave": [
        "Генеральному директору\nООО «ВЛК-Ойл»\nОрловой И.А.\n\nот {position}\n{employee_full_name}",
        "УВЕДОМЛЕНИЕ",
        "Уведомляю о временной нетрудоспособности в период\nс {sick_start_date} по {sick_end_date}.",
        "Подтверждающий документ прилагается.",
        "{document_date} г.                ____________ / {employee_full_name} /",
    ],
    "dismissal": [
        "Генеральному директору\nООО «ВЛК-Ойл»\nОрловой И.А.\n\nот {position}\n{employee_full_name}",
        "ЗАЯВЛЕНИЕ",
        "Прошу уволить меня с занимаемой должности по собственному желанию\n{dismissal_date} г.",
        "Причина увольнения:\n{reason}.",
        "{document_date} г.                ____________ / {employee_full_name} /",
    ],
    "transfer": [
        "Генеральному директору\nООО «ВЛК-Ойл»\nОрловой И.А.\n\nот {current_position}\n{employee_full_name}",
        "ЗАЯВЛЕНИЕ",
        "Прошу перевести меня с должности {current_position}\nв подразделении {current_department}\nна должность {new_position}\nв подразделение {new_department}\nс {transfer_date} г.",
        "{document_date} г.                ____________ / {employee_full_name} /",
    ],
    "personal_data_change": [
        "Генеральному директору\nООО «ВЛК-Ойл»\nОрловой И.А.\n\nот {position}\n{employee_full_name}",
        "ЗАЯВЛЕНИЕ",
        "Прошу внести изменения в мои персональные данные.",
        "Тип изменяемых данных: {data_type}.\nПрежнее значение: {old_value}.\nНовое значение: {new_value}.",
        "Основание изменения:\n{reason}.",
        "Подтверждающий документ прилагается при необходимости.",
        "{document_date} г.                ____________ / {employee_full_name} /",
    ],
}


ORDER_TEMPLATE = [
    "ООО «ВЛК-Ойл»",
    "ПРИКАЗ № {order_number}",
    "{order_date} г.                                      г. Санкт-Петербург",
    "О {order_title}",
    "На основании {order_basis}",
    "ПРИКАЗЫВАЮ:",
    "1. {order_content}.",
    "2. Ответственным за исполнение настоящего приказа назначить {responsible_person}.",
    "Основание: {order_basis}.",
    "Генеральный директор                         ____________ / Орлова И.А. /",
    "С приказом ознакомлен:                       ____________ / {employee_full_name} /",
]


def add_paragraph(document: Document, text: str, *, center: bool = False, bold: bool = False) -> None:
    paragraph = document.add_paragraph()
    paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER if center else WD_ALIGN_PARAGRAPH.LEFT
    for index, line in enumerate(text.split("\n")):
        if index:
            paragraph.add_run().add_break()
        run = paragraph.add_run(line)
        run.bold = bold
        run.font.size = Pt(12)


def generate_request_docx(db: Session, request: DocumentRequest) -> Path:
    validate_request_for_download(request)

    exports_dir = settings.storage_dir / "exports"
    exports_dir.mkdir(parents=True, exist_ok=True)
    path = exports_dir / f"request_{request.id}.docx"

    data = _field_map(request)
    lines = ORDER_TEMPLATE if request.document_type.code == "order" else DOCUMENT_TEMPLATES.get(request.document_type.code)
    if request.order and request.document_type.code != "order":
        lines = ORDER_TEMPLATE
    is_fallback_template = lines is None
    if lines is None:
        lines = [request.document_type.name, "{employee_full_name}", "{document_date} г."]

    document = Document()
    style = document.styles["Normal"]
    style.font.name = "Times New Roman"
    style.font.size = Pt(12)

    for line in lines:
        rendered = line.format(**data)
        is_title = rendered in {"ЗАЯВЛЕНИЕ", "УВЕДОМЛЕНИЕ", "ПРИКАЗЫВАЮ:"} or rendered.startswith("ПРИКАЗ №")
        add_paragraph(document, rendered, center=is_title, bold=is_title)

    if is_fallback_template and request.fields:
        for item in request.fields:
            add_paragraph(document, f"{field_label(item.field_name)}: {item.field_value or ''}")

    if request.document_type.code == "sick_leave" and data["attached_file_name"]:
        add_paragraph(document, f"Приложение: {data['attached_file_name']}")

    document.save(path)
    return path
