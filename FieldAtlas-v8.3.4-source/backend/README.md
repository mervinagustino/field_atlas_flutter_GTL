# FieldAtlas backend v8.5.2

FieldAtlas now includes a **zero-dependency Windows mode**. It uses only Python standard-library modules: `http.server`, `sqlite3`, `hashlib`, and `json`. It does not install FastAPI, Pydantic, Rust, Visual Studio, or any other large application.

## Windows installation without Rust or extra applications

1. Keep Python 3.11 or newer installed. Python 3.15 is supported.
2. Double-click `install.bat`.
3. Wait for **INSTALLATION SUCCESSFUL - NO EXTRA APPLICATIONS REQUIRED**.
4. Answer `Y` to start the backend.
5. The script waits for `GET /health` and opens the dashboard when ready.

The reason the old installer failed was that Pydantic tried to compile `pydantic-core` through Rust because Python 3.15 did not have a compatible prebuilt wheel. The new normal Windows path does not run `pip install` at all.

`start.bat` prints these URLs:

- This computer: `http://127.0.0.1:8000/`
- Other devices on the same Wi-Fi/LAN: `http://YOUR-COMPUTER-LAN-IP:8000/`
- API docs summary: `/docs`

The phone must use the computer's LAN IP, not `127.0.0.1`. Keep the **FieldAtlas Backend Server** window open. If Windows Firewall asks, allow Python on **Private networks**.

The database is stored in `backend/data/fieldatlas.sqlite3`. The standalone server supports the same main routes used by the Android sync client:

- `GET /health`
- `POST /api/v1/register`
- `POST /api/v1/sync`
- `GET /api/v1/history?phone_device_id=...` or `?operator_id=...`
- `GET /api/v1/surveys/{survey_id}`
- `GET /docs`

The dashboard includes operator/device registration, history lookup, and 2D/3D canvas visualization.

## Android sync configuration

Register a phone device in the dashboard, save the returned device API key, then build the Android app with the computer's LAN IP:

```bash
flutter build apk --release \
  --dart-define=FIELDATLAS_BACKEND_URL=http://YOUR_COMPUTER_LAN_IP:8000 \
  # license is entered in the app after Bluetooth connection
```

The Android app sends the phone device ID and saved sessions in the background after license activation. Local saving remains available when the backend is offline.

## Optional FastAPI mode

`main.py`, `requirements.txt`, `install.sh`, and the original FastAPI tests remain available for Linux/macOS or production deployments. Windows users who want the smallest installation should use the standard-library mode described above.

## Backend-generated phone license flow

The registration form can leave **Phone device ID** blank. The backend generates an ID such as `fa-phone-xxxxxxxxxxxxxxxx` and returns it together with a one-time `license_code`.

After the Android app connects to the ESP32 over Bluetooth, open **SETTINGS → PHONE LICENSE / DEVICE ID → ACTIVATE BACKEND LICENSE** and paste that license code. The backend binds the generated phone ID to the connected ESP32 device ID. Later surveys use the saved license automatically for synchronization.

## Editable backend URL in the Android app

The release APK no longer needs a fixed LAN IP. After Bluetooth connection, open **SETTINGS → PHONE LICENSE / DEVICE ID → ACTIVATE BACKEND LICENSE**, enter the current backend URL such as `http://192.168.1.105:8000`, then paste the generated license code. The URL and license are stored locally and reused for later survey tracking.

## Production APK with hidden static backend URL

To hide the backend URL field from operators, build the production APK with:

```bash
flutter build apk --release \
  --dart-define=FIELDATLAS_BACKEND_URL=http://192.168.1.105:8000 \
  --dart-define=FIELDATLAS_LOCK_BACKEND_URL=true
```

The operator will see only the license code field after Bluetooth connection. The URL is hidden from the normal UI, but it is not a cryptographic secret because APK contents can be inspected. Keep license validation and authorization on the backend.

## v8.5.2 authentication and scanner management

The zero-dependency server seeds an administrator on first startup (`admin` / `123456`); change it immediately with `POST /api/v1/auth/change-password`. `POST /api/v1/auth/login` accepts the admin username or an operator username/email and returns an in-memory bearer token. Admins can create operators and view all devices; operators can view their own scanner list and add scanners with `POST /api/v1/devices`.

Each scanner/device receives its own one-time `license_code`/`device_api_key` and is identified by a label, phone device ID, and ESP32 ID. `POST /api/v1/devices/{id}/activate` or the legacy `POST /api/v1/licenses/activate` activates a scanner. Existing phone or ESP32 assignments cannot be silently reassigned: conflicts return HTTP 409. The legacy `X-Device-Api-Key` sync contract remains unchanged.

Authenticated history supports `operator_id`, `phone_device_id`, `esp32_device_id`, `label`, and `limit` filters. Existing databases are migrated automatically without dropping operators, devices, or surveys.
