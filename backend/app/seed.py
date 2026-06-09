"""
Seed the catalog with demo data. Idempotent — keyed on (brand, model, style_code)
so re-running won't duplicate rows.

    docker compose exec api python -m app.seed     # against the running stack
    python -m app.seed                             # local SQLite

Replace SEED_SHOES with the real demo pair once its data is provided.
"""

from __future__ import annotations

import logging

from sqlmodel import Session, select

from .certificates import issue_certificate
from .db import engine, init_db
from .models import Certificate, Shoe

log = logging.getLogger("pukka.catalog.seed")

# Placeholder demo data — swap for the real pair the team is demoing.
SEED_SHOES: list[dict] = [
    dict(
        brand="Nike",
        model="Air Jordan 1 Retro High OG",
        colorway="Chicago",
        style_code="DZ5485-612",
        size_us="10",
        release_year=2022,
        condition="vnds",
        declared_value_cents=38500,
        box_included=True,
        accessories="OG box, extra laces",
        notes="Seed demo pair — replace with the real registered shoe.",
        weight_grams=415.0,
        spectral_bands=[0.31, 0.42, 0.55, 0.61, 0.58, 0.49, 0.37, 0.29],
        registrant_name="FirekicksSD",
        shop_name="FirekicksSD",
        photo_count=3,
    ),
]


def run() -> None:
    init_db()
    with Session(engine) as session:
        for data in SEED_SHOES:
            existing = session.exec(
                select(Shoe).where(
                    Shoe.brand == data["brand"],
                    Shoe.model == data["model"],
                    Shoe.style_code == data.get("style_code"),
                )
            ).first()
            if existing:
                log.info("seed: %s %s already present, skipping", data["brand"], data["model"])
                continue

            shoe = Shoe(**data)
            session.add(shoe)
            session.commit()
            session.refresh(shoe)

            if not session.exec(
                select(Certificate).where(Certificate.shoe_id == shoe.id)
            ).first():
                session.add(issue_certificate(shoe))
                session.commit()
            log.info("seed: added %s %s", shoe.brand, shoe.model)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    run()
