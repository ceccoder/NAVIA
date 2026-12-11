# NAVIA — Accessible Indoor Navigation & Tactile Haptic Wearable

[![Python](https://img.shields.io/badge/Python-3.11%20%7C%203.13-3776AB?logo=python&logoColor=white)](https://fastapi.tiangolo.com)
[![FastAPI](https://img.shields.io/badge/FastAPI-0.115+-009688?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com)
[![NetworkX](https://img.shields.io/badge/NetworkX-3.2+-blue)](https://networkx.org)
[![Flutter](https://img.shields.io/badge/Flutter-3.19+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![ESP32](https://img.shields.io/badge/ESP32--WROOM--32-DevKit%20BLE-E7352C?logo=espressif&logoColor=white)](https://espressif.com)
[![Docker](https://img.shields.io/badge/Docker-Multi--Stage-2496ED?logo=docker&logoColor=white)](https://docker.com)

**NAVIA** is an end-to-end indoor navigation platform designed for visually impaired and wheelchair users in complex indoor environments such as hospitals, campuses, and public buildings. It fuses **computer vision sign recognition (Google ML Kit OCR)** and **hands-free voice navigation** on mobile devices, **accessibility-constrained graph pathfinding (FastAPI + NetworkX)** in the cloud, and **single-motor tactile haptics with a parallel Red indicator LED and HC-SR04 ultrasonic obstacle sensing (`ESP32-WROOM-32` + `HC-SR04`)** on a breadboard/USB-power-bank wearable.

Selected for the **Vishwakarma Award (Maker Bhawan, IIT Indore)** — advanced to **Phase 3 (Prototype Stage)**.

---

## Problem Statement

Standard GPS navigation fails indoors, leaving visually impaired and mobility-restricted visitors dependent on sighted assistance inside large multi-story facilities such as hospitals, clinics, and campuses. Existing indoor positioning solutions often require expensive Bluetooth beacon grids or infrastructure overhauls, and rarely account for physical accessibility constraints such as stairwells or narrow doorways.

## Solution

NAVIA removes the need for heavy indoor beacon infrastructure by combining three layers:

1. **Camera-based sign anchoring & voice control (Mobile):** The Flutter app uses Google ML Kit OCR to recognize existing room and corridor signs (e.g., `MAIN ENTRANCE`, `ROOM 214`, `PHARMACY`) and resolve them to graph nodes, alongside hands-free `speech_to_text` voice navigation and TTS guidance.
2. **Accessibility-constrained routing (Backend):** A FastAPI + NetworkX engine dynamically prunes stairs and doorways narrower than the user's `min_door_width` before computing shortest paths with Dijkstra's algorithm and synthesizing relative turn vectors (`LEFT`, `RIGHT`, `STRAIGHT`, `ARRIVE`) plus BLE haptic commands (`L`, `R`, `F`, `A`).
3. **Tactile guidance and ultrasonic safety override (Wearable):** An `ESP32-WROOM-32` DevKit wearable connected over BLE delivers distinct tactile pulse patterns through a BC547 NPN-switched 3V coin motor (mirrored visually by a parallel Red LED on `GPIO 18`) and polls an HC-SR04 ultrasonic sensor every `60 ms` to trigger immediate stop alerts for obstacles closer than `80 cm`.

---

## Features

- **Accessibility-Constrained Pathfinding (`backend/`):** Weighted undirected multi-floor graph using NetworkX Dijkstra shortest path (`weight="distance_meters"`), dynamically filtering stairs and narrow passages based on `UserProfile`. Includes both the sample medical center topology (`building_mock.json`) and a real-scale IFC-derived Civil Engineering Department topology (`civil_department_cec.json`).
- **2D Turn-Vector Synthesis:** Computes planar bearing changes via cross/dot products (`> 35°` left, `< -35°` right, otherwise straight) and handles vertical floor transitions (`ELEVATOR_UP/DOWN`, `STAIRS_UP/DOWN`) and arrival (`ARRIVE` → `'A'`).
- **OCR Sign Anchoring, Voice Commands & TTS (`mobile/`):** Real-time camera sign scanning via Google ML Kit OCR, hands-free voice command recognition (`speech_to_text`), high-contrast accessible HUD (`>= 48dp` touch targets), and Text-to-Speech announcements with hazard interruption.
- **Two-Way BLE Sync & Verification Panel (`mobile/`):** Background auto-reconnect for `NAVIA-Wearable`, outgoing navigation cue pausing synchronized with `< 80 cm` TX `OBSTACLE` alerts (`1.5 s` auto-clear), and a collapsible **"Haptic & Sensor Test Panel"** for live testing (`L`, `R`, `A`, `S`, `F`).
- **Offline Fallback & OTA Updates (`mobile/`):** Built-in offline fallback routes/nodes when network connectivity drops, plus an in-app Over-The-Air update checker (`UpdateService`) that checks GitHub Releases for newer `.apk` builds.
- **Non-Blocking BLE Haptic & Ultrasonic Firmware (`firmware/`):** Non-blocking `millis()` haptic state machine on `ESP32-WROOM-32` driving a single coin motor + parallel Red LED (`D18` / `GPIO 18`), paired with `60 ms` (~16.7 Hz) HC-SR04 polling (`D19` TRIG / `D21` ECHO) and `OBSTACLE:<distance> cm` notifications.
- **Containerized Backend & Automated APK Builds (`deploy/`, `.github/workflows/`):** Multi-stage Docker build with health checks and a GitHub Actions workflow (`build-apk.yml`) for building release APKs.

---

## Technology Stack

| Layer | Technologies |
|---|---|
| **Backend** | Python 3.11+, FastAPI, Pydantic, NetworkX, Uvicorn, Pytest |
| **Mobile** | Flutter (Dart), Google ML Kit Text Recognition, Camera, FlutterBluePlus (BLE), FlutterTTS, SpeechToText, HTTP |
| **Firmware** | C++ (Arduino Core 4.x `<BLE.h>` / PlatformIO), `ESP32-WROOM-32` DevKit, BLE GATT, HC-SR04 Ultrasonic, BC547 NPN + 1N4007 + Red LED |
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
    participant Wearable as ESP32-WROOM-32 Wearable
    participant Ultrasonic as HC-SR04 Ultrasonic Sensor

    User->>Phone: Selects "Room 214" (Wheelchair Mode ON)
    Camera->>Phone: Scans door sign "MAIN ENTRANCE"
    Phone->>Backend: POST /api/v1/route (start: ENTRANCE, dest: Room 214, wheelchair: true)
    Backend->>Backend: Prunes stairs & narrow doors, runs Dijkstra shortest path
    Backend-->>Phone: Route: [Entrance -> Lobby -> Elevator -> L2 -> Room 214] + Steps
    Phone->>Phone: TTS: "Proceed forward 10.0 meters into main lobby"
    Phone->>Wearable: BLE Write: 'F' (Forward - logged only)

    Note over Phone,Wearable: Turn Negotiation
    Phone->>Phone: Step 2: "Turn left towards Elevator Bank"
    Phone->>Wearable: BLE Write: 'L' (1 crisp pulse, 250 ms)
    Wearable->>User: Single motor buzz + parallel Red LED flash (GPIO 18)

    Note over Wearable,Ultrasonic: Proximity Obstacle Detection (< 80 cm)
    Ultrasonic->>Wearable: Object detected at 45 cm
    Wearable->>Wearable: Override nav cues + 4x rapid warning bursts (GPIO 18)
    Wearable-->>Phone: BLE Notify: "OBSTACLE:45 cm"
    Phone->>Phone: Pause outgoing nav writes + TTS: "Obstacle ahead, 45 centimeters"
```

---

## Project Structure

```text
NAVIA/
├── .github/workflows/
│   └── build-apk.yml                     # Automated Android release APK build
├── backend/                              # FastAPI Indoor Graph Routing Engine
│   ├── app/
│   │   ├── main.py                       # REST API endpoints (/health, /api/v1/buildings, /nodes, /route)
│   │   ├── models.py                     # Pydantic schemas (UserProfile, RouteRequest, RouteResponse)
│   │   ├── graph_engine.py               # NetworkX accessibility pruning, Dijkstra routing, turn synthesis
│   │   └── data/
│   │       ├── building_mock.json        # Multi-story medical facility nodes & edge geometry
│   │       └── civil_department_cec.json # IFC-derived 3-floor Civil Dept graph
│   ├── tests/
│   │   ├── __init__.py
│   │   └── test_router.py                # Pytest suite (routing, accessibility filtering, OCR aliases)
│   ├── .env.example                      # Backend environment variable template
│   ├── pytest.ini
│   └── requirements.txt
├── mobile/                               # Flutter Cross-Platform Mobile Client
│   ├── android/                          # Android Gradle 8.7 / AGP 8.3.2 config, permissions, MainActivity.kt
│   ├── lib/
│   │   ├── main.dart                     # Theme and app initialization
│   │   ├── config/
│   │   │   └── hardware_config.dart      # BLE UUIDs, ASCII commands, 80 cm threshold & D18/D19/D21 pins
│   │   ├── models/
│   │   │   └── navigation_models.dart
│   │   ├── services/
│   │   │   ├── ble/
│   │   │   │   └── ble_service.dart      # Two-way BLE GATT client, auto-reconnect & safety override
│   │   │   ├── navigation/
│   │   │   │   ├── api_service.dart      # HTTP routing client + offline fallback
│   │   │   │   └── navigation_cue_dispatcher.dart # Deduplicated L/R/F/A cue emitter
│   │   │   ├── tts_service.dart          # Audio guidance & hazard interruption
│   │   │   ├── update_service.dart       # GitHub Releases OTA update checker
│   │   │   └── voice_command_service.dart # Hands-free speech navigation
│   │   ├── components/
│   │   │   ├── direction_hud.dart        # High-contrast turn HUD & < 80 cm obstacle alert banner
│   │   │   ├── haptic_test_panel.dart    # Collapsible L/R/A/S/F verification & telemetry panel
│   │   │   └── camera_ocr_overlay.dart   # Viewfinder targeting reticle & sign badges
│   │   └── screens/
│   │       ├── navigation_screen.dart    # Core screen: OCR + Voice + Two-Way Haptic sync
│   │       └── ble_setup_screen.dart     # Pairing, hardware profile card & haptic tests
│   └── pubspec.yaml
├── firmware/                             # ESP32-WROOM-32 Embedded Firmware
│   ├── include/config.h                  # Pin definitions (D18/D19/D21), BLE UUIDs, 80 cm threshold
│   ├── navia_wearable/                   # Arduino IDE sketch (navia_wearable.ino + config.h)
│   ├── src/main.cpp                      # BLE GATT server, non-blocking haptic engine, HC-SR04 polling
│   ├── platformio.ini                    # PlatformIO environment (esp32dev)
│   └── README.md                         # BC547 NPN, parallel Red LED & HC-SR04 wiring schematics
├── deploy/
│   ├── Dockerfile                        # Multi-stage non-root Python 3.11 container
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

Requires Flutter 3.19+ and Android SDK (`minSdkVersion 24`).

- **BLE Command Contract (`NAVIA-Wearable` RX `beb5483e-...`)**:
  - `'L'`: Turn Left — 1 crisp pulse (`250 ms` ON)
  - `'R'`: Turn Right — 2 distinct pulses (`200 ms` ON / `120 ms` OFF)
  - `'A'`: Arrived — 1 long continuous pulse (`700 ms` ON)
  - `'S'`: Emergency Stop / Hazard — 4 rapid warning pulses (`90 ms` ON / `70 ms` OFF)
  - `'F'`: Proceed Forward — logged on ESP32 without actuating the motor/LED
- **Ultrasonic Safety Sync (TX `beb5483f-...`)**: When the wearable emits `OBSTACLE:<distance> cm` (`< 80 cm`), the app pauses outgoing navigation cues, shows a high-priority banner, and triggers urgent TTS (`"Obstacle ahead, <distance> centimeters"`), auto-clearing after `1.5 s`.

```bash
cd mobile
flutter pub get
flutter run
```

To point the mobile build at a custom backend URL:

```bash
flutter run --dart-define=NAVIA_API_URL=http://<YOUR_LOCAL_IP>:8000
```

### 4. Wearable Firmware (`ESP32-WROOM-32`)

Powered by a 5V USB power bank on a shared common `GND` rail (see [firmware/README.md](firmware/README.md) for full BC547 NPN, `1N4007` flyback diode, parallel Red LED, and HC-SR04 voltage-divider schematics):

- **`D18` (`GPIO 18`):** Single 3V coin vibration motor (on `3V3` via **BC547 NPN** + `1 kΩ` base resistor + `1N4007` diode) + parallel **Red LED** (`220 Ω` resistor to `GND`)
- **`D19` (`GPIO 19`):** HC-SR04 Ultrasonic `TRIG`
- **`D21` (`GPIO 21`):** HC-SR04 Ultrasonic `ECHO` (via `1 kΩ / 2 kΩ` resistive divider stepping 5V down to ~3.3V)

**Arduino IDE (ESP32 Core 4.x):** Open `firmware/navia_wearable/navia_wearable.ino`, select **ESP32 Dev Module**, and upload.

**PlatformIO:**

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

- **Backend routing API & test suite:** Implemented, verified with `pytest` (10/10 tests passing, including IFC-derived `civil_department_cec.json`), containerized, and deployed on Render.
- **Flutter mobile application:** Implemented with OCR sign recognition, TTS voice guidance, voice command navigation, two-way BLE GATT sync with auto-reconnect, collapsible Haptic & Sensor Test Panel, offline fallback, and GitHub Releases OTA update checking.
- **ESP32-WROOM-32 haptic wearable:** Non-blocking firmware (`firmware/navia_wearable/navia_wearable.ino` & `firmware/src/main.cpp`) flashed and verified with single coin motor + parallel Red LED (`D18`) and HC-SR04 ultrasonic `< 80 cm` safety override (`D19`/`D21`); physical breadboard testing and field trials are underway under **Vishwakarma Award Phase 3 (IIT Indore)**.

---

## Engineering Principles & Future Improvements

- **Zero-Blocking Architecture:** ESP32-WROOM-32 firmware enforces non-blocking `millis()` state transitions for haptic pulse patterns (`L`, `R`, `A`, `S`) alongside `60 ms` (~16.7 Hz) HC-SR04 polling and continuous BLE communication.
- **Fail-Safe Transistor Actuation:** BC547 NPN low-side switching with a `1N4007` flyback diode isolates `GPIO 18` from coin motor surge currents and back-EMF spikes.
- **Next Steps:**
  - Add **A\*** heuristic pathfinding support alongside Dijkstra for large multi-building floor plans.
  - Support dynamic multi-building selection from persistent storage or an admin map editor.
  - Add backend `pytest` and `flutter analyze` steps to GitHub Actions CI.
  - Conduct real-world corridor trials with visually impaired testers and refine tactile pulse timings.

---

## Contributing

Contributions and feedback are welcome. Open an issue to discuss bugs, accessibility improvements, or new building map formats before submitting a pull request. Run `python -m pytest` inside `backend/` before opening a PR.

---

## License

This project is licensed under the [MIT License](LICENSE).
