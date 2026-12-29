# iCroMaas Drone Controller — Hardware Compatibility & Setup Guide

## 1. Supported Hardware & Protocols

| Component | Supported Hardware / Protocol |
| :--- | :--- |
| **Flight Controller & Firmware** | Pixhawk / Cube / APM / SpeedyBee running **ArduPilot (ArduCopter)** or **PX4** over **MAVLink v2 / v1** |
| **Primary Physical Link (Android)** | **USB OTG Serial**: 433 MHz / 915 MHz SiK telemetry radios (CP210x / FTDI / CH340), RFD900, or direct USB-to-FC (CDC ACM) via Android `UsbManager` + `usb-serial-for-android:3.9.0` |
| **Network Links** | **Wi-Fi UDP / TCP** MAVLink bridge (ESP8266, ESP32, Raspberry Pi `mavlink-router` / MAVProxy) |
| **Optional BLE Link** | Bluetooth Low Energy UART bridge (e.g. Nordic UART Service UUIDs configurable in Drone Settings) |
| **Live Camera Stream** | Companion Pi / Wi-Fi IP camera streaming **RTSP** (`media_kit`) or **HTTP MJPEG** |

---

## 2. ArduPilot Flight Controller Setup

In Mission Planner / QGroundControl, verify these parameters on your telemetry port (e.g. `TELEM1` = `SERIAL1`, `TELEM2` = `SERIAL2`):

- `SERIAL1_PROTOCOL = 2` (MAVLink 2)
- `SERIAL1_BAUD = 57` (57,600 bps for standard SiK radios; use `115` for 115,200 bps or direct USB)
- `FS_GCS_ENABLE = 1` (or `2` Continue Auto / `1` RTL on GCS heartbeat loss)
- `FS_THR_ENABLE = 1` (RC throttle failsafe)
- `SYSID_THISMAV = 1`

> **Important:** The iCroMaas app sends a 1 Hz GCS heartbeat (`SYSID 255`, `COMPID 190`). If telemetry link is lost for longer than `heartbeatTimeoutMs` (default `3500 ms`), the app **stops sending joystick overrides immediately** so your flight controller's onboard failsafe takes over.

---

## 3. USB OTG Connection (SiK Radio / Pixhawk)

1. Plug your 433/915 MHz SiK ground radio (or Pixhawk USB cable) into your Android phone via a **USB OTG** adapter.
2. Open **iCroMaas → Drone Control**.
3. Tap the connection pill (**DISCONNECTED**) in the top-left HUD.
4. Tap **Rescan**, select the detected USB serial device (`CP210x`, `FTDI`, `CDC ACM`), and tap **Connect**.
5. Accept the Android USB permission prompt when shown.
6. The status turns **CONNECTED** only after receiving a real MAVLink `HEARTBEAT` from the flight controller.

---

## 4. Companion Camera (RTSP / HTTP MJPEG)

Example Raspberry Pi camera streams:
- **RTSP (`mediamtx` / `libcamera-vid`):** `rtsp://<pi-ip>:8554/cam`
- **HTTP MJPEG (`ustreamer` / `mjpg-streamer`):** `http://<pi-ip>:8080/?action=stream`

Set **Video Stream Protocol** and **Stream URL** in **Drone Control → Settings (⚙)**. When streaming, tap **Analyze Frame** (or **Photo**) to capture a frame and send it straight to `DroneImageCropScreen` for iCroMaas crop analysis.

---

## 5. Safety & Development Simulator Separation

- **Pre-arm / Takeoff Gating:** Arming and Takeoff are blocked unless telemetry link is active, battery voltage/percentage exceed configured thresholds, and (when enabled) 3D GPS fix + minimum satellite count are satisfied.
- **Explicit Confirmation:** Arm, Disarm, Takeoff, Land, Return-to-Launch, and Emergency Termination (`MAV_CMD_DO_FLIGHTTERMINATION`) all require explicit operator confirmation dialogs.
- **Manual Joysticks:** Virtual sticks (`RC_CHANNELS_OVERRIDE` Ch1–Ch4 or `MANUAL_CONTROL`) remain locked (`Sticks OFF`) until explicitly enabled by the operator, and release override (`0`) back to your physical RC transmitter when toggled off or disconnected.
- **Development Simulator Mode:** Available exclusively by switching **Connection Type** to `Development Simulator (No Hardware)` in Drone Settings. Every simulated packet and UI banner explicitly marks `DEV SIMULATOR MODE` and never controls a physical aircraft.

---

## 6. Physical Bench & Flight Verification Checklist

Before flying with propellers installed:
1. **Bench Test (Props OFF):** Verify USB OTG discovery, live MAVLink heartbeat, battery voltage/current, attitude roll/pitch/yaw, GPS satellite lock outdoors, and `STATUSTEXT` messages.
2. **Sticks Check (Props OFF):** Enable `Sticks ON`, move left/right joysticks, and verify channels 1–4 response in Mission Planner / QGroundControl Receiver tab. Verify releasing `Sticks OFF` returns control to your RC transmitter (`0` override).
3. **Link-Loss Failsafe Check (Props OFF):** Unplug the USB radio while `Sticks ON` is active and verify the app flags `Link Lost` within ~3.5s, halts stick transmissions, and the FC triggers `FS_GCS_ENABLE`.
4. **Video Check:** Verify RTSP/MJPEG stream connection, full-screen toggle, disconnect/reconnect recovery, and frame capture to crop analysis.
5. **Tethered / Open-Field Flight Test:** Test Arm → Takeoff → Land → RTH in a clear open area with physical RC safety pilot ready to take over.
