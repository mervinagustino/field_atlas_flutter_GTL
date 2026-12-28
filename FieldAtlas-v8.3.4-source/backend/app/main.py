from __future__ import annotations

import hashlib
import hmac
import json
import os
import secrets
import sqlite3
import uuid
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from fastapi import FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field

BASE_DIR = Path(__file__).resolve().parents[1]
DATA_DIR = Path(os.getenv("FIELDATLAS_DATA_DIR", BASE_DIR / "data"))
DB_PATH = Path(os.getenv("FIELDATLAS_DB", DATA_DIR / "fieldatlas.sqlite3"))
DATA_DIR.mkdir(parents=True, exist_ok=True)

app = FastAPI(title="FieldAtlas Backend", version="8.5.2", docs_url="/docs", redoc_url="/redoc")


def now() -> str:
    return datetime.now(timezone.utc).isoformat()


def db() -> sqlite3.Connection:
    connection = sqlite3.connect(DB_PATH)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys = ON")
    return connection


def init_db() -> None:
    with closing(db()) as connection:
        connection.executescript(
            """
            CREATE TABLE IF NOT EXISTS operators (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                password_hash TEXT NOT NULL,
                created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS devices (
                id TEXT PRIMARY KEY,
                operator_id TEXT NOT NULL REFERENCES operators(id) ON DELETE CASCADE,
                phone_device_id TEXT NOT NULL UNIQUE,
                esp32_device_id TEXT,
                label TEXT NOT NULL DEFAULT '',
                api_key_hash TEXT NOT NULL,
                last_seen_at TEXT,
                created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS surveys (
                id TEXT PRIMARY KEY,
                device_id TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
                operator_id TEXT NOT NULL REFERENCES operators(id) ON DELETE CASCADE,
                name TEXT NOT NULL,
                scan_mode TEXT NOT NULL,
                started_at TEXT NOT NULL,
                received_at TEXT NOT NULL,
                payload_json TEXT NOT NULL,
                UNIQUE(device_id, id)
            );
            CREATE INDEX IF NOT EXISTS surveys_operator_idx ON surveys(operator_id, started_at DESC);
            CREATE INDEX IF NOT EXISTS surveys_device_idx ON surveys(device_id, started_at DESC);
            """
        )
        connection.commit()


@app.on_event("startup")
def startup() -> None:
    init_db()


class Registration(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    email: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=8, max_length=200)
    phone_device_id: str = Field(min_length=1, max_length=200)
    esp32_device_id: str | None = Field(default=None, max_length=200)
    label: str = Field(default="", max_length=120)


class SyncRequest(BaseModel):
    phone_device_id: str = Field(min_length=1, max_length=200)
    esp32_device_id: str | None = Field(default=None, max_length=200)
    sessions: list[dict[str, Any]] = Field(default_factory=list, max_length=1000)


def password_hash(value: str, salt: str | None = None) -> str:
    salt = salt or secrets.token_hex(16)
    digest = hashlib.scrypt(value.encode(), salt=bytes.fromhex(salt), n=16384, r=8, p=1)
    return f"{salt}${digest.hex()}"


def password_ok(value: str, stored: str) -> bool:
    salt, expected = stored.split("$", 1)
    actual = hashlib.scrypt(value.encode(), salt=bytes.fromhex(salt), n=16384, r=8, p=1).hex()
    return hmac.compare_digest(actual, expected)


def clean_session(raw: dict[str, Any]) -> dict[str, Any]:
    session_id = str(raw.get("id") or uuid.uuid4())
    points = raw.get("points") if isinstance(raw.get("points"), list) else []
    return {
        "id": session_id[:200],
        "name": str(raw.get("name") or "Unnamed survey")[:200],
        "scanMode": str(raw.get("scanMode") or "UNKNOWN")[:40],
        "startedAt": str(raw.get("startedAt") or now())[:80],
        "points": points[:64],
    }


def device_from_headers(phone_device_id: str, api_key: str | None) -> sqlite3.Row:
    with closing(db()) as connection:
        row = connection.execute("SELECT * FROM devices WHERE phone_device_id = ?", (phone_device_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "Device is not registered")
    if api_key and not hmac.compare_digest(password_hash(api_key, row["api_key_hash"].split("$", 1)[0]), row["api_key_hash"]):
        raise HTTPException(401, "Invalid device API key")
    if not api_key:
        raise HTTPException(401, "X-Device-Api-Key is required")
    return row


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "fieldatlas-backend", "version": app.version}


