# NAVIA — Accessible Indoor Navigation & Tactile Haptic Wearable

NAVIA is an indoor navigation system designed for visually impaired and wheelchair users in complex indoor environments such as hospitals and public buildings. It combines a **FastAPI + NetworkX** accessibility-constrained graph routing backend, a **Flutter** mobile client with **Google ML Kit OCR** sign anchoring and text-to-speech guidance, and **ESP32-C3** wearable firmware with dual-motor directional haptics and **VL53L0X** Time-of-Flight obstacle detection.

Selected for the **Vishwakarma Award (Maker Bhawan, IIT Indore)** — advanced to **Phase 3 (Prototype Stage)**.

---

## Problem Statement

Standard GPS navigation fails indoors, leaving visually impaired and mobility-restricted visitors dependent on sighted assistance inside large multi-story facilities such as hospitals, clinics, and campuses. Existing indoor positioning solutions often require expensive Bluetooth beacon grids or infrastructure overhauls, and rarely account for physical accessibility constraints such as stairwells or narrow doorways.

## Solution

NAVIA removes the need for heavy indoor beacon infrastructure by combining three layers:

1. **Camera-based sign anchoring (Mobile):** The Flutter app uses Google ML Kit OCR to recognize existing room and corridor signs (e.g., `MAIN ENTRANCE`, `ROOM 214`, `PHARMACY`) and resolve them to graph nodes.
2. **Accessibility-constrained routing (Backend):** A FastAPI + NetworkX engine dynamically prunes stairs and doorways narrower than the user's `min_door_width` before computing shortest paths with Dijkstra's algorithm and synthesizing relative turn vectors (`LEFT`, `RIGHT`, `STRAIGHT`, `ARRIVE`) plus BLE haptic commands (`L`, `R`, `F`, `S`).
3. **Tactile guidance and obstacle alerts (Wearable):** An ESP32-C3 wearable connected over BLE 5.0 delivers directional vibration pulses through NPN-switched motors and continuously polls a VL53L0X Time-of-Flight sensor to trigger immediate stop alerts for obstacles closer than 70 cm.

---

## Features

- **Accessibility-Constrained Pathfinding (`backend/`):** Weighted undirected multi-floor graph using NetworkX Dijkstra shortest path (`weight="distance_meters"`), dynamically filtering stairs and narrow passages based on `UserProfile`.
- **2D Turn-Vector Synthesis:** Computes planar bearing changes via cross/dot products (`> 35°` left, `< -35°` right, otherwise straight) and handles vertical floor transitions (`ELEVATOR_UP/DOWN`, `STAIRS_UP/DOWN`).
- **OCR Sign Anchoring & Voice Guidance (`mobile/`):** Real-time camera sign scanning via Google ML Kit OCR, high-contrast accessible HUD, and Text-to-Speech announcements with hazard interruption.
- **Offline Fallback & OTA Updates (`mobile/`):** Built-in offline fallback routes/nodes when network connectivity drops, plus an in-app Over-The-Air update checker (`UpdateService`) that checks GitHub Releases for newer `.apk` builds.
- **BLE Haptic & Proximity Firmware (`firmware/`):** Non-blocking `millis()` haptic state machine on ESP32-C3 SuperMini driving left/right vibration motors via NPN transistors, paired with 20 Hz VL53L0X ToF proximity polling and BLE notifications (`OBSTACLE:<mm>`).
- **Containerized Backend & Automated APK Builds (`deploy/`, `.github/workflows/`):** Multi-stage Docker build with health checks and a GitHub Actions workflow (`build-apk.yml`) for building release APKs.

---

## Technology Stack

| Layer | Technologies |
|---|---|
| **Backend** | Python 3.11+, FastAPI, Pydantic, NetworkX, Uvicorn, Pytest |
| **Mobile** | Flutter (Dart), Google ML Kit Text Recognition, Camera, FlutterBluePlus (BLE), FlutterTTS, HTTP |
| **Firmware** | C++ (Arduino / PlatformIO), ESP32-C3 SuperMini (RISC-V), BLE 5.0 GATT, VL53L0X ToF (I2C) |
| **Deployment & CI** | Docker (multi-stage), Docker Compose, Render, GitHub Actions |

---

## System Architecture

