import os
from pathlib import Path

os.environ["FIELDATLAS_DB"] = str(Path(__file__).parent / "test.sqlite3")

from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)


def setup_function():
    db = Path(os.environ["FIELDATLAS_DB"])
    if db.exists():
        db.unlink()
    from app.main import init_db
    init_db()


def test_health():
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_register_sync_and_history():
    registration = client.post("/api/v1/register", json={
        "name": "Operator One", "email": "operator@example.com", "password": "password123",
        "phone_device_id": "phone-001", "esp32_device_id": "esp32-001", "label": "Field phone"
    })
    assert registration.status_code == 200
    key = registration.json()["device_api_key"]
    sync = client.post("/api/v1/sync", headers={"X-Device-Api-Key": key}, json={
        "phone_device_id": "phone-001", "esp32_device_id": "esp32-001",
        "sessions": [{"id": "survey-1", "name": "North field", "scanMode": "STANDARD", "startedAt": "2026-12-27T00:00:00Z", "points": [{"cell": 1, "value": 82}]}]
    })
    assert sync.status_code == 200
    assert sync.json()["accepted"] == 1
    history = client.get("/api/v1/history?phone_device_id=phone-001")
    assert history.status_code == 200
    assert history.json()[0]["payload"]["points"][0]["value"] == 82
