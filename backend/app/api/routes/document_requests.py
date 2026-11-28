from __future__ import annotations

import shutil
import uuid
from datetime import date
from pathlib import Path

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from fastapi.responses import FileResponse
from sqlalchemy import desc, or_, select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, require_roles
from app.constants import RequestStatus, RoleCode
from app.core.config import settings
from app.db.session import get_db
from app.models import AttachedFile, DocumentRequest, DocumentType, Order, RequestField, Role, User
from app.schemas import (
    DecisionCreate,
    DocumentRequestCreate,
    MemberAssign,
    DocumentRequestRead,
    DocumentRequestUpdate,
    HrDecision,
    ManagerDecision,
    OrderCreate,
    OrderRead,
    ProcessStateRead,
)
from app.services import process_engine
from app.services.audit import log_action
from app.services.documents import download_filename, generate_request_docx
from app.services.process_engine import DecisionCode
from app.services.validation import ValidationError, fields_from_request, validate_file_name_and_size, validate_request_fields


router = APIRouter()

SUMMARY_ORDER = "summary_order"


def _stringify_fields(fields: dict[str, str | int | float | bool | None]) -> list[RequestField]:
    return [RequestField(field_name=name, field_value="" if value is None else str(value)) for name, value in fields.items()]


def _can_view_request(user: User, request: DocumentRequest, db: Session | None = None) -> bool:
    if user.role.name in {RoleCode.ADMIN, RoleCode.HR}:
        return True
    if user.role.name == RoleCode.EMPLOYEE and user.employee_id == request.employee_id:
        return True
    if user.role.name == RoleCode.MANAGER and (request.employee_id == user.employee_id or request.manager_id == user.id):
        return True
    # руководитель видит заявку, по которой ему доступен подпроцесс (виза)
    if user.role.name == RoleCode.MANAGER and db is not None:
        return request.id in process_engine.requests_with_subprocess_access(db, user)
    return False


def _is_summary(request: DocumentRequest) -> bool:
    return request.document_type.code == SUMMARY_ORDER


def _get_visible_request(db: Session, request_id: int, current_user: User) -> DocumentRequest:
    request = db.get(DocumentRequest, request_id)
    if request is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Заявка не найдена")
    if not _can_view_request(current_user, request, db):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Недостаточно прав")
    return request


def _raise_validation_error(error: ValidationError) -> None:
    raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail=error.errors)


def _is_own_request(user: User, request: DocumentRequest) -> bool:
    return user.employee_id is not None and user.employee_id == request.employee_id


def _next_order_number(db: Session, year: int) -> str:
    suffix = f"/{year}"
    existing = db.scalars(select(Order.order_number).where(Order.order_number.like(f"%{suffix}"))).all()
    max_number = 0
    for value in existing:
        prefix = value.split("/", 1)[0]
        if prefix.isdigit():
            max_number = max(max_number, int(prefix))
    next_number = max_number + 1
    while True:
        candidate = f"{next_number:04d}/{year}"
        if db.scalar(select(Order.id).where(Order.order_number == candidate)) is None:
            return candidate
        next_number += 1


def _default_manager(db: Session, request: DocumentRequest) -> User | None:
    return db.scalar(
        select(User)
        .join(Role)
        .where(Role.name == RoleCode.MANAGER, User.is_active.is_(True), User.employee_id != request.employee_id)
        .order_by(User.id)
    )


def _get_target_manager(db: Session, request: DocumentRequest, manager_id: int | None) -> User:
    manager = db.get(User, manager_id) if manager_id else _default_manager(db, request)
    if manager is None or manager.role.name != RoleCode.MANAGER:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Руководитель не найден")
    if manager.employee_id == request.employee_id:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Нельзя направить приказ сотруднику на самоутверждение")
    return manager