```mermaid
sequenceDiagram
    autonumber
    actor User as User (Visually Impaired / Wheelchair)
    participant Phone as Flutter Mobile App
    participant Camera as Camera + Google ML Kit OCR
    participant Backend as FastAPI + NetworkX Graph Engine
    participant Wearable as ESP32-C3 Wearable
    participant ToF as VL53L0X ToF Sensor

    User->>Phone: Selects "Room 214" (Wheelchair Mode ON)
    Camera->>Phone: Scans door sign "MAIN ENTRANCE"
    Phone->>Backend: POST /api/v1/route (start: MAIN ENTRANCE, dest: Room 214, wheelchair: true)
    Backend->>Backend: Prunes stairs & narrow doors, runs Dijkstra shortest path
    Backend-->>Phone: Route nodes + turn-by-turn steps + BLE commands (L/R/F/S)
    Phone->>Phone: TTS: "Proceed forward 10.0 meters towards Lobby Information Desk"
    Phone->>Wearable: BLE Write: 'L' / 'R' / 'S'
    Wearable->>User: Directional vibration pulses on Left/Right motor (GPIO 0 / 1)

    Note over Wearable,ToF: Continuous Proximity Detection (< 70 cm)
    ToF->>Wearable: Object detected at 450 mm
    Wearable->>Wearable: 3x Haptic Burst on Both Motors (GPIO 0 & 1)
    Wearable-->>Phone: BLE Notify: "OBSTACLE:450 mm"
    Phone->>Phone: TTS Alert: "Hazard! Obstacle detected ahead! Stop!"
```

---

## Project Structure

```text
NAVIA/
├── .github/workflows/
│   └── build-apk.yml                 # Automated Android release APK build
├── backend/                          # FastAPI Indoor Graph Routing Engine
│   ├── app/
│   │   ├── main.py                   # REST API endpoints (/health, /api/v1/buildings, /nodes, /route)
│   │   ├── models.py                 # Pydantic schemas (UserProfile, RouteRequest, RouteResponse)
│   │   ├── graph_engine.py           # NetworkX accessibility pruning, Dijkstra routing, turn synthesis
│   │   └── data/
│   │       └── building_mock.json    # Multi-story facility nodes & edge geometry
│   ├── tests/
│   │   └── test_router.py            # Pytest suite (routing, accessibility filtering, OCR aliases)
│   ├── .env.example                  # Backend environment variable template
│   ├── pytest.ini
│   └── requirements.txt
├── mobile/                           # Flutter Cross-Platform Mobile Client
│   ├── android/                      # Android Gradle config, permissions, MainActivity.kt
│   ├── lib/
│   │   ├── main.dart
│   │   ├── models/navigation_models.dart
│   │   ├── screens/
│   │   │   ├── navigation_screen.dart
│   │   │   └── ble_setup_screen.dart
│   │   ├── services/
│   │   │   ├── api_service.dart      # HTTP routing client + offline fallback
│   │   │   ├── ble_service.dart      # BLE GATT client for 'NAVIA-Wearable'
│   │   │   ├── tts_service.dart      # Audio guidance & hazard interruption
│   │   │   └── update_service.dart   # GitHub Releases OTA update checker
│   │   └── widgets/
│   │       ├── direction_hud.dart
│   │       └── camera_ocr_overlay.dart
│   └── pubspec.yaml
├── firmware/                         # ESP32-C3 SuperMini Embedded Firmware
│   ├── include/config.h              # Pin definitions, BLE UUIDs, ToF thresholds
│   ├── src/main.cpp                  # BLE GATT server, non-blocking haptic engine, ToF polling
│   ├── platformio.ini
│   └── README.md                     # NPN transistor switching & wiring details
├── deploy/
│   ├── Dockerfile                    # Multi-stage non-root Python 3.11 container
│   └── docker-compose.yml
├── LICENSE
└── README.md
```

---

## Installation

### 1. Backend (FastAPI)

