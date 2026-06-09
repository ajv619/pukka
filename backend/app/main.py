"""
Pukka Catalog service.

The persistent "database of shoes" the iOS app registers pairs into. Separate
from the Pi capture server (pi/server) — that one is hardware-bound and runs on
the Pi; this one is a stateful backend that runs in Docker (see docker-compose.yml).

Run with Docker:   docker compose up --build
Run locally:       uvicorn app.main:app --reload   (uses a local SQLite file)
"""

from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .db import init_db
from .routers import shoes

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    yield


app = FastAPI(title="Pukka Catalog", version="0.1.0", lifespan=lifespan)

# Permissive CORS: the native iOS app doesn't need it, but the course also uses
# JS dashboards and curl, and an open catalog read surface is harmless here.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(shoes.router)


@app.get("/health")
def health():
    return {"ok": True, "service": "pukka-catalog", "version": app.version}
