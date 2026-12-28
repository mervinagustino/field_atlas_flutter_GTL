#!/usr/bin/env python3
"""FieldAtlas zero-dependency standalone backend (v8.5.2)."""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import secrets
import sqlite3
import uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

ROOT = Path(__file__).resolve().parent
DATA_DIR = Path(os.getenv("FIELDATLAS_DATA_DIR", ROOT / "data"))
DB_PATH = Path(os.getenv("FIELDATLAS_DB", DATA_DIR / "fieldatlas.sqlite3"))
HOST = os.getenv("FIELDATLAS_HOST", "0.0.0.0")
PORT = int(os.getenv("FIELDATLAS_PORT", "8000"))
VERSION = "8.5.2"
DATA_DIR.mkdir(parents=True, exist_ok=True)
SESSIONS: dict[str, dict] = {}


def now() -> str:
    return datetime.now(timezone.utc).isoformat()


def connection() -> sqlite3.Connection:
    con = sqlite3.connect(DB_PATH)
    con.row_factory = sqlite3.Row
    con.execute("PRAGMA foreign_keys = ON")
    return con


def password_hash(value: str, salt: str | None = None) -> str:
    salt = salt or secrets.token_hex(16)
    digest = hashlib.scrypt(value.encode(), salt=bytes.fromhex(salt), n=16384, r=8, p=1)
    return f"{salt}${digest.hex()}"


def valid_password(value: str, stored: str) -> bool:
    try:
        salt, expected = stored.split("$", 1)
        actual = hashlib.scrypt(value.encode(), salt=bytes.fromhex(salt), n=16384, r=8, p=1).hex()
        return hmac.compare_digest(actual, expected)
    except (ValueError, TypeError):
        return False


def init_db() -> None:
    with connection() as con:
        con.executescript("""
        CREATE TABLE IF NOT EXISTS operators (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL UNIQUE,
            password_hash TEXT NOT NULL, created_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS devices (
            id TEXT PRIMARY KEY, operator_id TEXT NOT NULL REFERENCES operators(id) ON DELETE CASCADE,
            phone_device_id TEXT NOT NULL UNIQUE, esp32_device_id TEXT, label TEXT NOT NULL DEFAULT '',
            api_key_hash TEXT NOT NULL, last_seen_at TEXT, created_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS surveys (
            id TEXT PRIMARY KEY, device_id TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
            operator_id TEXT NOT NULL REFERENCES operators(id) ON DELETE CASCADE, name TEXT NOT NULL,
            scan_mode TEXT NOT NULL, started_at TEXT NOT NULL, received_at TEXT NOT NULL,
            payload_json TEXT NOT NULL, UNIQUE(device_id, id)
        );
        CREATE INDEX IF NOT EXISTS surveys_operator_idx ON surveys(operator_id, started_at DESC);
        CREATE INDEX IF NOT EXISTS surveys_device_idx ON surveys(device_id, started_at DESC);
        CREATE TABLE IF NOT EXISTS admins (
            id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE, password_hash TEXT NOT NULL,
            role TEXT NOT NULL DEFAULT 'admin', created_at TEXT NOT NULL
        );
        """)
        # Safe migrations for databases created by 8.4.x and earlier.
        cols = {row[1] for row in con.execute("PRAGMA table_info(operators)")}
        if "username" not in cols:
            con.execute("ALTER TABLE operators ADD COLUMN username TEXT")
        if "role" not in cols:
            con.execute("ALTER TABLE operators ADD COLUMN role TEXT NOT NULL DEFAULT 'operator'")
        if "active_device_id" not in cols:
            con.execute("ALTER TABLE operators ADD COLUMN active_device_id TEXT")
        con.execute("CREATE UNIQUE INDEX IF NOT EXISTS operators_username_idx ON operators(username) WHERE username IS NOT NULL")
        rows = con.execute("SELECT id, email FROM operators WHERE username IS NULL OR username = ''").fetchall()
        for row in rows:
            base = row["email"].split("@", 1)[0][:80] or f"operator-{row['id'][:8]}"
            username, n = base, 1
            while con.execute("SELECT 1 FROM operators WHERE username = ?", (username,)).fetchone():
                n += 1
                username = f"{base[:70]}-{n}"
            con.execute("UPDATE operators SET username = ? WHERE id = ?", (username, row["id"]))
        if not con.execute("SELECT 1 FROM admins WHERE username = 'admin'").fetchone():
            con.execute("INSERT INTO admins VALUES (?, 'admin', ?, 'admin', ?)", (str(uuid.uuid4()), password_hash("123456"), now()))


