from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.constants import DEFAULT_DOCUMENT_TYPES
from app.db.session import get_db
from app.models import DocumentType, User
from app.schemas import DocumentTypeRead


router = APIRouter()


def _definition_for_code(code: str) -> dict:
    return next((item for item in DEFAULT_DOCUMENT_TYPES if item["code"] == code), {})


@router.get("", response_model=list[DocumentTypeRead])
def list_document_types(
    db: Session = Depends(get_db),
    _: User = Depends(get_current_user),
) -> list[DocumentTypeRead]:
    rows = db.scalars(select(DocumentType).order_by(DocumentType.id)).all()
    result = []
    for row in rows:
        definition = _definition_for_code(row.code)
        result.append(
            DocumentTypeRead(
                id=row.id,
                code=row.code,
                name=row.name,
                description=row.description,
                requires_file=bool(definition.get("requires_file", False)),
                fields=definition.get("fields", []),
            )
        )
    return result