def _default_order_values(request: DocumentRequest, current_user: User) -> dict[str, str]:
    fields = fields_from_request(request)
    employee = request.employee
    doc_name = request.document_type.name.lower()
    title_by_code = {
        "scheduled_vacation": "предоставлении отпуска по графику",
        "unscheduled_vacation": "предоставлении отпуска вне графика",
        "unpaid_vacation": "предоставлении отпуска без сохранения заработной платы",
        "sick_leave": "учете временной нетрудоспособности",
        "dismissal": "увольнении сотрудника",
        "transfer": "переводе сотрудника",
        "personal_data_change": "изменении персональных данных",
        "order": "кадровом решении",
    }
    title = title_by_code.get(request.document_type.code, doc_name)
    basis = fields.get("reason") or fields.get("order_basis") or f"кадровой заявки №{request.id} от {request.created_at:%d.%m.%Y}"
    responsible = current_user.employee.full_name if current_user.employee else "сотрудника кадрового отдела"

    if request.document_type.code in {"scheduled_vacation", "unscheduled_vacation", "unpaid_vacation"}:
        content = (
            f"Предоставить {employee.full_name}, {employee.position}, отпуск "
            f"с {fields.get('start_date')} по {fields.get('end_date')} "
            f"продолжительностью {fields.get('days_count')} календарных дней"
        )
    elif request.document_type.code == "sick_leave":
        content = f"Принять к учету временную нетрудоспособность {employee.full_name} за период с {fields.get('sick_start_date')} по {fields.get('sick_end_date')}"
    elif request.document_type.code == "dismissal":
        content = f"Уволить {employee.full_name}, {employee.position}, {fields.get('dismissal_date')} по собственному желанию"
    elif request.document_type.code == "transfer":
        content = (
            f"Перевести {employee.full_name} с должности {fields.get('current_position') or employee.position} "
            f"в подразделении {fields.get('current_department') or employee.department} "
            f"на должность {fields.get('new_position')} в подразделение {fields.get('new_department')} "
            f"с {fields.get('transfer_date')}"
        )
    elif request.document_type.code == "personal_data_change":
        content = f"Внести изменение персональных данных {employee.full_name}: {fields.get('data_type')} с «{fields.get('old_value')}» на «{fields.get('new_value')}»"
    else:
        content = fields.get("order_content") or f"Оформить кадровое решение по заявке №{request.id}"

    return {"order_title": title, "order_basis": basis, "content": content, "responsible_person": responsible}


@router.get("", response_model=list[DocumentRequestRead])
def list_document_requests(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> list[DocumentRequest]:
    query = select(DocumentRequest).order_by(desc(DocumentRequest.updated_at), desc(DocumentRequest.created_at))

    if current_user.role.name == RoleCode.EMPLOYEE:
        query = query.where(DocumentRequest.employee_id == current_user.employee_id)
    elif current_user.role.name == RoleCode.MANAGER:
        visa_ids = process_engine.requests_with_subprocess_access(db, current_user)
        query = query.where(
            or_(
                DocumentRequest.employee_id == current_user.employee_id,
                DocumentRequest.manager_id == current_user.id,
                DocumentRequest.id.in_(visa_ids),
            )
        )

    return db.scalars(query).unique().all()


@router.get("/my", response_model=list[DocumentRequestRead])
def list_my_document_requests(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> list[DocumentRequest]:
    if current_user.employee_id is None:
        return []
    query = (
        select(DocumentRequest)
        .where(DocumentRequest.employee_id == current_user.employee_id)
        .order_by(desc(DocumentRequest.updated_at), desc(DocumentRequest.created_at))
    )
    return db.scalars(query).unique().all()


@router.post("", response_model=DocumentRequestRead, status_code=status.HTTP_201_CREATED)
def create_document_request(
    payload: DocumentRequestCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.EMPLOYEE, RoleCode.HR, RoleCode.MANAGER, RoleCode.ADMIN)),
) -> DocumentRequest:
    if current_user.employee_id is None:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="К учетной записи не привязан сотрудник")
    document_type = db.get(DocumentType, payload.document_type_id)
    if document_type is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Тип документа не найден")
    if document_type.code == SUMMARY_ORDER and current_user.role.name not in {RoleCode.HR, RoleCode.ADMIN}:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Сводный приказ формирует кадровый отдел")
    try:
        validate_request_fields(document_type, payload.fields, has_required_file=document_type.code != "sick_leave")
    except ValidationError as exc:
        if document_type.code == "sick_leave" and payload.status == RequestStatus.DRAFT:
            errors = {key: value for key, value in exc.errors.items() if key != "attached_file"}
            if errors:
                _raise_validation_error(ValidationError(errors))
        else:
            _raise_validation_error(exc)

    request = DocumentRequest(
        document_type_id=payload.document_type_id,
        employee_id=current_user.employee_id,
        status=RequestStatus.DRAFT,
        created_by=current_user.id,
        comment=payload.comment,
        fields=_stringify_fields(payload.fields),
    )
    db.add(request)
    db.flush()
    process = process_engine.start_process(db, request, current_user)
    log_action(db, current_user, f"Создана кадровая заявка, процесс «{process.template_name}»", "document_request", request.id)
    if payload.status == RequestStatus.SUBMITTED and document_type.code != SUMMARY_ORDER:
        process_engine.decide(db, request, DecisionCode.SUBMIT, current_user)
        log_action(db, current_user, "Форма отправлена в кадровый отдел", "document_request", request.id)
    db.commit()
    db.refresh(request)
    return request


