"""
Database engine + session wiring.

DATABASE_URL points at Postgres in Docker Compose
(postgresql+psycopg://...). If it's unset, we fall back to a local SQLite file
so the app can also be run with plain `uvicorn` during development.
"""

from __future__ import annotations

import logging
import os
import time

from sqlmodel import Session, SQLModel, create_engine

log = logging.getLogger("pukka.catalog")

DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./pukka_catalog.db")

connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, echo=False, connect_args=connect_args)


def init_db(retries: int = 10, delay: float = 1.5) -> None:
    """Create tables. Retries so the API can start before Postgres is fully
    ready to accept connections (compose healthcheck covers most of this, but
    the first connection can still lose a race on a cold start)."""
    # Importing models registers them on SQLModel.metadata before create_all.
    from . import models  # noqa: F401

    last_err: Exception | None = None
    for attempt in range(1, retries + 1):
        try:
            SQLModel.metadata.create_all(engine)
            log.info("database ready (%s)", engine.url.get_backend_name())
            return
        except Exception as e:  # pragma: no cover - startup race only
            last_err = e
            log.warning("db not ready (attempt %d/%d): %s", attempt, retries, e)
            time.sleep(delay)
    raise RuntimeError(f"could not initialise database: {last_err}")


def get_session():
    with Session(engine) as session:
        yield session
