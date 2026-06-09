# ⚠️ NOT the app-facing server. This is a minimal scratch endpoint for
# manually testing image uploads from the Pi/laptop during ML development.
#
# The real server the iOS app talks to is pi/server/main.py — it exposes the
# full capture/authenticate/result + WebSocket contract that PiClient.swift
# expects. Don't point the app at this file. If you only need to receive a
# JPEG to feed your model, this is fine; otherwise use pi/server.

from fastapi import FastAPI, UploadFile, File
from pathlib import Path
import shutil
from datetime import datetime

app = FastAPI()

UPLOAD_DIR = Path("received_images")
UPLOAD_DIR.mkdir(exist_ok=True)

@app.post("/upload")
async def upload_image(file: UploadFile = File(...)):
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    save_path = UPLOAD_DIR / f"{timestamp}_{file.filename}"

    with open(save_path, "wb") as buffer:
        shutil.copyfileobj(file.file, buffer)

    print(f"Received image: {save_path}")

    # TODO: Run your ML model here
    # result = model.predict(save_path)

    return {
        "status": "success",
        "saved_to": str(save_path)
    }