def clean_session(raw: dict) -> dict:
    points = raw.get("points", [])
    return {"id": str(raw.get("id") or uuid.uuid4())[:200], "name": str(raw.get("name") or "Unnamed survey")[:200],
            "scanMode": str(raw.get("scanMode") or "UNKNOWN")[:40], "startedAt": str(raw.get("startedAt") or now())[:80],
            "points": points[:64] if isinstance(points, list) else []}


WEB_APP = r"""<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>FieldAtlas Backend</title>
<style>
:root{color-scheme:dark;--bg:#08111f;--card:#101d30;--line:#263c57;--teal:#42d6c3;--muted:#9eb0c5;--danger:#ff8b8b}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:#edf6ff;font:14px system-ui,sans-serif}
header{padding:20px 5vw;border-bottom:1px solid var(--line);display:flex;justify-content:space-between;align-items:center;gap:12px}
h1{margin:0;font-size:22px}.muted{color:var(--muted)}main{max-width:1280px;margin:22px auto;padding:0 20px}
.panel{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:18px;margin-bottom:18px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:10px}
input,select,button{background:#0b1728;color:#edf6ff;border:1px solid var(--line);border-radius:8px;padding:10px}
button{cursor:pointer;background:#123149;border-color:#2d6984}button:hover{border-color:var(--teal)}
.primary{background:var(--teal);color:#06141c}.danger{color:var(--danger)}.hidden{display:none}
.msg{margin:10px 0;color:var(--teal);white-space:pre-wrap}.error{color:var(--danger)}table{width:100%;border-collapse:collapse;margin-top:12px}
td,th{padding:9px;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}canvas{width:100%;height:380px;background:#07101c;border-radius:10px}
.nav{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:18px}.nav button.active{background:var(--teal);color:#06141c}
</style></head><body>
<header><h1>FieldAtlas Backend <span class="muted">v8.5.2</span></h1><div><span id="who" class="muted"></span> <button id="logout" class="hidden">Logout</button></div></header>
<main>
<section id="login" class="panel"><h2>Backend login</h2><p class="muted">Admin or operator credentials are required for dashboard access.</p>
<form id="loginForm" class="grid"><input name="username" placeholder="Username or email" required><input name="password" type="password" placeholder="Password" required><button class="primary">LOGIN</button></form><div id="loginMsg" class="msg"></div></section>
<section id="app" class="hidden"><div class="nav"><button class="active" data-page="devices">Devices</button><button data-page="history">Survey history</button><button data-page="visualizer">2D / 3D visualizer</button><button data-page="password">Change password</button><button id="operatorsTab" data-page="operators" class="hidden">Operators</button></div>
<section id="devices" class="panel page"><h2>Registered scanners</h2><form id="deviceForm" class="grid"><input name="label" placeholder="Scanner label" required><input name="phone_device_id" placeholder="Phone device ID (blank = generate)"><input name="esp32_device_id" placeholder="ESP32 device ID" required><button class="primary">ADD SCANNER</button></form><div id="deviceMsg" class="msg"></div><div id="deviceTable"></div></section>
<section id="history" class="panel page hidden"><h2>Survey history</h2><div class="grid"><input id="filterPhone" placeholder="Phone device ID"><input id="filterEsp" placeholder="ESP32 device ID"><input id="filterLabel" placeholder="Scanner label"><button id="loadHistory" class="primary">LOAD HISTORY</button></div><div id="historyMsg" class="msg"></div><div id="historyTable"></div></section>
<section id="visualizer" class="panel page hidden"><h2>Custom 2D / 3D survey visualizer</h2><div class="grid"><select id="surveySelect"><option value="">Load history first</option></select><button id="draw2d">2D heatmap</button><button id="draw3d">3D perspective</button></div><canvas id="plot" width="1100" height="520"></canvas></section>
<section id="password" class="panel page hidden"><h2>Change password</h2><form id="passwordForm" class="grid"><input name="current_password" type="password" placeholder="Current password" required><input name="new_password" type="password" placeholder="New password (6+ characters)" required><button class="primary">CHANGE PASSWORD</button></form><div id="passwordMsg" class="msg"></div></section>
<section id="operators" class="panel page hidden"><h2>Operator accounts</h2><form id="operatorForm" class="grid"><input name="name" placeholder="Operator name" required><input name="username" placeholder="Username" required><input name="email" type="email" placeholder="Email" required><input name="password" type="password" placeholder="Password (6+ characters)" required><button class="primary">CREATE OPERATOR</button></form><div id="operatorMsg" class="msg"></div><div id="operatorTable"></div></section>
</section></main>
<script>
let token='',user=null,records=[];
const $=id=>document.getElementById(id); const esc=x=>String(x??'').replace(/[&<>"']/g,m=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]));
async function api(path,opts={}){opts.headers=Object.assign({'Content-Type':'application/json'},opts.headers||{});if(token)opts.headers.Authorization='Bearer '+token;let r=await fetch(path,opts),j=await r.json().catch(()=>({detail:'Invalid server response'}));if(!r.ok)throw Error(j.detail||('HTTP '+r.status));return j}
function message(id,text,bad=false){$(id).textContent=text;$(id).className='msg'+(bad?' error':'')}
function show(page){document.querySelectorAll('.page').forEach(x=>x.classList.toggle('hidden',x.id!==page));document.querySelectorAll('.nav button').forEach(x=>x.classList.toggle('active',x.dataset.page===page));if(page==='devices')loadDevices();if(page==='operators')loadOperators()}
document.querySelectorAll('.nav button').forEach(b=>b.onclick=()=>show(b.dataset.page));
async function loadDevices(){try{let rows=await api('/api/v1/devices');$('deviceTable').innerHTML='<table><tr><th>Label</th><th>Phone ID</th><th>ESP32 ID</th><th>Active</th><th>Last seen</th></tr>'+rows.map(x=>`<tr><td>${esc(x.label)}</td><td>${esc(x.phone_device_id)}</td><td>${esc(x.esp32_device_id)}</td><td>${x.active?'YES':'NO'}</td><td>${esc(x.last_seen_at||'')}</td></tr>`).join('')+'</table>'}catch(e){message('deviceMsg',e.message,true)}}
$('loginForm').onsubmit=async e=>{e.preventDefault();let p=Object.fromEntries(new FormData(e.target));try{let j=await api('/api/v1/auth/login',{method:'POST',body:JSON.stringify(p)});token=j.access_token;user=j.user;$('login').classList.add('hidden');$('app').classList.remove('hidden');$('who').textContent=user.username+' ('+user.role+')';$('logout').classList.remove('hidden');$('operatorsTab').classList.toggle('hidden',user.role!=='admin');show('devices')}catch(x){message('loginMsg',x.message,true)}};
$('logout').onclick=()=>{token='';user=null;$('app').classList.add('hidden');$('login').classList.remove('hidden');$('logout').classList.add('hidden');$('who').textContent=''};
$('deviceForm').onsubmit=async e=>{e.preventDefault();let p=Object.fromEntries(new FormData(e.target));try{let j=await api('/api/v1/devices',{method:'POST',body:JSON.stringify(p)});message('deviceMsg','Scanner added. Save this one-time license: '+j.license_code);e.target.reset();loadDevices()}catch(x){message('deviceMsg',x.message,true)}};
async function loadHistory(){try{let q=new URLSearchParams();if($('filterPhone').value)q.set('phone_device_id',$('filterPhone').value);if($('filterEsp').value)q.set('esp32_device_id',$('filterEsp').value);if($('filterLabel').value)q.set('label',$('filterLabel').value);records=await api('/api/v1/history?'+q);$('historyTable').innerHTML='<table><tr><th>Name</th><th>Mode</th><th>Device</th><th>Started</th><th>Points</th></tr>'+records.map((x,i)=>`<tr><td><button onclick="pick(${i})">${esc(x.name)}</button></td><td>${esc(x.scan_mode)}</td><td>${esc(x.device_id)}</td><td>${esc(x.started_at)}</td><td>${(x.payload.points||[]).length}</td></tr>`).join('')+'</table>';$('surveySelect').innerHTML=records.map((x,i)=>`<option value="${i}">${esc(x.name)} · ${esc(x.started_at)}</option>`).join('')||'<option value="">No surveys</option>'}catch(x){message('historyMsg',x.message,true)}}
$('loadHistory').onclick=loadHistory;function pick(i){$('surveySelect').value=i;show('visualizer');draw(0)}
function draw(mode){let i=+$('surveySelect').value;if(!records[i])return;let c=$('plot'),x=c.getContext('2d');x.clearRect(0,0,c.width,c.height);x.fillStyle='#07101c';x.fillRect(0,0,c.width,c.height);for(let p of (records[i].payload.points||[])){let cell=+p.cell-1,row=Math.floor(cell/8),col=cell%8,v=Math.max(0,Math.min(100,+p.value||0)),px=mode?120+col*95+row*18:100+col*105,py=mode?360-row*28-col*8:100+row*48;x.fillStyle=`hsl(${220-v*2.2},85%,${35+v*.35}%)`;if(mode){x.beginPath();x.moveTo(px,py);x.lineTo(px+82,py-18);x.lineTo(px+82,py-2);x.lineTo(px,py+16);x.closePath();x.fill()}else{x.fillRect(px,py,84,36)}x.fillStyle='#fff';x.font='12px system-ui';x.fillText(Math.round(v)+'%',px+12,py+22)}x.fillStyle='#9eb0c5';x.font='16px system-ui';x.fillText(mode?'3D perspective surface':'2D measured response heatmap',24,30)}
$('draw2d').onclick=()=>draw(0);$('draw3d').onclick=()=>draw(1);
$('passwordForm').onsubmit=async e=>{e.preventDefault();try{await api('/api/v1/auth/change-password',{method:'POST',body:JSON.stringify(Object.fromEntries(new FormData(e.target)))});message('passwordMsg','Password changed successfully.');e.target.reset()}catch(x){message('passwordMsg',x.message,true)}};
$('operatorForm').onsubmit=async e=>{e.preventDefault();try{let j=await api('/api/v1/operators',{method:'POST',body:JSON.stringify(Object.fromEntries(new FormData(e.target)))});message('operatorMsg','Operator created: '+j.username);e.target.reset();loadOperators()}catch(x){message('operatorMsg',x.message,true)}};
async function loadOperators(){try{let rows=await api('/api/v1/operators');$('operatorTable').innerHTML='<table><tr><th>Name</th><th>Username</th><th>Email</th><th>Role</th></tr>'+rows.map(x=>`<tr><td>${esc(x.name)}</td><td>${esc(x.username)}</td><td>${esc(x.email)}</td><td>${esc(x.role)}</td></tr>`).join('')+'</table>'}catch(x){message('operatorMsg',x.message,true)}}
</script></body></html>"""