@router.get("/{request_id}", response_model=DocumentRequestRead)
def get_document_request(
    request_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> DocumentRequest:
    return _get_visible_request(db, request_id, current_user)


@router.patch("/{request_id}", response_model=DocumentRequestRead)
def update_document_request(
    request_id: int,
    payload: DocumentRequestUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> DocumentRequest:
    request = _get_visible_request(db, request_id, current_user)
    editable_statuses = {RequestStatus.DRAFT, RequestStatus.RETURNED}
    if current_user.employee_id != request.employee_id or request.status not in editable_statuses:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Заявку нельзя редактировать")

    if payload.fields is not None:
        try:
            validate_request_fields(request.document_type, payload.fields, has_required_file=bool(request.files))
        except ValidationError as exc:
            _raise_validation_error(exc)
        request.fields.clear()
        request.fields.extend(_stringify_fields(payload.fields))
    if payload.comment is not None:
        request.comment = payload.comment

    log_action(db, current_user, "Обновлена кадровая заявка", "document_request", request.id)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/submit", response_model=DocumentRequestRead)
def submit_document_request(
    request_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> DocumentRequest:
    request = _get_visible_request(db, request_id, current_user)
    if current_user.employee_id != request.employee_id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Отправить можно только свою заявку")
    try:
        validate_request_fields(request.document_type, fields_from_request(request), has_required_file=bool(request.files))
    except ValidationError as exc:
        _raise_validation_error(exc)

    process_engine.decide(db, request, DecisionCode.SUBMIT, current_user)
    log_action(db, current_user, "Кадровая заявка отправлена", "document_request", request.id)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/files", response_model=DocumentRequestRead)
def upload_file(
    request_id: int,
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> DocumentRequest:
    request = _get_visible_request(db, request_id, current_user)
    can_attach = current_user.employee_id == request.employee_id or current_user.role.name in {RoleCode.HR, RoleCode.ADMIN}
    if not can_attach:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Недостаточно прав")

    uploads_dir = settings.storage_dir / "uploads"
    uploads_dir.mkdir(parents=True, exist_ok=True)
    safe_name = Path(file.filename or "document").name
    size = file.size
    if size is None:
        position = file.file.tell()
        file.file.seek(0, 2)
        size = file.file.tell()
        file.file.seek(position)
    file_errors = validate_file_name_and_size(safe_name, size)
    if file_errors:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail=file_errors)
    stored_name = f"{request_id}_{uuid.uuid4().hex}_{safe_name}"
    destination = uploads_dir / stored_name
    with destination.open("wb") as buffer:
        shutil.copyfileobj(file.file, buffer)

    request.files.append(
        AttachedFile(
            file_name=safe_name,
            file_path=str(destination),
            uploaded_by=current_user.id,
        )
    )
    log_action(db, current_user, "Прикреплен файл к кадровой заявке", "document_request", request.id)
    db.commit()
    db.refresh(request)
    return request


_DECISION_LOG = {
    DecisionCode.TAKE: "Форма взята на проверку",
    DecisionCode.RETURN: "Форма возвращена на доработку",
    DecisionCode.APPROVE: "Приказ утвержден",
    DecisionCode.REJECT: "Приказ отклонен",
    DecisionCode.COMPLETE: "Кадровая заявка завершена",
    DecisionCode.ACCEPT: "Документ принят к учету",
    DecisionCode.SEND_TO_APPROVAL: "Сводный приказ направлен на утверждение",
}


def _apply_decision(
    db: Session,
    request: DocumentRequest,
    current_user: User,
    code: str,
    comment: str | None = None,
) -> None:
    """Прикладные правила поверх исполнителя процессов.

    Доступ к состоянию, допустимость решения и сторожевые условия проверяет
    make_decision() в БД; здесь — только правила, зависящие от конкретной заявки
    (автор, запрет самоутверждения, назначенный руководитель).
    """
    if code == DecisionCode.SUBMIT:
        if current_user.employee_id != request.employee_id:
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Отправить можно только свою заявку")
    elif code in {DecisionCode.TAKE, DecisionCode.RETURN, DecisionCode.COMPLETE, DecisionCode.ACCEPT}:
        # сводный приказ формирует и завершает его автор — кадровый отдел
        if _is_own_request(current_user, request) and not _is_summary(request):
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Нельзя проверять собственную кадровую заявку")
    elif code in {DecisionCode.APPROVE, DecisionCode.REJECT}:
        if request.manager_id != current_user.id and current_user.role.name != RoleCode.ADMIN:
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Недостаточно прав")
        if _is_own_request(current_user, request):
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Нельзя утверждать собственный приказ")
        if request.order is None and not _is_summary(request):
            raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Приказ еще не сформирован")
    elif code == DecisionCode.SEND_TO_APPROVAL:
        manager = _default_manager(db, request)
        if manager is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Руководитель не найден")
        request.manager_id = manager.id
    elif code == DecisionCode.MAKE_ORDER:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Приказ формируется через POST /order")

    process_engine.decide(db, request, code, current_user, comment)
    if code in {DecisionCode.TAKE, DecisionCode.RETURN}:
        request.assigned_to = current_user.id
    if comment is not None and code != DecisionCode.TAKE:
        request.comment = comment
    log_action(db, current_user, _DECISION_LOG.get(code, f"Принято решение «{code}»"), "document_request", request.id)


@router.get("/{request_id}/process", response_model=ProcessStateRead)
def get_request_process(
    request_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> dict:
    """Экземпляр процесса заявки: шаблон, доступные пользователю решения и траектория."""
    request = _get_visible_request(db, request_id, current_user)
    process = process_engine.get_process(db, request)
    if process is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Для заявки не создан процесс")
    return {
        "id_process": process.id_process,
        "id_type_pr": process.id_type_pr,
        "template_name": process.template_name,
        "d_beg": process.d_beg,
        "d_end": process.d_end,
        "current_state": request.status,
        "decisions": process_engine.available_decisions(db, request, current_user),
        "trajectory": process_engine.read_trajectory(db, process),
        "links": [link for link in process_engine.read_links(db, process) if link["role_kind"] == "MEMBER"],
        "subprocesses": process_engine.subprocesses(db, process, current_user),
        "events": process_engine.read_events(db, process),
    }


@router.post("/{request_id}/members", response_model=DocumentRequestRead)
def add_summary_member(
    request_id: int,
    payload: MemberAssign,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.HR, RoleCode.ADMIN)),
) -> DocumentRequest:
    """Событие «Назначение»: включить кадровую заявку в состав сводного приказа."""
    request = _get_visible_request(db, request_id, current_user)
    if not _is_summary(request):
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Состав есть только у сводного приказа")
    member = _get_visible_request(db, payload.member_id, current_user)
    if _is_own_request(current_user, member):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Нельзя включать в приказ собственную заявку")
    process_engine.assign_member(db, request, member, current_user)
    log_action(db, current_user, f"Заявка №{member.id} включена в сводный приказ", "document_request", request.id)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/subprocesses/{process_id}/decisions", response_model=DocumentRequestRead)
def make_subprocess_decision(
    request_id: int,
    process_id: int,
    payload: DecisionCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> DocumentRequest:
    """Решение в подпроцессе заявки (например, виза руководителя по переводу)."""
    request = _get_visible_request(db, request_id, current_user)
    if _is_own_request(current_user, request):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Нельзя визировать собственную заявку")
    state = process_engine.decide_subprocess(db, request, process_id, payload.code, current_user, payload.comment)
    log_action(db, current_user, f"Подпроцесс №{process_id}: «{state}»", "document_request", request.id)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/decisions", response_model=DocumentRequestRead)
def make_request_decision(
    request_id: int,
    payload: DecisionCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> DocumentRequest:
    """Универсальное исполнение: принять решение в текущем состоянии процесса."""
    request = _get_visible_request(db, request_id, current_user)
    if payload.code == DecisionCode.RETURN and not (payload.comment or "").strip():
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail={"comment": "Укажите причину возврата"})
    _apply_decision(db, request, current_user, payload.code, payload.comment)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/hr-decision", response_model=DocumentRequestRead)
def hr_decision(
    request_id: int,
    payload: HrDecision,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.HR, RoleCode.ADMIN)),
) -> DocumentRequest:
    request = _get_visible_request(db, request_id, current_user)
    if payload.action == "send_to_manager":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Приказ направляется руководителю при формировании")
    _apply_decision(db, request, current_user, payload.action, payload.comment)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/manager-decision", response_model=DocumentRequestRead)
def manager_decision(
    request_id: int,
    payload: ManagerDecision,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.MANAGER, RoleCode.ADMIN)),
) -> DocumentRequest:
    request = _get_visible_request(db, request_id, current_user)
    _apply_decision(db, request, current_user, payload.action, payload.comment)
    db.commit()
    db.refresh(request)
    return request