@app.post("/api/v1/register")
def register(payload: Registration) -> dict[str, Any]:
    operator_id = str(uuid.uuid4())
    api_key = secrets.token_urlsafe(32)
    with closing(db()) as connection:
        try:
            connection.execute("INSERT INTO operators VALUES (?, ?, ?, ?, ?)", (operator_id, payload.name.strip(), payload.email.lower().strip(), password_hash(payload.password), now()))
            connection.execute("INSERT INTO devices VALUES (?, ?, ?, ?, ?, ?, ?, ?)", (str(uuid.uuid4()), operator_id, payload.phone_device_id.strip(), payload.esp32_device_id, payload.label.strip(), password_hash(api_key), None, now()))
            connection.commit()
        except sqlite3.IntegrityError as exc:
            connection.rollback()
            raise HTTPException(409, "Email or phone device ID is already registered") from exc
    return {"operator_id": operator_id, "phone_device_id": payload.phone_device_id, "device_api_key": api_key, "message": "Save the device API key. It is shown only once."}


@app.post("/api/v1/sync")
def sync(payload: SyncRequest, x_device_api_key: str | None = Header(default=None)) -> dict[str, Any]:
    device = device_from_headers(payload.phone_device_id, x_device_api_key)
    received = now()
    inserted = 0
    with closing(db()) as connection:
        connection.execute("UPDATE devices SET esp32_device_id = COALESCE(?, esp32_device_id), last_seen_at = ? WHERE id = ?", (payload.esp32_device_id, received, device["id"]))
        for raw in payload.sessions:
            session = clean_session(raw)
            cursor = connection.execute(
                "INSERT OR REPLACE INTO surveys VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                (session["id"], device["id"], device["operator_id"], session["name"], session["scanMode"], session["startedAt"], received, json.dumps(session, separators=(",", ":"))),
            )
            inserted += cursor.rowcount
        connection.commit()
    return {"accepted": inserted, "received_at": received, "device_id": payload.phone_device_id}


@app.get("/api/v1/history")
def history(phone_device_id: str | None = Query(default=None), operator_id: str | None = Query(default=None), limit: int = Query(default=100, ge=1, le=1000)) -> list[dict[str, Any]]:
    query = "SELECT surveys.id, surveys.device_id, surveys.operator_id, surveys.name, surveys.scan_mode, surveys.started_at, surveys.received_at, surveys.payload_json FROM surveys"
    params: list[Any] = []
    if phone_device_id:
        query += " JOIN devices ON devices.id = surveys.device_id WHERE devices.phone_device_id = ?"
        params.append(phone_device_id)
    elif operator_id:
        query += " WHERE operator_id = ?"
        params.append(operator_id)
    else:
        raise HTTPException(400, "phone_device_id or operator_id is required")
    query += " ORDER BY started_at DESC LIMIT ?"
    params.append(limit)
    with closing(db()) as connection:
        rows = connection.execute(query, params).fetchall()
    return [{**dict(row), "payload": json.loads(row["payload_json"])} for row in rows]


@app.get("/api/v1/surveys/{survey_id}")
def survey(survey_id: str) -> dict[str, Any]:
    with closing(db()) as connection:
        row = connection.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "Survey not found")
    return {**dict(row), "payload": json.loads(row["payload_json"])}


@app.get("/", response_class=HTMLResponse)
def dashboard(request: Request) -> str:
    return DASHBOARD_HTML


