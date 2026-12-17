# RE Engine Apple7 (M1) D3DMetal Bridge

Lightweight, Denuvo-safe in-memory compatibility bridge for running next-generation **Capcom RE Engine** DirectX 12 games (such as **PRAGMATA / PRAGMATA SKETCHBOOK** and **Resident Evil Requiem**) on **Apple M1-series Macs** (`Apple7` GPU family: M1, M1 Pro, M1 Max, M1 Ultra) using **Apple D3DMetal 3.0+ / 4.0b3+** via **CrossOver 26.3+** and **NotProton**.

> **Zero On-Disk Modifications:** Operates strictly in memory on the macOS host side (`DYLD_INSERT_LIBRARIES` under Rosetta / CrossOver 26.3, or NotProton's `npload.so` `NOTPROTON_PLUGIN_LIBS` loader under native ARM64 FEX / CrossArch). No game executables, `.pak` files, or Windows `.dll` files are modified or replaced—preserving Steam file integrity and avoiding anti-tamper (Denuvo) faults.

---

## Why Next-Gen RE Engine Aborts on Apple M1

Modern Capcom RE Engine builds ship with the DirectX 12 Agility SDK (`D3D12Core.dll`) and perform strict startup capability checks via `ID3D12Device::CheckFeatureSupport`:

1. **What `D3DMetal 4.0b3+` already supports on M1 (`Apple7`):**
   * `HighestShaderModel = 0x68` (Shader Model 6.8)
   * Indirect Command Buffer (ICB) `MeshShaderTier = D3D12_MESH_SHADER_TIER_1`
   * `D3D12_FEATURE_D3D12_OPTIONS9` (`Feature = 37`): `AtomicInt64OnTypedResourceSupported = 1` and `AtomicInt64OnGroupSharedSupported = 1`
2. **What still blocks startup on M1 (`Apple7`):**
   * **`D3D12_FEATURE_D3D12_OPTIONS11` (`Feature = 40`):** Because M1 lacks native hardware 64-bit buffer atomics (introduced in Apple8 / M2+), `D3DMetal` reports `AtomicInt64OnDescriptorHeapResourceSupported = 0`. RE Engine treats this flag as a hard startup requirement and immediately terminates with:
     ```text
     RE ENGINE - Aborted
     Unsupported graphics card.
     AMD Compatibility Mode is not supported
     AtomicInt64OnDescriptorHeapResourceSupported.
     ```
   * **Newer Agility SDK Queries (`Feature = 48..64`, e.g. `54`):** Unhandled queries return `E_INVALIDARG` (`0x80070057`).

---

## How the Bridge Works

```mermaid
flowchart LR
  Game["RE Engine Game (x86_64 PE)\n+ D3D12 Agility SDK + Denuvo"]
  Wine["Wine / CrossOver d3d12.dll\n(Unix Call Boundary)"]
  Hook["d3dmetal-apple7.dylib\n(Auto-detected 3.x / 4.x VTable Hook)"]
  D3DM["D3DMetal.framework 3.0 / 4.0b3+\n(Metal 3 / Metal 4 Backend on Apple7)"]

  Game --> Wine --> Hook --> D3DM
```

When `D3DMetal.framework` is loaded into the macOS Wine host process (`x86_64` under Rosetta/CrossOver 26.3, or native `arm64` under CrossOver 27+ ARM64 FEX / CrossArch), the universal (`x86_64` + `arm64`) `d3dmetal-apple7.dylib` automatically detects the D3DMetal ABI generation and hooks `ID3D12Device::CheckFeatureSupport` in memory:

* **D3DMetal 4.x (CrossOver 27+ — both ARM64 FEX/CrossArch & Rosetta):** Resolves `D3D12Device_GetVTable()`, `D3D12Device_GetUnpackTable()`, and `D3D12Device_GetVTableSize()`, hooking **slot `13`** across both the COM vtable (`ms_abi` on `x86_64`, `x18`-TEB-preserving AAPCS64 trampoline on `arm64`) and Wine's Unix unpack table.
* **D3DMetal 3.x (CrossOver 26.3):** Resolves `_ZTV11D3D12Device` and `_ZN11D3D12Device19CheckFeatureSupportE13D3D12_FEATUREPvj`, patching the direct `ms_abi` C++ vtable entry (`_ZTV11D3D12Device[20]`).

Once armed, the hook:

* Forces `AtomicInt64OnDescriptorHeapResourceSupported = 1` on `D3D12_FEATURE_D3D12_OPTIONS11` (`Feature = 40`).
* Ensures `AtomicInt64OnTypedResourceSupported = 1` and `AtomicInt64OnGroupSharedSupported = 1` on `D3D12_FEATURE_D3D12_OPTIONS9` (`Feature = 37`).
* Zero-fills `pFeatureSupportData` and returns `S_OK` for newer unhandled Agility SDK queries (`Feature = 48..64`, including `54`).

---

## CrossOver 26.3 vs. CrossOver 27+ Compatibility

The bridge natively supports both **CrossOver 26.3** and **CrossOver 27+ (Preview)** by detecting the underlying `D3DMetal.framework` symbol layout at load time:

| Feature / Capability on Apple7 (M1) | CrossOver 26.3 (`D3DMetal 3.0`) | CrossOver 27+ Rosetta (`D3DMetal 4.0b3+`) | CrossOver 27+ ARM64 FEX (`D3DMetal 4.0b4+`) |
| :--- | :--- | :--- | :--- |
| **Host Wine Architecture** | `x86_64` (Rosetta 2) | `x86_64` (Rosetta 2) | Native `arm64` (`aarch64-unix` + FEX / CrossArch) |
| **Hook Mechanism** | `_ZTV11D3D12Device[20]` (`ms_abi`) | `GetVTable` & `GetUnpackTable` (slot `13`, `x86_64`) | `GetVTable` (`x18`-safe) & `GetUnpackTable` (slot `13`, `arm64`) |
| **`OPTIONS11` (`Query 40`) & `Query 54` Bridge** | Supported (`EXIT=0` verified) | Supported (`EXIT=0` verified) | Supported (`EXIT=0` verified) |
| **Highest Shader Model** | `0x66` (Shader Model 6.6) | `0x68` (Shader Model 6.8) | `0x68` (Shader Model 6.8) |
| **ICB Mesh Shader Emulation (`Tier 1`)** | Supported | Supported | Supported |
| **Enhanced Barriers (`OPTIONS12`)** | No | Yes | Yes |
| **Native Metal 4 Backend** | No (Metal 3) | Yes (Metal 4 on macOS 26+/27+) | Yes (Metal 4 on macOS 26+/27+) |
| **In-Game Video Playback Stability** | May require `d3dmetal-notifier` fix on video start | Fixed upstream in `D3DMetal 4.0b3+` | Fixed upstream in `D3DMetal 4.0b4+` |

> **Recommendation:** **CrossOver Preview `20261211+` (`41428+`, `D3DMetal 4.0b4+`)** supports both **ARM64 - FEX** (`notproton-fex-41428+`) and **ARM64 - Rosetta** (`notproton-fex-rosetta-41428+`) natively with this bridge. On earlier CrossOver Preview builds (`20261015` / `41073`) where `D3DMetal` lacked an `arm64` slice, use the `Rosetta` runner (`notproton-fex-rosetta-41073`).

---

## Verified Titles

| Steam AppID | Title | Engine | Runner | Status on M1 Series (`Apple7`) |
| :--- | :--- | :--- | :--- | :--- |
| `4003800` / `3357650` | **PRAGMATA / PRAGMATA SKETCHBOOK - DEMO** | Capcom RE Engine (DX12 Agility SDK) | `notproton-fex-41428` / `notproton-fex-rosetta-*` (`D3DMetal 4.0b3+`) | Launches cleanly and runs in full 3D gameplay |
| `3764200` | **Resident Evil Requiem** | Capcom RE Engine (DX12 Agility SDK) | `notproton-fex-41428` / `notproton-fex-rosetta-*` (`D3DMetal 4.0b3+`) | Launches cleanly and runs in full 3D gameplay |

---

## Prerequisites

* **macOS 15.0+** on Apple Silicon (M1 / M1 Pro / M1 Max / M1 Ultra)
* **CrossOver 26.3 (`D3DMetal 3.0`)** or **CrossOver Preview 27+ (`D3DMetal 4.0b3+`, recommended)** paired with **NotProton** (`notproton-fex-*` on `20261211+` / `41428+`, `notproton-fex-rosetta-*`, or `notproton-26.3`)
* *(Only when building from source)*: **Xcode Command Line Tools** (`clang++`, `codesign`) — prebuilt `.pkg` and `.zip` releases require **no compiler**.

---

## One-Click Installation

The installer automatically deploys `d3dmetal-apple7.dylib` + `87-d3dmetal-apple7.conf` into `~/Library/Application Support/notproton/plugins`, clears macOS quarantine flags, backs up and updates your Steam game launch options (`NOTPROTON_D3DMETAL_APPLE7=1`) and optimal NotProton runner for detected RE Engine titles (`4003800`, `3357650`, `3764200`), and restarts Steam cleanly if it is open.

### Option 1: Native macOS `.pkg` Installer (Recommended for End Users)
1. Download **`RE-Engine-Apple7-Bridge.pkg`** from the latest **GitHub Release**.
2. Double-click `RE-Engine-Apple7-Bridge.pkg` (or right-click -> **Open** if Gatekeeper prompts) and complete the standard macOS Installer wizard.
3. In Steam, open the game's **Properties -> Compatibility**, select a NotProton runner shipping **D3DMetal 4.0b3+** (e.g. `CrossOver 2026 12 11-ARM64 - FEX` or `Rosetta`), and make sure the **RE Engine / D3DMetal Apple7 (M1) Bridge** toggle is enabled.

### Option 2: Finder Double-Click (`Install.command`)
1. Download and extract **`RE-Engine-Apple7-Bridge-macOS.zip`** from Releases (or clone this repository).
2. Double-click **`Install.command`** in Finder and click **Install** in the confirmation dialog.
3. In Steam, open the game's **Properties -> Compatibility** and verify that the **RE Engine / D3DMetal Apple7 (M1) Bridge** toggle is turned on.

---

## Build from Source & Packaging

Build and install from Terminal (auto-configures Steam and restarts it if running):

```bash
make install
```

Install plugin files only without restarting or modifying Steam VDF configs:

```bash
make install-plugin
```

Build redistributable one-click release artifacts (`dist/RE-Engine-Apple7-Bridge.pkg` and `dist/RE-Engine-Apple7-Bridge-macOS.zip`):

```bash
make pkg
```

### Standalone CrossOver / Wine Usage (Without NotProton)
You can also inject `build/d3dmetal-apple7.dylib` directly when launching Wine with `D3DMetal`:

```bash
make all
DYLD_INSERT_LIBRARIES="/path/to/build/d3dmetal-apple7.dylib" CX_GRAPHICS_BACKEND=d3dmetal wine PRAGMATA_SKETCHBOOK.exe
```

---

## Environment Variables

| Variable | Default | Description |
| :--- | :--- | :--- |
| `NOTPROTON_D3DMETAL_APPLE7=1` | `0` | Activates the NotProton plugin (`87-d3dmetal-apple7.conf`) for the target game. |
| `D3DM_APPLE7_LOG=1` | `0` | Enables diagnostic logging (hook activation, spoofed feature queries, and any failed Metal compute PSO compilations) to `/tmp/d3dmetal-apple7.log`. |

---

## In-Game Recommendations (RE Engine on M1)

* **HDR / Brightness:** RE Engine's HDR calibration on macOS EDR displays can overexpose bright indoor scenes (such as the white lunar chamber in *Pragmata Sketchbook*). Disable HDR or lower brightness/gamma in Display Options if highlights look washed out.
* **Upscaling:** Enable **FSR 3 (Quality / Balanced)** in Graphics Options to reduce GPU load on M1-series chips.
* **Ray Tracing:** Keep **Ray Tracing OFF** on Apple7 GPUs.

---

## Uninstallation

Double-click **`Uninstall.command`** in Finder, or run from Terminal:

```bash
make uninstall
```

---

## Repository Structure

```text
.
├── .github/workflows/
│   ├── build.yml                        # CI verification for universal dylib & 1-click packages
│   └── release.yml                      # Automated GitHub Release publisher (.pkg & .zip)
├── Install.command                      # One-click Finder GUI installer
├── Uninstall.command                    # One-click Finder GUI uninstaller
├── LICENSE                              # MIT License
├── Makefile                             # Build, install, and macOS .pkg/.zip packaging targets
├── README.md                            # Documentation
├── notproton/plugins/
│   └── 87-d3dmetal-apple7.conf          # NotProton UI toggle definition
├── scripts/
│   ├── build_release.sh                 # Builds dist/RE-Engine-Apple7-Bridge.pkg & .zip
│   ├── configure_steam.py               # Safe VDF auto-patcher for Steam LaunchOptions & runner
│   ├── install.sh                       # CLI / GUI installer engine
│   └── uninstall.sh                     # CLI / GUI uninstaller engine
└── src/
    └── d3dmetal_apple7.mm               # D3DMetal 3.x & 4.x in-memory CheckFeatureSupport hook
```

## License

Released under the [MIT License](LICENSE).
