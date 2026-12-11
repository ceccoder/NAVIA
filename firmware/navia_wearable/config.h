#ifndef NAVIA_CONFIG_H
#define NAVIA_CONFIG_H

#include <Arduino.h>

// ==========================================
// PIN DEFINITIONS FOR ESP32-WROOM-32 (DEV MODULE)
// ==========================================
// Avoid GPIO 6-11 (connected to internal SPI flash on ESP32-WROOM-32).
// Single Haptic Motor Output (via NPN Transistor Switching: 3.3V HIGH turns ON transistor)
#define HAPTIC_MOTOR_PIN            18   // GPIO 18: Single Vibration Motor (NPN Base)

// HC-SR04 Ultrasonic Distance Sensor
// NOTE: Use a voltage divider (e.g., 1kΩ / 2kΩ) on ECHO if powering HC-SR04 from 5V.
#define ULTRASONIC_TRIG_PIN         19   // GPIO 19: HC-SR04 Trigger (OUTPUT)
#define ULTRASONIC_ECHO_PIN         21   // GPIO 21: HC-SR04 Echo (INPUT)

// ==========================================
// BLE GATT SERVICE & CHARACTERISTIC UUIDs
// ==========================================
#define BLE_DEVICE_NAME             "NAVIA-Wearable"
#define SERVICE_UUID                "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define CHARACTERISTIC_UUID_RX      "beb5483e-36e1-4688-b7f5-ea07361b26a8" // Write: 'L', 'R', 'A', 'S', 'F'
#define CHARACTERISTIC_UUID_TX      "beb5483f-36e1-4688-b7f5-ea07361b26a8" // Notify: Obstacle Alerts

// ==========================================
// PROXIMITY & HAPTIC THRESHOLDS
// ==========================================
#define OBSTACLE_THRESHOLD_CM       80.0f  // 80 cm proximity safety override limit
#define MIN_VALID_DISTANCE_CM       2.0f   // Ignore sub-2cm sensor floor noise
#define ULTRASONIC_POLL_INTERVAL_MS 60     // ~16.7 Hz poll rate (>= 60ms prevents echo bleed)
#define ULTRASONIC_TIMEOUT_US       20000  // 20 ms max echo wait (~340 cm range)
#define HAZARD_DEBOUNCE_MS          1200   // Minimum interval between repeated hazard alarms

#endif // NAVIA_CONFIG_H
