# Pukka Catalog service

The persistent **database of shoes** — the reference registry resellers add
their authenticated pairs into. Each registered pair gets an **Authenticity
Certificate** (the insurance) and counts toward the shop's contribution tier
(the incentive). The iOS app (`Pukka/Core/CatalogClient.swift`) talks to this.

This is **separate** from `pi/server` (the on-device capture server). This one is
stateful and runs in Docker; the Pi server is hardware-bound and runs on the Pi.

## Run it

```bash
cd Pukka/backend
docker compose up --build      # API on http://localhost:8000, Postgres alongside
```

Data persists in the `pukka_pgdata` volume across `docker compose down` / `up`.
Use `docker compose down -v` to wipe it.

Seed demo data (optional):

```bash
docker compose exec api python -m app.seed
```

## Smoke test

```bash
curl http://localhost:8000/health

# Register a pair (returns the shoe + its certificate)
curl -s -X POST http://localhost:8000/shoes \
  -H 'Content-Type: application/json' \
  -d '{"brand":"Nike","model":"Air Jordan 1 Retro High OG","colorway":"Chicago",
       "styleCode":"DZ5485-612","sizeUS":"10","releaseYear":2022,"condition":"vnds",
       "declaredValueCents":38500,"boxIncluded":true,"weightGrams":415.0,
       "spectralBands":[0.31,0.42,0.55,0.61,0.58,0.49,0.37,0.29],
       "registrantName":"FirekicksSD","photoCount":3}'

curl http://localhost:8000/shoes
curl http://localhost:8000/stats
```

## JSON contract (keys match `Pukka/Core/CatalogModels.swift`)

`POST /shoes` → `201`
```json
{
  "shoe": { "id": "...", "createdAt": "...", "brand": "Nike", "model": "...",
            "styleCode": "DZ5485-612", "declaredValueCents": 38500,
            "weightGrams": 415.0, "spectralBands": [ ... ], "verified": true, ... },
  "certificate": { "certNumber": "PUKKA-1A2B3C4D", "shoeId": "...",
                   "issuedAt": "...", "expiresAt": "...",
                   "coverageValueCents": 38500, "coverageStatement": "...",
                   "verificationHash": "...", "status": "active" }
}
```

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/health` | liveness |
| `POST` | `/shoes` | register a pair, issue certificate |
| `GET` | `/shoes?search=&brand=` | list (newest first) |
| `GET` | `/shoes/{id}` | one pair |
| `GET` | `/shoes/{id}/certificate` | the pair's certificate |
| `GET` | `/stats` | totals + per-shop contribution tiers |

## Run without Docker (dev)

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload     # falls back to a local SQLite file
```
