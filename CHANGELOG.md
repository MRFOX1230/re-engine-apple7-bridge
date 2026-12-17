# Changelog

## [1.1.0] - 2026-12-17

### Added
- **Native ARM64 FEX / CrossArch Support (`notproton-fex-41428+` / `CrossOver Preview 20261211+`):**
  - Enabled the `arm64` slice of `d3dmetal-apple7.dylib` to hook `ID3D12Device::CheckFeatureSupport` (`D3D12Device_GetVTable` & `D3D12Device_GetUnpackTable` slot `13`) on universal `D3DMetal 4.0b4+` builds when loaded via NotProton's `npload.so` (`NOTPROTON_PLUGIN_LIBS`).
  - Added an `x18`-preserving ARM64 trampoline so Windows/Wine ARM64 `TEB` register state is preserved across COM vtable calls, plus dynamic 16 KB page alignment (`vm_protect`).
- **Smarter Runner Detection (`configure_steam.py`):**
  - Preserves your selected NotProton runner (`ARM64 - FEX`, `ARM64 - Rosetta`, or `CrossOver 26.3`) when it already ships `D3DMetal`, and prefers `notproton-fex-*` automatically on `CrossOver Preview 20261211+` (`41428+`).

### Verified
- **CrossOver Preview `20261211` (`41428`, `D3DMetal 4.0b4`):** Both `ARM64 - FEX` (`notproton-fex-41428`) and `ARM64 - Rosetta` (`notproton-fex-rosetta-41428`) pass `OPTIONS11` (`AtomicInt64OnDescriptorHeapResourceSupported = 1`) and `Query 54` (`S_OK`) on M1-series (`Apple7`) Macs.
- **CrossOver `26.3` (`D3DMetal 3.0`):** Backward compatibility preserved.

## [1.0.0] - 2026-12-17

### Added
- Initial release of the Denuvo-safe in-memory `D3DMetal` compatibility bridge for next-gen Capcom RE Engine DirectX 12 games (**PRAGMATA / PRAGMATA SKETCHBOOK**, **Resident Evil Requiem**) on Apple M1-series (`Apple7`) Macs (`Rosetta` `D3DMetal 4.0b3+` and `CrossOver 26.3` `D3DMetal 3.0`), with 1-click `.pkg` and `Install.command` installers.
