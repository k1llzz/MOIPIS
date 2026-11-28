from __future__ import annotations

from fastapi import APIRouter

from app.api.routes import auth, dictionaries, document_requests, document_types, logs, processes, registration_requests, users


api_router = APIRouter()
api_router.include_router(auth.router, prefix="/auth", tags=["auth"])
api_router.include_router(document_types.router, prefix="/document-types", tags=["document-types"])
api_router.include_router(document_requests.router, prefix="/document-requests", tags=["document-requests"])
api_router.include_router(registration_requests.router, prefix="/registration-requests", tags=["registration-requests"])
api_router.include_router(users.router, prefix="/users", tags=["users"])
api_router.include_router(logs.router, prefix="/action-logs", tags=["action-logs"])
api_router.include_router(dictionaries.router, prefix="/dictionaries", tags=["dictionaries"])

api_router.include_router(processes.router, prefix="/processes", tags=["processes"])
