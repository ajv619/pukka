"""
Authenticity Certificate issuance — the "insurance" half of the feature.

Every registered pair gets a certificate: a stable cert number, a coverage
statement up to the declared value, an expiry, and a verification hash over the
shoe's identifying fields so the certificate can't be silently re-pointed at a
different pair.
"""

from __future__ import annotations

import hashlib
from datetime import datetime, timedelta, timezone

from .models import Certificate, Shoe

COVERAGE_DAYS = 365


def _now() -> datetime:
    return datetime.now(timezone.utc).replace(microsecond=0)


def issue_certificate(shoe: Shoe) -> Certificate:
    issued = _now()
    expires = issued + timedelta(days=COVERAGE_DAYS)

    canonical = "|".join([
        shoe.id,
        shoe.brand,
        shoe.model,
        shoe.style_code or "",
        shoe.size_us or "",
        str(shoe.declared_value_cents),
    ])
    vhash = hashlib.sha256(canonical.encode("utf-8")).hexdigest()
    cert_number = "PUKKA-" + vhash[:8].upper()

    dollars = shoe.declared_value_cents / 100
    coverage = (
        f"This pair has been authenticated and registered with Pukka and is "
        f"covered by the Pukka Authenticity Guarantee up to its declared value "
        f"of ${dollars:,.0f} for one year from issuance. If a Pukka-verified "
        f"pair is later proven counterfeit, the holder may file a guarantee claim."
    )

    return Certificate(
        cert_number=cert_number,
        shoe_id=shoe.id,
        issued_at=issued,
        expires_at=expires,
        registrant=shoe.registrant_name,
        coverage_value_cents=shoe.declared_value_cents,
        coverage_statement=coverage,
        verification_hash=vhash,
        status="active",
    )
