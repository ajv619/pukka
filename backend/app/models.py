"""
Catalog data model.

Two tables: `Shoe` (a registered reference pair — the "database of shoes") and
`Certificate` (the per-pair authenticity guarantee, i.e. the insurance). The DB
columns are snake_case; the API speaks camelCase to match the iOS Codable types
(see Pukka/Core/CatalogModels.swift), so request/response schemas and small
`to_*_read` mappers bridge the two.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional
from uuid import uuid4

from sqlalchemy import Column, JSON
from sqlmodel import Field, SQLModel


def _now() -> datetime:
    # Drop microseconds so the ISO8601 string stays clean for the iOS decoder.
    return datetime.now(timezone.utc).replace(microsecond=0)


def tier_for(count: int) -> str:
    """Contribution tier from how many references a shop has registered."""
    if count >= 10:
        return "Gold"
    if count >= 5:
        return "Silver"
    return "Bronze"


# ---------- Tables ----------

class Shoe(SQLModel, table=True):
    id: str = Field(default_factory=lambda: str(uuid4()), primary_key=True)
    created_at: datetime = Field(default_factory=_now)

    # Identity
    brand: str
    model: str
    colorway: Optional[str] = None
    style_code: Optional[str] = None          # SKU — the key matching field
    size_us: Optional[str] = None
    release_year: Optional[int] = None

    # Condition / value (value drives insurance coverage)
    condition: str = "deadstock"
    declared_value_cents: int = 0
    box_included: bool = False
    accessories: Optional[str] = None
    notes: Optional[str] = None

    # Sensor fingerprint — what future scans authenticate against
    weight_grams: Optional[float] = None
    spectral_bands: Optional[list[float]] = Field(default=None, sa_column=Column(JSON, nullable=True))

    # Provenance
    registrant_name: str = "Unknown"
    shop_name: Optional[str] = None

    # Reference photos: count + one primary thumbnail (full images = later step)
    photo_count: int = 0
    thumbnail_b64: Optional[str] = None

    verified: bool = True


class Certificate(SQLModel, table=True):
    cert_number: str = Field(primary_key=True)
    shoe_id: str = Field(foreign_key="shoe.id", index=True)
    issued_at: datetime
    expires_at: datetime
    registrant: str
    coverage_value_cents: int
    coverage_statement: str
    verification_hash: str
    status: str = "active"


# ---------- API schemas (camelCase) ----------

class ShoeCreate(SQLModel):
    brand: str
    model: str
    colorway: Optional[str] = None
    styleCode: Optional[str] = None
    sizeUS: Optional[str] = None
    releaseYear: Optional[int] = None
    condition: str = "deadstock"
    declaredValueCents: int = 0
    boxIncluded: bool = False
    accessories: Optional[str] = None
    notes: Optional[str] = None
    weightGrams: Optional[float] = None
    spectralBands: Optional[list[float]] = None
    registrantName: str = "Unknown"
    shopName: Optional[str] = None
    photoCount: int = 0
    thumbnailB64: Optional[str] = None


class ShoeRead(SQLModel):
    id: str
    createdAt: datetime
    brand: str
    model: str
    colorway: Optional[str]
    styleCode: Optional[str]
    sizeUS: Optional[str]
    releaseYear: Optional[int]
    condition: str
    declaredValueCents: int
    boxIncluded: bool
    accessories: Optional[str]
    notes: Optional[str]
    weightGrams: Optional[float]
    spectralBands: Optional[list[float]]
    registrantName: str
    shopName: Optional[str]
    photoCount: int
    thumbnailB64: Optional[str]
    verified: bool


class CertificateRead(SQLModel):
    certNumber: str
    shoeId: str
    issuedAt: datetime
    expiresAt: datetime
    registrant: str
    coverageValueCents: int
    coverageStatement: str
    verificationHash: str
    status: str


class RegisteredShoe(SQLModel):
    shoe: ShoeRead
    certificate: CertificateRead


class ContributorStat(SQLModel):
    name: str
    count: int
    tier: str


class StatsRead(SQLModel):
    totalShoes: int
    byBrand: dict[str, int]
    contributors: list[ContributorStat]


# ---------- Mappers (snake_case row -> camelCase schema) ----------

def to_shoe_read(s: Shoe) -> ShoeRead:
    return ShoeRead(
        id=s.id,
        createdAt=s.created_at,
        brand=s.brand,
        model=s.model,
        colorway=s.colorway,
        styleCode=s.style_code,
        sizeUS=s.size_us,
        releaseYear=s.release_year,
        condition=s.condition,
        declaredValueCents=s.declared_value_cents,
        boxIncluded=s.box_included,
        accessories=s.accessories,
        notes=s.notes,
        weightGrams=s.weight_grams,
        spectralBands=s.spectral_bands,
        registrantName=s.registrant_name,
        shopName=s.shop_name,
        photoCount=s.photo_count,
        thumbnailB64=s.thumbnail_b64,
        verified=s.verified,
    )


def to_cert_read(c: Certificate) -> CertificateRead:
    return CertificateRead(
        certNumber=c.cert_number,
        shoeId=c.shoe_id,
        issuedAt=c.issued_at,
        expiresAt=c.expires_at,
        registrant=c.registrant,
        coverageValueCents=c.coverage_value_cents,
        coverageStatement=c.coverage_statement,
        verificationHash=c.verification_hash,
        status=c.status,
    )
