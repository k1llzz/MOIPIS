"""Конструктор процессов: классификатор, шаблоны, экземпляры (только чтение + копирование шаблона)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.api.deps import require_roles
from app.constants import RoleCode
from app.db.session import get_db
from app.models import User
from app.schemas import TemplateCopy, TemplateDetailsRead, TypeProcessRead
from app.services.audit import log_action


router = APIRouter()

_TYPE_PROCESS_SQL = """
    SELECT t.id_type_pr, t.name, t.parent_id, dt.name AS class_name, t.base_process, t.proto_process,
           t.n, t.is_template = 1 AS is_template, t.descr,
           (SELECT count(*) FROM process p WHERE p.id_type_pr = t.id_type_pr) AS instances
    FROM type_process t
    LEFT JOIN document_types dt ON dt.id = t.id_class
"""


@router.get("/types", response_model=list[TypeProcessRead])
def list_type_processes(
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(RoleCode.ADMIN, RoleCode.HR)),
) -> list[dict]:
    """Классификатор процессов (узлы и шаблоны)."""
    rows = db.execute(text(_TYPE_PROCESS_SQL + " ORDER BY t.id_type_pr")).mappings()
    return [dict(row) for row in rows]


@router.get("/types/{type_id}", response_model=TemplateDetailsRead)
def get_type_process(
    type_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(RoleCode.ADMIN, RoleCode.HR)),
) -> dict:
    """Шаблон процесса: состояния, допустимые решения, доступ групп, таблица переходов."""
    process = db.execute(text(_TYPE_PROCESS_SQL + " WHERE t.id_type_pr = :id"), {"id": type_id}).mappings().first()
    if process is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Шаблон процесса не найден")
    states = db.execute(
        text(
            """
            SELECT s.id_state, ts.name, s.flag_beg = 1 AS flag_beg, s.flag_end = 1 AS flag_end,
                   coalesce((SELECT array_agg(td.name ORDER BY td.id_dec) FROM decision d
                             JOIN type_decision td ON td.id_dec = d.id_dec
                             WHERE d.id_type_pr = s.id_type_pr AND d.id_state = s.id_state), '{}') AS decisions,
                   coalesce((SELECT array_agg(g.name ORDER BY g.id_gr) FROM access_state a
                             JOIN gr_person g ON g.id_gr = a.id_gr
                             WHERE a.id_type_pr = s.id_type_pr AND a.id_state = s.id_state), '{}') AS groups
            FROM state s JOIN type_state ts ON ts.id_state = s.id_state
            WHERE s.id_type_pr = :id
            ORDER BY s.flag_beg DESC, s.flag_end, s.id_state
            """
        ),
        {"id": type_id},
    ).mappings()
    transitions = db.execute(text("SELECT * FROM read_transitions(:id)"), {"id": type_id}).mappings()
    roles = db.execute(
        text(
            """
            SELECT r.id_role, r.name, r.kind, dt.name AS class_name, c.name AS child_template,
                   s.name AS assign_state, d.name AS assign_decision, r.min_cnt, r.max_cnt
            FROM role_pr r
            LEFT JOIN document_types dt ON dt.id = r.id_class
            LEFT JOIN type_process c ON c.id_type_pr = r.child_type_pr
            LEFT JOIN type_state s ON s.id_state = r.assign_state
            LEFT JOIN type_decision d ON d.id_dec = r.assign_dec
            WHERE r.owner_type_pr = :id ORDER BY r.id_role
            """
        ),
        {"id": type_id},
    ).mappings()
    actions = db.execute(
        text(
            """
            SELECT s.name AS state_name, a.num_act, a.kind, r.name AS role_name, d.name AS decision
            FROM state_action a JOIN type_state s ON s.id_state = a.id_state
            LEFT JOIN role_pr r ON r.id_role = a.id_role LEFT JOIN type_decision d ON d.id_dec = a.id_dec
            WHERE a.id_type_pr = :id ORDER BY a.id_state, a.num_act
            """
        ),
        {"id": type_id},
    ).mappings()
    return {
        "process": dict(process),
        "states": [dict(row) for row in states],
        "transitions": [dict(row) for row in transitions],
        "roles": [dict(row) for row in roles],
        "actions": [dict(row) for row in actions],
    }


@router.post("/types/{type_id}/copy", response_model=TypeProcessRead, status_code=status.HTTP_201_CREATED)
def copy_type_process(
    type_id: int,
    payload: TemplateCopy,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.ADMIN)),
) -> dict:
    """Формирование нового шаблона по прототипу (copy_type_process)."""
    result = db.execute(
        text("SELECT o_res, o_id FROM copy_type_process(:src, :name, :cls)"),
        {"src": type_id, "name": payload.name.strip(), "cls": payload.class_code},
    ).one()
    if result.o_res == -1:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Шаблон-прототип не найден")
    if result.o_res == -2:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Шаблон с таким названием уже существует")
    log_action(db, current_user, f"Создан шаблон процесса «{payload.name.strip()}»", "type_process", result.o_id)
    db.commit()
    return dict(db.execute(text(_TYPE_PROCESS_SQL + " WHERE t.id_type_pr = :id"), {"id": result.o_id}).mappings().one())


@router.get("/instances")
def list_process_instances(
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(RoleCode.ADMIN, RoleCode.HR)),
) -> list[dict]:
    """Экземпляры процессов с текущим состоянием."""
    rows = db.execute(
        text(
            """
            SELECT p.id_process, p.id_prod AS request_id, t.name AS template_name, dt.name AS document_type,
                   ts.name AS current_state, c.num_pos AS positions, p.d_beg, p.d_end
            FROM process p
            JOIN type_process t ON t.id_type_pr = p.id_type_pr
            JOIN document_requests dr ON dr.id = p.id_prod
            JOIN document_types dt ON dt.id = dr.document_type_id
            CROSS JOIN LATERAL cur_position(p.id_process) c
            JOIN type_state ts ON ts.id_state = c.id_state
            ORDER BY p.id_process DESC
            """
        )
    ).mappings()
    return [dict(row) for row in rows]


@router.get("/events")
def list_process_events(
    db: Session = Depends(get_db),
    _: User = Depends(require_roles(RoleCode.ADMIN, RoleCode.HR)),
) -> list[dict]:
    """Журнал асинхронных событий взаимодействия процессов (последние 100)."""
    rows = db.execute(
        text(
            """
            SELECT e.id_event, e.kind, e.id_src, src.id_prod AS src_request, e.id_process, dst.id_prod AS dst_request,
                   d.name AS decision, e.d_create, e.d_done, e.o_res, e.o_msg
            FROM process_event e
            JOIN type_decision d ON d.id_dec = e.id_dec
            JOIN process dst ON dst.id_process = e.id_process
            LEFT JOIN process src ON src.id_process = e.id_src
            ORDER BY e.id_event DESC LIMIT 100
            """
        )
    ).mappings()
    return [dict(row) for row in rows]
