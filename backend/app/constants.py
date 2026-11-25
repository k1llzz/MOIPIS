from __future__ import annotations

from enum import StrEnum


class RoleCode(StrEnum):
    EMPLOYEE = "employee"
    HR = "hr"
    MANAGER = "manager"
    ADMIN = "admin"


ROLE_LABELS = {
    RoleCode.EMPLOYEE: "Сотрудник",
    RoleCode.HR: "Сотрудник кадрового отдела",
    RoleCode.MANAGER: "Руководитель",
    RoleCode.ADMIN: "Администратор",
}


FIELD_LABELS = {
    "start_date": "Дата начала",
    "end_date": "Дата окончания",
    "days_count": "Количество календарных дней",
    "vacation_type": "Вид отпуска",
    "reason": "Причина / Основание",
    "sick_start_date": "Дата начала нетрудоспособности",
    "sick_end_date": "Дата окончания нетрудоспособности",
    "attached_file_name": "Прикрепленный файл",
    "dismissal_date": "Дата увольнения",
    "current_position": "Текущая должность",
    "current_department": "Текущее подразделение",
    "new_position": "Новая должность",
    "new_department": "Новое подразделение",
    "transfer_date": "Дата перевода",
    "data_type": "Тип изменяемых данных",
    "old_value": "Прежнее значение",
    "new_value": "Новое значение",
    "order_number": "Номер приказа",
    "order_date": "Дата приказа",
    "order_title": "Заголовок приказа",
    "order_basis": "Основание приказа",
    "order_content": "Содержание приказа",
    "content": "Содержание приказа",
    "responsible_person": "Ответственное лицо",
}


def field_label(field_name: str) -> str:
    return FIELD_LABELS.get(field_name, field_name)


class RequestStatus(StrEnum):
    DRAFT = "Черновик"
    SUBMITTED = "Отправлена"
    HR_REVIEW = "На проверке у кадрового отдела"
    RETURNED = "Возвращена на доработку"
    MANAGER_REVIEW = "На утверждении у руководителя"
    APPROVED = "Утверждена"
    REJECTED = "Отклонена"
    COMPLETED = "Завершена"
    INCLUDED = "Включена в сводный приказ"
    FORMING = "Формирование состава"


class RegistrationStatus(StrEnum):
    NEW = "Новая"
    APPROVED = "Одобрена"
    REJECTED = "Отклонена"


DEFAULT_DOCUMENT_TYPES = [
    {
        "code": "scheduled_vacation",
        "name": "Заявление на отпуск по графику",
        "description": "Оформление ежегодного отпуска согласно утвержденному графику.",
        "requires_file": False,
        "fields": [
            {"name": "start_date", "label": "Дата начала отпуска", "type": "date", "required": True},
            {"name": "end_date", "label": "Дата окончания отпуска", "type": "date", "required": True},
            {"name": "days_count", "label": "Количество календарных дней", "type": "number", "required": True},
        ],
    },
    {
        "code": "unscheduled_vacation",
        "name": "Заявление на отпуск вне графика",
        "description": "Оформление отпуска вне утвержденного графика.",
        "requires_file": False,
        "fields": [
            {"name": "start_date", "label": "Дата начала отпуска", "type": "date", "required": True},
            {"name": "end_date", "label": "Дата окончания отпуска", "type": "date", "required": True},
            {"name": "days_count", "label": "Количество календарных дней", "type": "number", "required": True},
            {"name": "reason", "label": "Основание предоставления отпуска вне графика", "type": "textarea", "required": True},
        ],
    },
    {
        "code": "unpaid_vacation",
        "name": "Заявление на отпуск без сохранения заработной платы",
        "description": "Заявление на отпуск без сохранения заработной платы.",
        "requires_file": False,
        "fields": [
            {"name": "start_date", "label": "Дата начала отпуска", "type": "date", "required": True},
            {"name": "end_date", "label": "Дата окончания отпуска", "type": "date", "required": True},
            {"name": "days_count", "label": "Количество календарных дней", "type": "number", "required": True},
            {"name": "reason", "label": "Причина предоставления отпуска", "type": "textarea", "required": True},
        ],
    },
    {
        "code": "sick_leave",
        "name": "Документ, подтверждающий временную нетрудоспособность",
        "description": "Регистрация документа о временной нетрудоспособности.",
        "requires_file": True,
        "fields": [
            {"name": "sick_start_date", "label": "Дата начала нетрудоспособности", "type": "date", "required": True},
            {"name": "sick_end_date", "label": "Дата окончания нетрудоспособности", "type": "date", "required": True},
        ],
    },
    {
        "code": "dismissal",
        "name": "Заявление на увольнение",
        "description": "Заявление сотрудника на увольнение.",
        "requires_file": False,
        "fields": [
            {"name": "dismissal_date", "label": "Дата увольнения", "type": "date", "required": True},
            {"name": "reason", "label": "Причина увольнения", "type": "textarea", "required": True},
        ],
    },
    {
        "code": "transfer",
        "name": "Заявление на перевод",
        "description": "Заявление на перевод на другую должность или в другое подразделение.",
        "requires_file": False,
        "fields": [
            {"name": "current_position", "label": "Текущая должность", "type": "text", "required": True},
            {"name": "current_department", "label": "Текущее подразделение", "type": "text", "required": True},
            {"name": "new_position", "label": "Новая должность", "type": "text", "required": True},
            {"name": "new_department", "label": "Новое подразделение", "type": "text", "required": True},
            {"name": "transfer_date", "label": "Дата перевода", "type": "date", "required": True},
        ],
    },
    {
        "code": "personal_data_change",
        "name": "Заявление на изменение персональных данных",
        "description": "Изменение персональных данных сотрудника.",
        "requires_file": False,
        "fields": [
            {"name": "data_type", "label": "Тип изменяемых данных", "type": "text", "required": True},
            {"name": "old_value", "label": "Прежнее значение", "type": "text", "required": True},
            {"name": "new_value", "label": "Новое значение", "type": "text", "required": True},
            {"name": "reason", "label": "Основание изменения", "type": "textarea", "required": True},
        ],
    },
    {
        "code": "summary_order",
        "name": "Сводный приказ",
        "description": "Сводный приказ по нескольким кадровым заявкам (формирует кадровый отдел).",
        "requires_file": False,
        "fields": [
            {"name": "order_title", "label": "Заголовок сводного приказа", "type": "text", "required": True},
        ],
    },
    {
        "code": "order",
        "name": "Приказ",
        "description": "Итоговый приказ по кадровому решению.",
        "requires_file": False,
        "fields": [
            {"name": "order_number", "label": "Номер приказа", "type": "text", "required": True},
            {"name": "order_date", "label": "Дата приказа", "type": "date", "required": True},
            {"name": "order_title", "label": "Заголовок приказа", "type": "text", "required": True},
            {"name": "order_basis", "label": "Основание", "type": "textarea", "required": True},
            {"name": "order_content", "label": "Содержание кадрового решения", "type": "textarea", "required": True},
            {"name": "responsible_person", "label": "Ответственный за исполнение", "type": "text", "required": True},
        ],
    },
]
