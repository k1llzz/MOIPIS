from __future__ import annotations

from pathlib import Path

from sqlalchemy import select

from app.constants import DEFAULT_DOCUMENT_TYPES, ROLE_LABELS, RoleCode
from app.core.security import get_password_hash
from app.db.session import SessionLocal, engine
from app.models import DocumentType, Employee, Role, User


SQL_DIR = Path(__file__).resolve().parents[2] / "sql"
# 03 — шаблоны задания 3-1-1, 07 — взаимодействующие процессы задания 3-1-2
PROCESS_TEMPLATE_SCRIPTS = [SQL_DIR / "03_process_templates.sql", SQL_DIR / "07_interaction_templates.sql"]


DEMO_EMPLOYEES = [
    {
        "last_name": "Иванов",
        "first_name": "Сергей",
        "middle_name": "Петрович",
        "position": "Инженер по добыче",
        "department": "Производственный отдел",
        "personnel_number": "EMP-001",
        "email": "employee@vlk-oil.ru",
        "phone": "+7 495 000-10-01",
        "role": RoleCode.EMPLOYEE,
        "password": "employee123",
    },
    {
        "last_name": "Петрова",
        "first_name": "Анна",
        "middle_name": "Викторовна",
        "position": "Специалист по кадрам",
        "department": "Кадровый отдел",
        "personnel_number": "HR-001",
        "email": "hr@vlk-oil.ru",
        "phone": "+7 495 000-10-02",
        "role": RoleCode.HR,
        "password": "hr123",
    },
    {
        "last_name": "Смирнов",
        "first_name": "Алексей",
        "middle_name": "Игоревич",
        "position": "Руководитель подразделения",
        "department": "Производственный отдел",
        "personnel_number": "MNG-001",
        "email": "manager@vlk-oil.ru",
        "phone": "+7 495 000-10-03",
        "role": RoleCode.MANAGER,
        "password": "manager123",
    },
    {
        "last_name": "Орлова",
        "first_name": "Мария",
        "middle_name": "Николаевна",
        "position": "Администратор системы",
        "department": "ИТ-служба",
        "personnel_number": "ADM-001",
        "email": "admin@vlk-oil.ru",
        "phone": "+7 495 000-10-04",
        "role": RoleCode.ADMIN,
        "password": "admin123",
    },
]


def seed() -> None:
    db = SessionLocal()
    try:
        roles: dict[str, Role] = {}
        for role_code, label in ROLE_LABELS.items():
            role = db.scalar(select(Role).where(Role.name == role_code))
            if role is None:
                role = Role(name=role_code, label=label)
                db.add(role)
                db.flush()
            roles[str(role_code)] = role

        for definition in DEFAULT_DOCUMENT_TYPES:
            document_type = db.scalar(select(DocumentType).where(DocumentType.code == definition["code"]))
            if document_type is None:
                db.add(
                    DocumentType(
                        code=definition["code"],
                        name=definition["name"],
                        description=definition["description"],
                    )
                )

        for item in DEMO_EMPLOYEES:
            user = db.scalar(select(User).where(User.email == item["email"]))
            if user:
                continue
            employee = Employee(
                last_name=item["last_name"],
                first_name=item["first_name"],
                middle_name=item["middle_name"],
                position=item["position"],
                department=item["department"],
                personnel_number=item["personnel_number"],
                email=item["email"],
                phone=item["phone"],
            )
            db.add(employee)
            db.flush()
            db.add(
                User(
                    email=item["email"],
                    password_hash=get_password_hash(item["password"]),
                    role_id=roles[str(item["role"])].id,
                    employee_id=employee.id,
                    is_active=True,
                )
            )

        db.commit()
    finally:
        db.close()
    seed_process_templates()


def seed_process_templates() -> None:
    """Справочники, классификатор и шаблоны процессов (идемпотентно, только PostgreSQL)."""
    if engine.dialect.name != "postgresql":
        print("Каркас процессов требует PostgreSQL — шаблоны процессов не загружены.")
        return
    with engine.begin() as connection:
        for script in PROCESS_TEMPLATE_SCRIPTS:
            connection.connection.driver_connection.execute(script.read_text(encoding="utf-8"))


if __name__ == "__main__":
    seed()
    print("Seed data has been created.")

