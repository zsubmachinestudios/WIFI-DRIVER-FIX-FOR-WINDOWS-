# WifiWatchdog 📶🛡️

A lightweight, self-healing PowerShell background script that monitors your Windows Wi-Fi module every **2 seconds** and automatically restores your connection from scratch if it drops or disappears.

---

## 💡 The Problem

Many modern laptops—especially **ASUS (TUF, ROG, Zenbook)** and models equipped with **MediaTek or Realtek Wi-Fi cards**—suffer from a notorious hardware/driver bug where the Wi-Fi adapter randomly disables itself, crashes, or completely vanishes from Windows. Usually, the only fix is manually toggling Wi-Fi, restarting the adapter in Device Manager, or rebooting the laptop.

**WifiWatchdog** automates this entire recovery process silently in the background.

---

## ✨ Features

* **2-Second Polling:** Continuously checks the health of your Wi-Fi service, adapter state, and connection status.
* **Full Stack Recovery:** Automatically restarts the Windows WLAN AutoConfig service (`wlansvc`), re-enables disabled adapters, resets hung/missing devices, and toggles Wi-Fi back on.
* **Smart Auto-Reconnect:** Remembers your last connected Wi-Fi network and reconnects automatically as soon as the hardware recovers.
* **Zero-Config Background Service:** Installs as a hidden scheduled task that runs automatically every time you log in.
* **Router-Outage Friendly:** Automatically backs off to 1 retry per minute if your router is down so it doesn't waste CPU cycles.

---

## 🚀 Quick Start & Installation

1. Download `WifiWatchdog.ps1` to your **Downloads** folder.
2. Open **Windows PowerShell as Administrator** (Press `Win + X` → select **Terminal (Admin)** or **Windows PowerShell (Admin)**).
3. Run the following command to bypass the execution policy for the current session and install the watchdog:

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process; & "$env:USERPROFILE\Downloads\WifiWatchdog.ps1" -Install
```

*(Note: Using `$env:USERPROFILE` automatically resolves to your current Windows user folder, so you don't need to hardcode your username.)*

---

## 🧪 Testing & Usage

### Test Before Installing (Optional)
If you want to watch it work in real time before installing it as a background task:

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process; & "$env:USERPROFILE\Downloads\WifiWatchdog.ps1"
```

1. Stay connected to your Wi-Fi for a few seconds so the script learns your network profile.
2. Open **Device Manager**, right-click your Wi-Fi adapter, and select **Disable device**.
3. Watch the terminal detect the failure, re-enable the adapter, and reconnect automatically.
4. Press `Ctrl + C` to stop the test, then run the `-Install` command above.

### Pausing or Uninstalling
Because the watchdog is aggressive about keeping your Wi-Fi on, **it will turn Wi-Fi back on if you disable it manually.**

* **To pause temporarily:** Open **Task Scheduler**, find the `WifiWatchdog` task, right-click it, and select **End** (or **Disable**).
* **To uninstall completely:** Run PowerShell as Administrator and execute:

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process; & "$env:USERPROFILE\Downloads\WifiWatchdog.ps1" -Uninstall
```

---

## ⚠️ Important Windows 11 Requirement (24H2 & Newer)

Starting in **Windows 11 24H2**, Microsoft restricts `netsh wlan` commands unless **Location Services** are enabled, treating nearby Wi-Fi network scans as location data. 

If your logs show **`Access is denied`** when the script attempts to reconnect:
1. Open **Settings** (`Win + I`) → **Privacy & security** → **Location**.
2. Turn **Location services** **On**.
3. Turn **Let apps access your location** **On**.
4. Scroll down and ensure **Let desktop apps access your location** is also **On**.

---

## 🔧 Recommended Hardware Tweaks (ASUS / MediaTek / Realtek)

While this script solves the symptoms instantly, you can reduce how often the driver crashes in the first place:
1. Open **Device Manager** → expand **Network adapters**.
2. Right-click your Wi-Fi card → **Properties** → **Power Management** tab (if available).
3. **Uncheck** *"Allow the computer to turn off this device to save power"* and click **OK**.
4. Check the **MyASUS** app or your laptop manufacturer's support page for the latest WLAN driver updates.

---

## 📄 Logs & Troubleshooting

If the script misbehaves or fails to reconnect, inspect the log file located at:

```text
C:\Program Files\WifiWatchdog\watchdog.log
```
