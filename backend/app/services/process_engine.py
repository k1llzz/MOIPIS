"""Обертка над SQL-исполнителем процессов (sql/02_process_procedures.sql).

Статус заявки (document_requests.status) — производное значение: имя текущего
состояния экземпляра процесса. Все переходы выполняются только через
make_decision(), которая проверяет доступ, допустимость решения и сторожевые условия.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from fastapi import HTTPException, status
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.models import DocumentRequest, User


class DecisionCode:
    SUBMIT = "submit"
    TAKE = "take"
    RETURN = "return"
    MAKE_ORDER = "make_order"
    APPROVE = "approve"
    REJECT = "reject"
    COMPLETE = "complete"
    ACCEPT = "accept"
    INCLUDE = "include"
    SEND_TO_APPROVAL = "send_to_approval"
    VISA_OK = "visa_ok"
    VISA_NO = "visa_no"


MEMBER_ROLE = "Состав"


# Код ответа make_decision -> HTTP-статус
_RESULT_HTTP = {0: status.HTTP_409_CONFLICT, -1: status.HTTP_409_CONFLICT, -2: status.HTTP_403_FORBIDDEN,
                -3: status.HTTP_409_CONFLICT, -4: status.HTTP_409_CONFLICT}


@dataclass
class ProcessInfo:
    id_process: int
    id_type_pr: int
    template_name: str
    d_beg: Any
    d_end: Any


def get_process(db: Session, request: DocumentRequest) -> ProcessInfo | None:
    """Основной процесс заявки (подпроцессы-визы не учитываются)."""
    row = db.execute(
        text(
            "SELECT p.id_process, p.id_type_pr, t.name, p.d_beg, p.d_end "
            "FROM process p JOIN type_process t ON t.id_type_pr = p.id_type_pr "
            "WHERE p.id_process = main_process(:id)"
        ),
        {"id": request.id},
    ).first()
    return ProcessInfo(*row) if row else None


def start_process(db: Session, request: DocumentRequest, user: User) -> ProcessInfo:
    """Объявление нового процесса для заявки по шаблону ее класса (типа документа)."""
    type_pr = db.scalar(text("SELECT find_type_process(:cls)"), {"cls": request.document_type_id})
    if type_pr is None:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Не найден шаблон процесса для типа документа")
    result = db.execute(
        text("SELECT o_res, o_id_process, o_msg FROM ins_process(:tp, :prod, :per)"),
        {"tp": type_pr, "prod": request.id, "per": user.id},
    ).one()
    if result.o_res != 1:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=result.o_msg)
    _sync_status(db, request, result.o_id_process)
    process = get_process(db, request)
    assert process is not None
    return process


def require_process(db: Session, request: DocumentRequest) -> ProcessInfo:
    process = get_process(db, request)
    if process is None:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Для заявки не создан процесс")
    return process


def decide(db: Session, request: DocumentRequest, code: str, user: User, comment: str | None = None) -> str:
    """Принять решение в текущем состоянии процесса. Возвращает имя нового состояния."""
    process = require_process(db, request)
    id_dec = _decision_id(db, code)
    result = db.execute(
        text("SELECT o_res, o_state_name, o_msg FROM make_decision(:pr, :dec, :per, :comment)"),
        {"pr": process.id_process, "dec": id_dec, "per": user.id, "comment": comment},
    ).one()
    if result.o_res != 1:
        raise HTTPException(status_code=_RESULT_HTTP.get(result.o_res, status.HTTP_409_CONFLICT), detail=result.o_msg)
    request.status = result.o_state_name
    db.flush()
    dispatch_and_sync(db, [request.id])
    db.expire(request, ["status"])
    return result.o_state_name


def _decision_id(db: Session, code: str) -> int:
    id_dec = db.scalar(text("SELECT id_dec FROM type_decision WHERE code = :code"), {"code": code})
    if id_dec is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Решение не найдено")
    return id_dec


def dispatch_and_sync(db: Session, request_ids: list[int] | None = None) -> list[dict[str, Any]]:
    """Обработать очередь асинхронных событий и обновить статусы затронутых заявок.

    Каждое событие выполняется в подтранзакции на стороне БД: ошибка получателя
    фиксируется в process_event и не отменяет действие отправителя.
    """
    events = [dict(r) for r in db.execute(text("SELECT * FROM dispatch_events()")).mappings()]
    ids = set(request_ids or []) | {e["o_id_prod"] for e in events if e["o_id_prod"]}
    if ids:
        db.execute(
            text(
                "UPDATE document_requests dr SET status = ts.name, updated_at = now() "
                "FROM type_state ts "
                "WHERE dr.id = ANY(:ids) AND ts.id_state = "
                "(SELECT c.id_state FROM cur_position(main_process(dr.id)) c)"
            ),
            {"ids": list(ids)},
        )
    return events


def assign_member(db: Session, owner: DocumentRequest, member: DocumentRequest, user: User) -> None:
    """Событие «Назначение»: включить заявку в состав сводного приказа."""
    owner_process, member_process = require_process(db, owner), require_process(db, member)
    id_role = db.scalar(text("SELECT id_role FROM role_pr WHERE name = :n"), {"n": MEMBER_ROLE})
    result = db.execute(
        text("SELECT o_res, o_msg FROM assign_member(:owner, :role, :member, :per)"),
        {"owner": owner_process.id_process, "role": id_role, "member": member_process.id_process, "per": user.id},
    ).one()
    if result.o_res != 1:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=result.o_msg)
    dispatch_and_sync(db, [owner.id, member.id])


def read_links(db: Session, process: ProcessInfo) -> list[dict[str, Any]]:
    rows = db.execute(
        text(
            "SELECT l.*, dt.name AS document_type, dt.code AS document_code, "
            "concat_ws(' ', e.last_name, e.first_name, e.middle_name) AS employee "
            "FROM read_links(:pr) l "
            "JOIN document_requests dr ON dr.id = l.id_prod "
            "JOIN document_types dt ON dt.id = dr.document_type_id "
            "JOIN employees e ON e.id = dr.employee_id"
        ),
        {"pr": process.id_process},
    ).mappings()
    return [dict(row) for row in rows]


def subprocesses(db: Session, process: ProcessInfo, user: User) -> list[dict[str, Any]]:
    """Подпроцессы (порожденные оператором FORK) с решениями, доступными пользователю."""
    result = []
    for link in read_links(db, process):
        if link["direction"] != "member" or link["role_kind"] != "SUBPROCESS":
            continue
        decisions = db.execute(
            text("SELECT id_dec, code, name FROM available_decisions(:pr, :per)"),
            {"pr": link["id_process"], "per": user.id},
        ).mappings()
        trajectory = db.execute(text("SELECT * FROM read_trajectory(:pr)"), {"pr": link["id_process"]}).mappings()
        result.append(
            {
                **link,
                "active": link["d_unlink"] is None,
                "decisions": [dict(d) for d in decisions] if link["d_unlink"] is None else [],
                "trajectory": [dict(t) for t in trajectory],
            }
        )
    return result


def decide_subprocess(db: Session, request: DocumentRequest, id_process: int, code: str, user: User,
                      comment: str | None = None) -> str:
    process = require_process(db, request)
    is_child = db.scalar(
        text(
            "SELECT EXISTS (SELECT 1 FROM proc_link l JOIN role_pr r USING (id_role) "
            "WHERE l.id_owner = :owner AND l.id_member = :child AND r.kind = 'SUBPROCESS' AND l.d_unlink IS NULL)"
        ),
        {"owner": process.id_process, "child": id_process},
    )
    if not is_child:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Подпроцесс не найден")
    result = db.execute(
        text("SELECT o_res, o_state_name, o_msg FROM make_decision(:pr, :dec, :per, :comment)"),
        {"pr": id_process, "dec": _decision_id(db, code), "per": user.id, "comment": comment},
    ).one()
    if result.o_res != 1:
        raise HTTPException(status_code=_RESULT_HTTP.get(result.o_res, status.HTTP_409_CONFLICT), detail=result.o_msg)
    dispatch_and_sync(db, [request.id])
    db.expire(request, ["status"])
    return result.o_state_name


def read_events(db: Session, process: ProcessInfo) -> list[dict[str, Any]]:
    rows = db.execute(text("SELECT * FROM read_events(:pr)"), {"pr": process.id_process}).mappings()
    return [dict(row) for row in rows]


def requests_with_subprocess_access(db: Session, user: User) -> list[int]:
    """Заявки, у которых есть активный подпроцесс, доступный пользователю (например, виза руководителя)."""
    return list(
        db.scalars(
            text(
                "SELECT DISTINCT owner.id_prod FROM proc_link l "
                "JOIN role_pr r ON r.id_role = l.id_role AND r.kind = 'SUBPROCESS' "
                "JOIN process child ON child.id_process = l.id_member AND child.d_end IS NULL "
                "JOIN process owner ON owner.id_process = l.id_owner "
                "WHERE l.d_unlink IS NULL AND has_access(child.id_process, :per)"
            ),
            {"per": user.id},
        )
    )


def available_decisions(db: Session, request: DocumentRequest, user: User) -> list[dict[str, Any]]:
    process = get_process(db, request)
    if process is None:
        return []
    rows = db.execute(
        text("SELECT id_dec, code, name FROM available_decisions(:pr, :per)"),
        {"pr": process.id_process, "per": user.id},
    ).mappings()
    return [dict(row) for row in rows]


def read_trajectory(db: Session, process: ProcessInfo) -> list[dict[str, Any]]:
    rows = db.execute(text("SELECT * FROM read_trajectory(:pr)"), {"pr": process.id_process}).mappings()
    return [dict(row) for row in rows]


def _sync_status(db: Session, request: DocumentRequest, id_process: int) -> None:
    request.status = db.scalar(
        text("SELECT s.name FROM cur_position(:pr) c JOIN type_state s ON s.id_state = c.id_state"),
        {"pr": id_process},
    )