DASHBOARD_HTML = r'''<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>FieldAtlas Backend</title><style>
:root{color-scheme:dark;--bg:#08111f;--card:#101d30;--line:#263c57;--teal:#42d6c3;--muted:#9eb0c5}*{box-sizing:border-box}body{margin:0;background:var(--bg);color:#edf6ff;font:14px system-ui,sans-serif}header{padding:24px 5vw;border-bottom:1px solid var(--line);display:flex;justify-content:space-between;align-items:center}h1{margin:0;font-size:22px}main{max-width:1280px;margin:24px auto;padding:0 20px}.nav{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:18px}button,input{background:#0b1728;color:#edf6ff;border:1px solid var(--line);border-radius:8px;padding:10px}button{cursor:pointer;background:#123149;border-color:#2d6984}button.active{background:var(--teal);color:#06141c}.panel{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:18px;margin-bottom:18px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}.muted{color:var(--muted)}table{width:100%;border-collapse:collapse}td,th{padding:9px;border-bottom:1px solid var(--line);text-align:left}canvas{width:100%;height:360px;background:#07101c;border-radius:10px}.hidden{display:none}.msg{margin:10px 0;color:var(--teal);white-space:pre-wrap}</style></head><body><header><h1>FieldAtlas Remote Survey Console <span class="muted">v8.4.1</span></h1><span class="muted">FastAPI + SQLite</span></header><main><div class="nav"><button class="active" onclick="show('history',this)">Survey history</button><button onclick="show('register',this)">Register operator/device</button><button onclick="show('visualizer',this)">2D / 3D visualizer</button></div><section id="history" class="panel"><h2>Survey history by phone device ID</h2><div class="grid"><input id="historyDevice" placeholder="Phone device ID"><input id="historyOperator" placeholder="Operator ID"><button onclick="loadHistory()">Load history</button></div><div id="historyMsg" class="msg"></div><div id="table"></div></section><section id="register" class="panel hidden"><h2>Registration</h2><form id="regForm" class="grid"><input name="name" placeholder="Operator name" required><input name="email" type="email" placeholder="Email" required><input name="password" type="password" minlength="8" placeholder="Password (8+ chars)" required><input name="phone_device_id" placeholder="Phone device ID" required><input name="esp32_device_id" placeholder="ESP32 device ID (optional)"><input name="label" placeholder="Device label"><button>Register</button></form><div id="regMsg" class="msg"></div></section><section id="visualizer" class="panel hidden"><h2>Custom painter visualizer</h2><p class="muted">Select a saved survey from history. The 2D canvas plots measured cells. The 3D canvas uses the same cells as a perspective surface; it is a visual interpolation, not new measurements.</p><div class="grid"><select id="surveySelect"><option value="">Load history first</option></select><button onclick="draw(0)">2D heatmap</button><button onclick="draw(1)">3D surface</button></div><canvas id="plot" width="1100" height="520"></canvas></section></main><script>
let records=[];function show(id,b){document.querySelectorAll('main>section').forEach(x=>x.classList.add('hidden'));document.getElementById(id).classList.remove('hidden');document.querySelectorAll('.nav button').forEach(x=>x.classList.remove('active'));b.classList.add('active')}
async function loadHistory(){let d=document.getElementById('historyDevice').value,o=document.getElementById('historyOperator').value;if(!d&&!o){document.getElementById('historyMsg').textContent='Enter a phone device ID or operator ID.';return}let u='/api/v1/history?'+(d?'phone_device_id='+encodeURIComponent(d):'operator_id='+encodeURIComponent(o));let r=await fetch(u);let j=await r.json();if(!r.ok){document.getElementById('historyMsg').textContent=j.detail||'Load failed';return}records=j;document.getElementById('table').innerHTML='<table><tr><th>Name</th><th>Mode</th><th>Device</th><th>Started</th><th>Points</th></tr>'+j.map((x,i)=>`<tr><td><button onclick="pick(${i})">${esc(x.name)}</button></td><td>${esc(x.scan_mode)}</td><td>${esc(x.device_id)}</td><td>${esc(x.started_at)}</td><td>${x.payload.points.length}</td></tr>`).join('')+'</table>';let s=document.getElementById('surveySelect');s.innerHTML=j.map((x,i)=>`<option value="${i}">${esc(x.name)} · ${x.started_at}</option>`).join('');}
function pick(i){document.getElementById('surveySelect').value=i;document.querySelectorAll('.nav button')[2].click();draw(0)}function esc(x){return String(x).replace(/[&<>"']/g,m=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]))}
document.getElementById('regForm').onsubmit=async e=>{e.preventDefault();let body=Object.fromEntries(new FormData(e.target));let r=await fetch('/api/v1/register',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)});let j=await r.json();document.getElementById('regMsg').textContent=r.ok?JSON.stringify(j,null,2):(j.detail||'Registration failed')}
function draw(mode){let i=+document.getElementById('surveySelect').value;if(!records[i])return;let c=document.getElementById('plot'),x=c.getContext('2d');x.clearRect(0,0,c.width,c.height);x.fillStyle='#07101c';x.fillRect(0,0,c.width,c.height);let pts=records[i].payload.points||[];for(let p of pts){let cell=+p.cell-1,row=Math.floor(cell/8),col=cell%8,v=Math.max(0,Math.min(100,+p.value||0));let px=mode?120+col*95+row*18:100+col*105,py=mode?360-row*28-col*8:100+row*48;let color=`hsl(${220-v*2.2},85%,${35+v*.35}%)`;x.fillStyle=color;if(mode){x.beginPath();x.moveTo(px,py);x.lineTo(px+82,py-18);x.lineTo(px+82,py-2);x.lineTo(px,py+16);x.closePath();x.fill();x.fillStyle='#dff';x.font='12px system-ui';x.fillText(Math.round(v)+'%',px+20,py+2)}else{x.fillRect(px,py,84,36);x.fillStyle='#fff';x.font='12px system-ui';x.fillText('C'+(cell+1)+' '+Math.round(v)+'%',px+8,py+22)}}x.fillStyle='#9eb0c5';x.font='16px system-ui';x.fillText(mode?'3D perspective surface':'2D measured response heatmap',24,30)}
</script></body></html>'''
''