```bash
cd backend
python -m pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

Run the backend test suite:

```bash
cd backend
python -m pytest
```

### 2. Backend via Docker

```bash
cd deploy
docker compose up -d --build
```

### 3. Mobile Client (Flutter)

Requires Flutter 3.19+ and Android SDK (minSdkVersion 24).

```bash
cd mobile
flutter pub get
flutter run
```

To point the mobile build at a custom backend URL:

```bash
flutter run --dart-define=NAVIA_API_URL=http://<YOUR_LOCAL_IP>:8000
```

### 4. Wearable Firmware (ESP32-C3 via PlatformIO)

Hardware pinout (see [firmware/README.md](firmware/README.md) for full NPN transistor wiring and flyback diode schematics):
- **GPIO 0:** Left Haptic Motor (via NPN transistor base + 1 kOhm resistor)
- **GPIO 1:** Right Haptic Motor (via NPN transistor base + 1 kOhm resistor)
- **GPIO 7 / GPIO 6:** VL53L0X I2C SDA / SCL

```bash
cd firmware
pio run --target upload
pio device monitor -b 115200
```

---

## Configuration

Copy `backend/.env.example` to `backend/.env` and configure as needed:

| Variable | Default | Description |
|---|---|---|
| `CORS_ORIGINS` | `*` | Comma-separated allowed CORS origins for the API |
| `BUILDING_DATA_PATH` | `backend/app/data/building_mock.json` | Optional path to a custom building graph JSON file |
| `ENVIRONMENT` | `development` | Container runtime environment (`development` / `production`) |
| `LOG_LEVEL` | `info` | Uvicorn log level |
| `PORT` | `8000` | Backend HTTP port |
| `WORKERS` | `2` | Worker count for Docker deployment |

For the mobile app, `NAVIA_API_URL` defaults to the deployed Render backend (`https://navia-ritk.onrender.com`) and can be overridden at build/run time via `--dart-define=NAVIA_API_URL=<url>`.

---

## Usage Examples

### Health Check

```bash
curl http://localhost:8000/health
```

```json
{
  "status": "healthy",
  "service": "NAVIA-Backend",
  "version": "1.0.0",
  "building_loaded": "campus_med_center"
}
```

### Calculate an Accessible Route (`POST /api/v1/route`)

```bash
curl -X POST http://localhost:8000/api/v1/route \
  -H "Content-Type: application/json" \
  -d '{
    "building_id": "campus_med_center",
    "start_node_id": "MAIN ENTRANCE",
    "destination_label": "Room 214",
    "user_profile": {
      "wheelchair_user": true,
      "visually_impaired": true,
      "min_door_width": 0.9,
      "avoid_stairs": true,
      "walking_speed_mps": 0.9
    }
  }'
```

Response excerpt:

```json
{
  "building_id": "campus_med_center",
  "start_node_id": "L1_ENTRANCE",
  "destination_node_id": "L2_ROOM_214",
  "destination_label": "Room 214 - Radiology Lab",
  "total_distance_meters": 54.0,
  "estimated_time_seconds": 60,
  "accessible": true,
  "route_nodes": [
    "L1_ENTRANCE",
    "L1_LOBBY",
    "L1_ELEVATOR",
    "L2_ELEVATOR",
    "L2_LOBBY",
    "L2_CORR_E",
    "L2_ROOM_214"
  ]
}
```

---

## Live Deployment & Demo

- **Backend API (Render):** `https://navia-ritk.onrender.com/health` (Interactive Swagger docs at `/docs`)
- **Android APK:** Built automatically via GitHub Actions (`.github/workflows/build-apk.yml`)
- *Screenshots and physical wearable demo videos will be added as Phase 3 hardware integration completes.*

---

## Current Project Status

- **Backend routing API & test suite:** Implemented, verified with `pytest` (8/8 tests passing), containerized, and deployed on Render.
- **Flutter mobile application:** Implemented with OCR sign recognition, TTS voice guidance, BLE GATT communication, offline fallback, and GitHub Releases OTA update checking.
- **ESP32-C3 haptic wearable:** Firmware implemented (`firmware/src/main.cpp`); physical hardware assembly, enclosure prototyping, and hospital-environment field testing are currently in progress under **Vishwakarma Award Phase 3 (IIT Indore)**.

---

## Future Improvements

- Add **A\*** heuristic pathfinding support alongside Dijkstra for large multi-building floor plans.
- Support multiple building maps loaded dynamically from persistent storage or an admin map editor.
- Replace the BLE disconnect `delay(500)` in `firmware/src/main.cpp` with a non-blocking state timer.
- Add backend `pytest` execution to GitHub Actions CI.
- Conduct real-world hospital corridor trials with visually impaired testers and refine haptic pulse patterns.

---

## Contributing

Contributions and feedback are welcome. Open an issue to discuss bugs, accessibility improvements, or new building map formats before submitting a pull request. Run `python -m pytest` inside `backend/` before opening a PR.

---

## License

This project is licensed under the [MIT License](LICENSE).