class Handler(BaseHTTPRequestHandler):
    server_version = "FieldAtlasStandalone/" + VERSION

    def log_message(self, fmt: str, *args: object) -> None:
        print(f"[{datetime.now().strftime('%H:%M:%S')}] {fmt % args}", flush=True)

    def send_json(self, status: int, value: object) -> None:
        data = json.dumps(value, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(data)

    def send_html(self) -> None:
        self.send_response(200)
        data = WEB_APP.encode()
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers(); self.wfile.write(data)

    def body(self) -> dict:
        length = int(self.headers.get("Content-Length", "0"))
        if length > 8_000_000: raise ValueError("request too large")
        value = json.loads(self.rfile.read(length) or b"{}")
        if not isinstance(value, dict): raise ValueError("JSON object required")
        return value

    def do_OPTIONS(self) -> None:
        self.send_response(204); self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization, X-Device-Api-Key")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, OPTIONS"); self.end_headers()

    def auth(self, roles: tuple[str, ...] = ("admin", "operator")) -> dict:
        token = self.headers.get("Authorization", "").removeprefix("Bearer ").strip()
        session = SESSIONS.get(token)
        if not session or session["role"] not in roles: raise PermissionError("Authentication required")
        return session

    def operator(self, session: dict, requested: str | None = None) -> str | None:
        if session["role"] == "admin": return requested
        return session["operator_id"]

    def do_GET(self) -> None:
        parsed, path = urlparse(self.path), urlparse(self.path).path
        try:
            if path == "/": return self.send_html()
            if path == "/health": return self.send_json(200, {"status": "ok", "service": "fieldatlas-backend", "version": VERSION, "mode": "standalone"})
            if path == "/docs": return self.send_json(200, {"service": "FieldAtlas Backend", "version": VERSION, "routes": ["POST /api/v1/auth/login", "POST /api/v1/auth/change-password", "GET/POST /api/v1/devices", "POST /api/v1/devices/{id}/activate", "POST /api/v1/licenses/activate", "POST /api/v1/register", "POST /api/v1/sync", "GET /api/v1/history", "GET /api/v1/surveys/{id}"]})
            if path == "/api/v1/operators/me": return self.me()
            if path == "/api/v1/operators": return self.list_operators()
            if path == "/api/v1/devices": return self.list_devices()
            if path == "/api/v1/history": return self.history(parse_qs(parsed.query))
            if path.startswith("/api/v1/surveys/"): return self.get_survey(path.rsplit("/", 1)[-1])
            self.send_json(404, {"detail": "Not found"})
        except PermissionError as exc: self.send_json(401, {"detail": str(exc)})
        except Exception as exc: print(f"Request error: {exc}", flush=True); self.send_json(500, {"detail": "Internal server error"})

    def do_POST(self) -> None:
        path = urlparse(self.path).path
        try:
            if path in ("/api/v1/auth/login", "/api/v1/admin/login"): return self.login()
            if path == "/api/v1/auth/change-password": return self.change_password()
            if path == "/api/v1/register": return self.register()
            if path == "/api/v1/operators": return self.create_operator()
            if path == "/api/v1/devices": return self.add_device()
            if path == "/api/v1/licenses/activate": return self.activate_license()
            if path == "/api/v1/devices/activate":
                p = self.body(); self.activate_device(str(p.get("device_id") or "")); return
            if path.startswith("/api/v1/devices/") and path.endswith("/activate"): return self.activate_device(path.split("/")[4])
            if path == "/api/v1/sync": return self.sync()
            self.send_json(404, {"detail": "Not found"})
        except PermissionError as exc: self.send_json(401, {"detail": str(exc)})
        except sqlite3.IntegrityError as exc: self.send_json(409, {"detail": "Username, email, phone device ID, or scanner assignment already exists"})
        except ValueError as exc: self.send_json(400, {"detail": str(exc)})
        except Exception as exc: print(f"Request error: {exc}", flush=True); self.send_json(500, {"detail": "Internal server error"})

    def login(self) -> None:
        p = self.body(); identity, password = str(p.get("username") or p.get("email") or "").strip(), str(p.get("password") or "")
        if not identity or not password: raise ValueError("username and password are required")
        with connection() as con:
            admin = con.execute("SELECT * FROM admins WHERE username = ?", (identity,)).fetchone()
            user = admin and valid_password(password, admin["password_hash"])
            if user: profile = {"id": admin["id"], "username": admin["username"], "role": "admin", "operator_id": None}
            else:
                row = con.execute("SELECT * FROM operators WHERE username = ? OR email = ?", (identity.lower(), identity.lower())).fetchone()
                if not row or not valid_password(password, row["password_hash"]): self.send_json(401, {"detail": "Invalid username or password"}); return
                profile = {"id": row["id"], "username": row["username"], "name": row["name"], "role": "operator", "operator_id": row["id"]}
        token = secrets.token_urlsafe(32); SESSIONS[token] = profile
        self.send_json(200, {"access_token": token, "token_type": "bearer", "user": profile})

    def change_password(self) -> None:
        s = self.auth(); p = self.body(); old, new = str(p.get("current_password") or p.get("old_password") or ""), str(p.get("new_password") or "")
        if len(new) < 6: raise ValueError("new_password must contain at least 6 characters")
        table, ident = ("admins", s["id"]) if s["role"] == "admin" else ("operators", s["id"])
        with connection() as con:
            row = con.execute(f"SELECT password_hash FROM {table} WHERE id = ?", (ident,)).fetchone()
            if not row or not valid_password(old, row["password_hash"]): raise PermissionError("Current password is invalid")
            con.execute(f"UPDATE {table} SET password_hash = ? WHERE id = ?", (password_hash(new), ident))
        self.send_json(200, {"status": "password_changed"})

    def create_operator(self) -> None:
        self.auth(("admin",)); p = self.body(); self._create_operator(p, include_device=False)

    def _create_operator(self, p: dict, include_device: bool) -> None:
        name, username, email, password = [str(p.get(k) or "").strip() for k in ("name", "username", "email", "password")]
        if not name or not username or not email or not password: raise ValueError("name, username, email, and password are required")
        if len(password) < 6: raise ValueError("password must contain at least 6 characters")
        oid = str(uuid.uuid4())
        with connection() as con: con.execute("INSERT INTO operators(id,name,email,password_hash,created_at,username,role) VALUES(?,?,?,?,?,?, 'operator')", (oid, name[:120], email.lower()[:255], password_hash(password), now(), username[:80]))
        if include_device: return self._insert_device(oid, p, 200, "operator_id", oid)
        self.send_json(200, {"operator_id": oid, "username": username, "message": "Operator created"})

    def register(self) -> None:
        p = self.body(); p.setdefault("username", str(p.get("email") or "").split("@", 1)[0]); self._create_operator(p, True)

    def _insert_device(self, oid: str, p: dict, status: int = 200, *extra) -> None:
        phone = str(p.get("phone_device_id") or f"fa-phone-{secrets.token_hex(8)}").strip()[:200]; esp = str(p.get("esp32_device_id") or "").strip()[:200]
        if not phone: raise ValueError("phone_device_id is required")
        key = secrets.token_urlsafe(32); did = str(uuid.uuid4())
        with connection() as con:
            conflict = con.execute("SELECT id FROM devices WHERE phone_device_id = ? OR (? <> '' AND esp32_device_id = ?)", (phone, esp, esp)).fetchone()
            if conflict: raise sqlite3.IntegrityError("scanner assignment already exists")
            con.execute("INSERT INTO devices VALUES(?,?,?,?,?,?,?,?)", (did, oid, phone, esp or None, str(p.get("label") or "").strip()[:120], password_hash(key), None, now()))
        result = {"device_id": did, "operator_id": oid, "phone_device_id": phone, "esp32_device_id": esp, "label": str(p.get("label") or ""), "license_code": key, "device_api_key": key, "message": "Save the license code; it is shown only once."}
        if extra: result[extra[0]] = extra[1]
        self.send_json(status, result)

    def add_device(self) -> None:
        s = self.auth(); p = self.body(); oid = self.operator(s, str(p.get("operator_id") or ""))
        if not oid: raise ValueError("operator_id is required")
        self._insert_device(oid, p)

    def list_operators(self) -> None:
        self.auth(("admin",))
        with connection() as con: rows = con.execute("SELECT id,name,username,email,role,created_at FROM operators ORDER BY name").fetchall()
        self.send_json(200, [dict(x) for x in rows])

    def me(self) -> None:
        s = self.auth(); self.send_json(200, s)

    def list_devices(self) -> None:
        s = self.auth(); oid = self.operator(s, None)
        sql = "SELECT devices.id,devices.operator_id,devices.phone_device_id,devices.esp32_device_id,devices.label,devices.last_seen_at,devices.created_at, (operators.active_device_id = devices.id) AS active FROM devices JOIN operators ON operators.id = devices.operator_id"; args = []
        if oid: sql += " WHERE devices.operator_id = ?"; args.append(oid)
        with connection() as con: rows = con.execute(sql + " ORDER BY devices.created_at DESC", args).fetchall()
        self.send_json(200, [dict(x) for x in rows])

    def _find_license(self, code: str):
        with connection() as con:
            for row in con.execute("SELECT * FROM devices").fetchall():
                if valid_password(code, row["api_key_hash"]): return row
        return None

    def activate_license(self) -> None:
        p = self.body(); code = str(p.get("license_code") or p.get("device_api_key") or "").strip()
        if not code: raise ValueError("license_code is required")
        row = self._find_license(code)
        if row is None: self.send_json(401, {"detail": "Invalid license code"}); return
        self._activate(row, p, None)

    def activate_device(self, device_id: str) -> None:
        s = self.auth(); p = self.body()
        with connection() as con: row = con.execute("SELECT * FROM devices WHERE id = ?", (device_id,)).fetchone()
        if row is None: self.send_json(404, {"detail": "Device not found"}); return
        if s["role"] != "admin" and row["operator_id"] != s["operator_id"]: raise PermissionError("Device does not belong to this operator")
        self._activate(row, p, s)

    def _activate(self, row, p, session) -> None:
        phone = str(p.get("phone_device_id") or row["phone_device_id"]).strip(); esp = str(p.get("esp32_device_id") or row["esp32_device_id"] or "").strip()
        with connection() as con:
            conflict = con.execute("SELECT id FROM devices WHERE (phone_device_id = ? OR (? <> '' AND esp32_device_id = ?)) AND id <> ?", (phone, esp, esp, row["id"])).fetchone()
            if conflict: self.send_json(409, {"detail": "Scanner is already assigned to another device; reassignment is not allowed"}); return
            con.execute("UPDATE devices SET phone_device_id = ?, esp32_device_id = COALESCE(NULLIF(?, ''), esp32_device_id), last_seen_at = ? WHERE id = ?", (phone, esp, now(), row["id"]))
            con.execute("UPDATE operators SET active_device_id = ? WHERE id = ?", (row["id"], row["operator_id"]))
        self.send_json(200, {"status": "activated", "device_id": row["id"], "operator_id": row["operator_id"], "phone_device_id": phone, "esp32_device_id": esp})

    def find_device(self, phone_id: str):
        key = self.headers.get("X-Device-Api-Key", "")
        with connection() as con: row = con.execute("SELECT * FROM devices WHERE phone_device_id = ?", (phone_id,)).fetchone()
        if row is None: raise ValueError("Device is not registered")
        if not key or not valid_password(key, row["api_key_hash"]): raise PermissionError("Invalid or missing X-Device-Api-Key")
        return row

    def sync(self) -> None:
        p = self.body(); phone = str(p.get("phone_device_id") or "").strip()
        if not phone: raise ValueError("phone_device_id is required")
        device = self.find_device(phone); received = now(); sessions = p.get("sessions", [])
        if not isinstance(sessions, list) or len(sessions) > 1000: raise ValueError("sessions must be a list with at most 1000 entries")
        with connection() as con:
            con.execute("UPDATE devices SET esp32_device_id = COALESCE(NULLIF(?, ''), esp32_device_id), last_seen_at = ? WHERE id = ?", (str(p.get("esp32_device_id") or ""), received, device["id"]))
            for raw in sessions:
                x = clean_session(raw if isinstance(raw, dict) else {})
                con.execute("INSERT OR REPLACE INTO surveys VALUES(?,?,?,?,?,?,?,?)", (x["id"], device["id"], device["operator_id"], x["name"], x["scanMode"], x["startedAt"], received, json.dumps(x, separators=(",", ":"))))
        self.send_json(200, {"accepted": len(sessions), "received_at": received, "device_id": phone})

    def history(self, query: dict[str, list[str]]) -> None:
        s = self.auth(); get = lambda k: (query.get(k) or [""])[0].strip()
        operator_id, phone, esp, label = get("operator_id"), get("phone_device_id"), get("esp32_device_id"), get("label")
        if s["role"] != "admin": operator_id = s["operator_id"]
        try: limit = max(1, min(1000, int(get("limit") or 100)))
        except ValueError: limit = 100
        sql = "SELECT surveys.id,surveys.device_id,surveys.operator_id,surveys.name,surveys.scan_mode,surveys.started_at,surveys.received_at,surveys.payload_json FROM surveys JOIN devices ON devices.id=surveys.device_id WHERE 1=1"; args = []
        for col, val in (("surveys.operator_id", operator_id), ("devices.phone_device_id", phone), ("devices.esp32_device_id", esp), ("devices.label", label)):
            if val: sql += f" AND {col} = ?"; args.append(val)
        sql += " ORDER BY surveys.started_at DESC LIMIT ?"; args.append(limit)
        with connection() as con: rows = con.execute(sql, args).fetchall()
        out = []
        for row in rows:
            item = dict(row); item["payload"] = json.loads(item.pop("payload_json")); out.append(item)
        self.send_json(200, out)

    def get_survey(self, survey_id: str) -> None:
        s = self.auth()
        with connection() as con: row = con.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
        if row is None: self.send_json(404, {"detail": "Survey not found"}); return
        if s["role"] != "admin" and row["operator_id"] != s["operator_id"]: raise PermissionError("Survey does not belong to this operator")
        item = dict(row); item["payload"] = json.loads(item.pop("payload_json")); self.send_json(200, item)


def main() -> None:
    init_db(); print(f"FieldAtlas Backend v{VERSION} standalone mode", flush=True); print(f"Listening on http://{HOST}:{PORT}", flush=True)
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()


if __name__ == "__main__": main()
