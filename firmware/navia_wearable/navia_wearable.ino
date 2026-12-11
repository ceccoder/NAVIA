/**
 * NAVIA Wearable Firmware (Arduino IDE Sketch - ESP32 Core 4.x)
 * Target: ESP32-WROOM-32 (ESP32 Dev Module, ISM 2.4GHz 802.11 b/g/n + BLE)
 * Peripherals: Single NPN-switched Haptic Motor & HC-SR04 Ultrasonic Sensor
 * Protocols: BLE GATT Server (<BLE.h>) & Digital Trig/Echo
 */

#include <Arduino.h>
#include <BLE.h>
#include <ctype.h>

#include "config.h"

// ==========================================
// GLOBALS & OBJECT INSTANCES
// ==========================================
BLEServer bleServer;
BLECharacteristic rxChar;
BLECharacteristic txChar;
volatile bool deviceConnected = false;
bool oldDeviceConnected = false;
volatile char pendingBleCommand = 0;
bool pendingAdvertisingRestart = false;
uint32_t disconnectTimeMs = 0;
bool obstacleOverrideActive = false;

// ==========================================
// NON-BLOCKING SINGLE-MOTOR HAPTIC ENGINE
// ==========================================
struct HapticEngine {
    bool active;
    bool isHazard;
    uint8_t totalCycles;
    uint8_t currentCycle;
    bool isHigh;
    uint32_t onDurationMs;
    uint32_t offDurationMs;
    uint32_t lastTransitionMs;
} haptics = {false, false, 0, 0, false, 0, 0, 0};

void triggerHapticPattern(char cmd) {
    // Pull motor LOW first so overlapping commands reset cleanly
    digitalWrite(HAPTIC_MOTOR_PIN, LOW);

    haptics.active = true;
    haptics.isHazard = false;
    haptics.isHigh = true;
    haptics.currentCycle = 0;
    haptics.lastTransitionMs = millis();

    switch (cmd) {
        case 'L': // Turn Left: 1 crisp pulse
            haptics.onDurationMs = 250;
            haptics.offDurationMs = 100;
            haptics.totalCycles = 1;
            Serial.println("[HAPTIC] Left Turn - 1 pulse");
            break;

        case 'R': // Turn Right: 2 distinct pulses
            haptics.onDurationMs = 200;
            haptics.offDurationMs = 120;
            haptics.totalCycles = 2;
            Serial.println("[HAPTIC] Right Turn - 2 pulses");
            break;

        case 'A': // Arrival: 1 long continuous pulse
            haptics.onDurationMs = 700;
            haptics.offDurationMs = 100;
            haptics.totalCycles = 1;
            Serial.println("[HAPTIC] Arrival - 1 long pulse");
            break;

        case 'S': // Obstacle / Emergency Stop: rapid warning bursts
        default:
            haptics.isHazard = true;
            haptics.onDurationMs = 90;
            haptics.offDurationMs = 70;
            haptics.totalCycles = 4;
            Serial.println("[HAPTIC] HAZARD / STOP - 4 rapid warning pulses");
            break;
    }

    // Apply initial HIGH state via NPN transistor base
    digitalWrite(HAPTIC_MOTOR_PIN, HIGH);
}

void updateHaptics() {
    if (!haptics.active) return;

    uint32_t now = millis();
    uint32_t elapsed = now - haptics.lastTransitionMs;

    if (haptics.isHigh && elapsed >= haptics.onDurationMs) {
        // Transition from ON to OFF
        digitalWrite(HAPTIC_MOTOR_PIN, LOW);
        haptics.isHigh = false;
        haptics.lastTransitionMs = now;
        haptics.currentCycle++;

        if (haptics.currentCycle >= haptics.totalCycles) {
            haptics.active = false;
            haptics.isHazard = false;
        }
    } else if (!haptics.isHigh && elapsed >= haptics.offDurationMs) {
        // Transition from OFF to ON for next cycle
        digitalWrite(HAPTIC_MOTOR_PIN, HIGH);
        haptics.isHigh = true;
        haptics.lastTransitionMs = now;
    }
}

