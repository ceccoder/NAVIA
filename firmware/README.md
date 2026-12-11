# NAVIA Wearable Firmware (ESP32-WROOM-32)

Firmware for the NAVIA tactile navigation wearable powered by a standard **ESP32-WROOM-32 DevKit (`ESP32 Dev Module`)** mounted on a breadboard, powered via a 5V USB power bank over a shared common `GND` rail.

Upon power-up, the firmware runs a **120 ms confirmation buzz and LED flash** on `GPIO 18` before starting BLE advertising as `NAVIA-Wearable`.

---

## Hardware Pinout & Wiring Specifications

### 1. Pin Assignment Table

| Function | ESP32 Pin | Peripheral Component | Notes |
|---|---|---|---|
| **Single Haptic Motor + Red LED** | `D18` (`GPIO 18`) | BC547 NPN base (1 kΩ) + parallel Red LED (220 Ω) | Motor powered from `3V3`, protected by `1N4007` flyback diode |
| **Ultrasonic TRIG** | `D19` (`GPIO 19`) | HC-SR04 Trigger | 10 µs trigger pulse every `60 ms` (~16.7 Hz) |
| **Ultrasonic ECHO** | `D21` (`GPIO 21`) | HC-SR04 Echo via 1 kΩ / 2 kΩ (or 2.2 kΩ) divider | Steps 5V ECHO output down to ~3.3V safe logic |
| **HC-SR04 VCC** | `VIN` (5V) | HC-SR04 supply | 5V from USB power bank |
| **Motor VCC** | `3V3` | 3V coin vibration motor positive lead | Regulated 3.3V from ESP32 DevKit |
| **Ground** | `GND` | Shared common ground rail | Common `GND` across ESP32, BC547 emitter, LED, and HC-SR04 |

---

### 2. Finalized Breadboard Circuit Diagram

```
                 +3.3V (3V3)
                      |
                      +--------------+
                      |              |
                   +------+          |
                   | Coin |      [ 1N4007 ]  Flyback Diode
                   | Motor|      (Cathode to +3.3V)
                   +------+          |
                      |              |
                      +--------------+
                      |
                 Collector
                    /
GPIO 18 (D18) --+--[ 1kΩ ]--- Base (BC547 NPN)
                |   \
                |  Emitter --> GND
                |
                +---[ 220Ω ]---►|--- GND   (Parallel Red Indicator LED)


HC-SR04 (Powered from VIN 5V & GND):
  TRIG  <--------------------- GPIO 19 (D19)
  ECHO  ----[ 1kΩ ]----+-----> GPIO 21 (D21)  (~3.3V stepped down)
                       |
                    [ 2kΩ ]  (or 2.2kΩ)
                       |
                      GND
```

> **Why BC547 NPN Switching + Parallel Red LED?**
> Coin vibration motors draw surge currents well above an ESP32 GPIO pin's safe output limit. Low-side switching through a BC547 NPN transistor with a `1N4007` flyback diode protects `GPIO 18` from overcurrent and inductive kickback, while the parallel Red LED (`220 Ω`) mirrors every haptic pulse visually for live testing and demos.

---

## 3. BLE GATT Protocol & Timing Contract

- **Device Name**: `NAVIA-Wearable`
- **Service UUID**: `4fafc201-1fb5-459e-8fcc-c5c9c331914b`
- **RX Characteristic (`Write` / `WriteNR` — App → ESP32)**: `beb5483e-36e1-4688-b7f5-ea07361b26a8`
  - `'L'` — **Turn Left**: 1 crisp pulse (`250 ms` ON)
  - `'R'` — **Turn Right**: 2 distinct pulses (`200 ms` ON, `120 ms` OFF)
  - `'A'` — **Arrived**: 1 long continuous pulse (`700 ms` ON)
  - `'S'` — **Emergency Stop / Hazard**: 4 rapid warning pulses (`90 ms` ON, `70 ms` OFF)
  - `'F'` — **Proceed Forward**: Logged over Serial without actuating motor or LED
- **TX Characteristic (`Read` / `Notify` — ESP32 → App)**: `beb5483f-36e1-4688-b7f5-ea07361b26a8`
  - HC-SR04 polled every `60 ms` (`>= 2.0 cm` valid minimum, `< 80.0 cm` safety override threshold, `1200 ms` alert debounce).
  - When an obstacle is detected between `2 cm` and `80 cm`, the firmware locally overrides queued navigation cues with `'S'` and emits `OBSTACLE:<distance> cm` (e.g. `OBSTACLE:45 cm`).

---

## 4. Building and Flashing

### Using Arduino IDE (ESP32 Core 4.x `<BLE.h>`)
1. Open [navia_wearable.ino](file:///c:/Users/LENOVO/Documents/NAVIA/firmware/navia_wearable/navia_wearable.ino) in Arduino IDE (`config.h` loads automatically as a second tab).
2. Ensure **esp32 by Espressif Systems** (`4.x`) is installed via **Boards Manager**.
3. Select **Tools → Board → esp32 → ESP32 Dev Module** and your COM port.
4. Click **Upload**, then open **Serial Monitor** at `115200` baud.

### Using PlatformIO
```bash
cd firmware
pio run --target upload
pio device monitor -b 115200
```