@router.post("/{request_id}/order", response_model=OrderRead, status_code=status.HTTP_201_CREATED)
def create_order(
    request_id: int,
    payload: OrderCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_roles(RoleCode.HR, RoleCode.ADMIN)),
) -> Order:
    request = _get_visible_request(db, request_id, current_user)
    if _is_own_request(current_user, request):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Нельзя формировать приказ по собственной заявке")
    if request.order:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Приказ по заявке уже создан")

    try:
        validate_request_fields(request.document_type, fields_from_request(request), has_required_file=bool(request.files))
    except ValidationError as exc:
        _raise_validation_error(exc)

    manager = _get_target_manager(db, request, payload.manager_id)
    # Переход «Сформировать приказ» выполняет исполнитель процессов: если шаблон не
    # допускает это решение в текущем состоянии, будет 409 и приказ не создастся.
    process_engine.decide(db, request, DecisionCode.MAKE_ORDER, current_user)

    defaults = _default_order_values(request, current_user)
    order_date = payload.order_date or date.today()
    order_number = _next_order_number(db, order_date.year)
    order = Order(
        request_id=request.id,
        order_number=order_number,
        order_date=order_date,
        order_title=payload.order_title or defaults["order_title"],
        order_basis=payload.order_basis or defaults["order_basis"],
        content=payload.content or defaults["content"],
        responsible_person=payload.responsible_person or defaults["responsible_person"],
        created_by=current_user.id,
    )
    request.assigned_to = current_user.id
    request.manager_id = manager.id
    db.add(order)
    db.flush()
    log_action(db, current_user, "Сформирован приказ", "order", order.id)
    log_action(db, current_user, "Приказ направлен руководителю", "document_request", request.id)
    db.commit()
    db.refresh(order)
    return order


@router.get("/{request_id}/export")
def export_document(
    request_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> FileResponse:
    request = _get_visible_request(db, request_id, current_user)
    try:
        path = generate_request_docx(db, request)
    except ValidationError as exc:
        _raise_validation_error(exc)
    log_action(db, current_user, "Скачан документ", "document_request", request.id, commit=True)
    return FileResponse(
        path,
        media_type="application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        filename=download_filename(request),
    )