// ==========================================
// HC-SR04 ULTRASONIC DISTANCE MEASUREMENT
// ==========================================
float readUltrasonicDistanceCm() {
    // Ensure clean LOW before 10us trigger pulse
    digitalWrite(ULTRASONIC_TRIG_PIN, LOW);
    delayMicroseconds(2);
    digitalWrite(ULTRASONIC_TRIG_PIN, HIGH);
    delayMicroseconds(10);
    digitalWrite(ULTRASONIC_TRIG_PIN, LOW);

    // Measure echo pulse width with bounded timeout to keep loop responsive
    unsigned long durationUs = pulseIn(ULTRASONIC_ECHO_PIN, HIGH, ULTRASONIC_TIMEOUT_US);
    if (durationUs == 0) {
        return -1.0f; // Out of range / no echo received
    }

    // Distance (cm) = (duration_us * speed_of_sound_cm_per_us) / 2
    return (durationUs * 0.0343f) / 2.0f;
}

// ==========================================
// HARDWARE INITIALIZATION
// ==========================================
void setup() {
    // Hardware UART Serial initialization
    Serial.begin(115200);
    delay(1000);
    Serial.println("\n==========================================");
    Serial.println("  NAVIA Wearable Controller v2.0.0        ");
    Serial.println("  ESP32-WROOM-32 + BLE + HC-SR04 + Haptic ");
    Serial.println("==========================================");

    // 1. Configure Single Haptic Motor Output (NPN switching logic)
    pinMode(HAPTIC_MOTOR_PIN, OUTPUT);
    digitalWrite(HAPTIC_MOTOR_PIN, LOW);

    // Brief power-on confirmation pulse
    digitalWrite(HAPTIC_MOTOR_PIN, HIGH);
    delay(120);
    digitalWrite(HAPTIC_MOTOR_PIN, LOW);

    // 2. Configure HC-SR04 Ultrasonic Sensor pins
    pinMode(ULTRASONIC_TRIG_PIN, OUTPUT);
    pinMode(ULTRASONIC_ECHO_PIN, INPUT);
    digitalWrite(ULTRASONIC_TRIG_PIN, LOW);
    Serial.printf(
        "[OK] HC-SR04 Ultrasonic initialized (TRIG=GPIO%d, ECHO=GPIO%d, Threshold=%.0f cm)\n",
        ULTRASONIC_TRIG_PIN,
        ULTRASONIC_ECHO_PIN,
        OBSTACLE_THRESHOLD_CM
    );

    // 3. Initialize BLE GATT Server (ESP32 Arduino Core 4.x API)
    BTStatus initStatus = BLE.begin(BLE_DEVICE_NAME);
    if (!initStatus) {
        Serial.printf("[ERROR] BLE init failed: %s\n", initStatus.toString());
        return;
    }

    bleServer = BLE.createServer();
    if (!bleServer) {
        Serial.println("[ERROR] Failed to create BLE server");
        return;
    }

    bleServer.onConnect([](BLEServer s, const BLEConnInfo &conn) {
        deviceConnected = true;
        Serial.printf("[BLE] Mobile client connected: %s\n", conn.getAddress().toString().c_str());
    });

    bleServer.onDisconnect([](BLEServer s, const BLEConnInfo &conn, uint8_t reason) {
        deviceConnected = false;
        Serial.printf("[BLE] Mobile client disconnected (reason 0x%02X)\n", reason);
    });

    const BLEUUID serviceUuid(SERVICE_UUID);
    BLEService svc = bleServer.createService(serviceUuid);
    if (!svc) {
        Serial.println("[ERROR] Failed to create BLE service");
        return;
    }

    // RX Characteristic (Mobile Phone -> ESP32 Commands: 'L', 'R', 'A', 'S', 'F')
    rxChar = svc.createCharacteristic(
        BLEUUID(CHARACTERISTIC_UUID_RX),
        BLEProperty::Write | BLEProperty::WriteNR,
        BLEPermission::WriteOpen
    );
    rxChar.onWrite([](BLECharacteristic c, const BLEConnInfo &conn) {
        String rxValue = c.getStringValue();
        if (rxValue.length() > 0) {
            char command = toupper(static_cast<unsigned char>(rxValue[0]));
            Serial.printf("[BLE RX] Received Command: '%c'\n", command);

            if (command == 'L' || command == 'R' || command == 'A' || command == 'S') {
                pendingBleCommand = command;
            } else if (command == 'F') {
                Serial.println("[BLE RX] Proceed forward (no turn actuation)");
            } else {
                Serial.printf("[BLE RX] Unknown command byte: '%c'\n", command);
            }
        }
    });

    // TX Characteristic (ESP32 -> Mobile Phone: Proximity & Obstacle Alerts)
    txChar = svc.createCharacteristic(
        BLEUUID(CHARACTERISTIC_UUID_TX),
        BLEProperty::Read | BLEProperty::Notify,
        BLEPermission::ReadOpen
    );

    BTStatus startStatus = bleServer.start();
    if (!startStatus) {
        Serial.printf("[ERROR] BLE server start failed: %s\n", startStatus.toString());
        return;
    }

    BLEAdvertising adv = BLE.getAdvertising();
    adv.addServiceUUID(serviceUuid);
    BTStatus advStatus = adv.start();
    if (!advStatus) {
        Serial.printf("[ERROR] BLE advertising start failed: %s\n", advStatus.toString());
        return;
    }

    Serial.println("[OK] BLE Advertising started as 'NAVIA-Wearable'");
}

