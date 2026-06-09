"""
Catalog HTTP surface. JSON keys are camelCase to match the iOS Codable types.

    POST /shoes                  -> register a pair, returns {shoe, certificate}
    GET  /shoes?search=&brand=   -> list registered pairs (newest first)
    GET  /shoes/{id}             -> one pair
    GET  /shoes/{id}/certificate -> the pair's authenticity certificate
    GET  /stats                  -> totals + per-shop contribution tiers
"""

from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlmodel import Session, select

from ..certificates import issue_certificate
from ..db import get_session
from ..models import (
    Certificate,
    ContributorStat,
    RegisteredShoe,
    Shoe,
    ShoeCreate,
    ShoeRead,
    CertificateRead,
    StatsRead,
    tier_for,
    to_cert_read,
    to_shoe_read,
)

router = APIRouter(tags=["catalog"])


@router.post("/shoes", response_model=RegisteredShoe, status_code=201)
def create_shoe(payload: ShoeCreate, session: Session = Depends(get_session)) -> RegisteredShoe:
    shoe = Shoe(
        brand=payload.brand,
        model=payload.model,
        colorway=payload.colorway,
        style_code=payload.styleCode,
        size_us=payload.sizeUS,
        release_year=payload.releaseYear,
        condition=payload.condition,
        declared_value_cents=payload.declaredValueCents,
        box_included=payload.boxIncluded,
        accessories=payload.accessories,
        notes=payload.notes,
        weight_grams=payload.weightGrams,
        spectral_bands=payload.spectralBands,
        registrant_name=payload.registrantName,
        shop_name=payload.shopName,
        photo_count=payload.photoCount,
        thumbnail_b64=payload.thumbnailB64,
        verified=True,
    )
    session.add(shoe)
    session.commit()
    session.refresh(shoe)

    cert = issue_certificate(shoe)
    session.add(cert)
    session.commit()
    session.refresh(cert)

    return RegisteredShoe(shoe=to_shoe_read(shoe), certificate=to_cert_read(cert))


@router.get("/shoes", response_model=list[ShoeRead])
def list_shoes(
    search: Optional[str] = Query(None),
    brand: Optional[str] = Query(None),
    session: Session = Depends(get_session),
) -> list[ShoeRead]:
    rows = session.exec(select(Shoe).order_by(Shoe.created_at.desc())).all()

    def matches(s: Shoe) -> bool:
        if brand and s.brand.lower() != brand.lower():
            return False
        if search:
            q = search.lower()
            haystack = " ".join([
                s.brand, s.model, s.colorway or "", s.style_code or "",
            ]).lower()
            if q not in haystack:
                return False
        return True

    return [to_shoe_read(s) for s in rows if matches(s)]


@router.get("/shoes/{shoe_id}", response_model=ShoeRead)
def get_shoe(shoe_id: str, session: Session = Depends(get_session)) -> ShoeRead:
    shoe = session.get(Shoe, shoe_id)
    if not shoe:
        raise HTTPException(status_code=404, detail="unknown shoe id")
    return to_shoe_read(shoe)


@router.get("/shoes/{shoe_id}/certificate", response_model=CertificateRead)
def get_certificate(shoe_id: str, session: Session = Depends(get_session)) -> CertificateRead:
    cert = session.exec(
        select(Certificate).where(Certificate.shoe_id == shoe_id)
    ).first()
    if not cert:
        raise HTTPException(status_code=404, detail="no certificate for that shoe")
    return to_cert_read(cert)


@router.get("/stats", response_model=StatsRead)
def stats(session: Session = Depends(get_session)) -> StatsRead:
    rows = session.exec(select(Shoe)).all()
    by_brand: dict[str, int] = {}
    by_contrib: dict[str, int] = {}
    for s in rows:
        by_brand[s.brand] = by_brand.get(s.brand, 0) + 1
        by_contrib[s.registrant_name] = by_contrib.get(s.registrant_name, 0) + 1

    contributors = [
        ContributorStat(name=name, count=count, tier=tier_for(count))
        for name, count in sorted(by_contrib.items(), key=lambda kv: -kv[1])
    ]
    return StatsRead(totalShoes=len(rows), byBrand=by_brand, contributors=contributors)