// ==========================================
// NON-BLOCKING MAIN LOOP
// ==========================================
void loop() {
    uint32_t currentMillis = millis();
    static uint32_t lastUltrasonicCheck = 0;
    static uint32_t lastHazardAlertTime = 0;

    // 1. Poll HC-SR04 ultrasonic sensor (Safety always has highest priority)
    if (currentMillis - lastUltrasonicCheck >= ULTRASONIC_POLL_INTERVAL_MS) {
        lastUltrasonicCheck = currentMillis;

        float distanceCm = readUltrasonicDistanceCm();

        if (distanceCm >= MIN_VALID_DISTANCE_CM && distanceCm < OBSTACLE_THRESHOLD_CM) {
            // Obstacle closer than 80 cm — override navigation!
            obstacleOverrideActive = true;
            pendingBleCommand = 0; // Discard queued nav cues while hazard is active

            if (currentMillis - lastHazardAlertTime >= HAZARD_DEBOUNCE_MS) {
                lastHazardAlertTime = currentMillis;
                Serial.printf(
                    "[PROXIMITY ALERT] Obstacle detected at %.1f cm (< %.0f cm)!\n",
                    distanceCm,
                    OBSTACLE_THRESHOLD_CM
                );

                // A) Immediately override with rapid warning pulse
                triggerHapticPattern('S');

                // B) Notify connected mobile application over BLE
                if (deviceConnected && txChar) {
                    char alertBuffer[32];
                    snprintf(alertBuffer, sizeof(alertBuffer), "OBSTACLE:%.0f cm", distanceCm);
                    txChar.setValue(alertBuffer);
                    txChar.notify();
                    Serial.printf("[BLE TX] Dispatched obstacle notification: %s\n", alertBuffer);
                }
            }
        } else {
            obstacleOverrideActive = false;
        }
    }

    // 2. Process queued BLE navigation commands only when no obstacle override is active
    char queuedCmd = pendingBleCommand;
    if (queuedCmd != 0) {
        pendingBleCommand = 0;
        if (queuedCmd == 'S') {
            triggerHapticPattern('S');
        } else if (!obstacleOverrideActive && !haptics.isHazard) {
            triggerHapticPattern(queuedCmd);
        } else {
            Serial.printf("[SAFETY] Suppressed nav command '%c' due to active obstacle warning\n", queuedCmd);
        }
    }

    // 3. Advance non-blocking haptic pulse timings
    updateHaptics();

    // 4. Handle non-blocking BLE advertising restarts upon client disconnect
    if (!deviceConnected && oldDeviceConnected) {
        disconnectTimeMs = currentMillis;
        pendingAdvertisingRestart = true;
        oldDeviceConnected = false;
    }
    if (pendingAdvertisingRestart && (currentMillis - disconnectTimeMs >= 500)) {
        pendingAdvertisingRestart = false;
        if (!deviceConnected && bleServer) {
            bleServer.startAdvertising();
            Serial.println("[BLE] Restarted advertising");
        }
    }
    if (deviceConnected && !oldDeviceConnected) {
        pendingAdvertisingRestart = false;
        oldDeviceConnected = true;
    }
}
