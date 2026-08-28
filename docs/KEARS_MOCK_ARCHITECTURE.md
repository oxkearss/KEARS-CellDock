# KEARS CellDock mock architecture

This branch provides a hardware-independent development path before the QDC507
and EC20 devices arrive.

```text
SwiftUI pages
  └─ KearsMockLabStore
       ├─ KearsMockPersistenceStore
       └─ ModemRegistry
            └─ ModemProtocol + KearsModemEvent
                 ├─ MockModem (implemented now)
                 ├─ QDC507Adapter (bridge implemented; hardware validation pending)
                 └─ EC20Adapter (core implemented; serial transport pending)
```

## Included now

- Five top-level pages: Phone, Messages, Recordings, Lines, and Settings.
- Three ready-to-use mock lines: BeeSIM/DJI, China Unicom/EC20, and China
  Telecom/EC20.
- Simulated outgoing calls, incoming calls, SMS send/receive, call metadata,
  recording metadata, signal state, and BeeSIM Profile switching.
- A protocol-based registry that can add, remove, and replace modem adapters
  while forwarding every adapter event through one stream.
- Persistent messages, calls, recording metadata, selected line, automatic
  recording preference, active BeeSIM Profile, and per-line failure scenario.
- Failure simulations for unplug/offline, no signal, missing SIM, PIN lock,
  SMS failure, Profile failure, and unexpected call drop.
- No AT command, APDU, serial port, USB audio, or physical modem is required by
  the KEARS workbench.
- The Mock workbench is the default launch UI. The upstream hardware services
  remain in the project for future QDC507 and EC20 adapter integration, but are
  not started by this Mock branch.

## Hardware adapter boundary

A hardware adapter implements `ModemProtocol` and publishes the same
`KearsLineSnapshot` and `KearsModemEvent` values used by `MockModem`. The QDC507
adapter can wrap the existing CellDock services. The EC20 adapter should keep
port discovery, AT commands, and UAC setup inside the adapter rather than in
views or the lab store.

## Persistence

The Settings page also has a non-persistent hardware-lab preview. It swaps in
one disconnected QDC507 adapter and two disconnected EC20 adapters without
scanning or opening hardware. Connections remain explicit manual actions.

The default Mock state file is stored at:

```text
~/Library/Application Support/KEARS CellDock/mock-lab-state.json
```

Tests inject a temporary file URL and never use the real application state.
"Reset all mock data" recreates defaults and rewrites this file.

The `reference` git remote points to `imbbbbb/celldock-for-mac`. Its reversible
USB mode and recovery work is intentionally kept as reference until real
hardware is available for validation.

The current QDC507 bridge status and hardware checklist are documented in
[`QDC507_ADAPTER.md`](QDC507_ADAPTER.md).

The EC20 parser, adapter boundary, safe preview behavior, and remaining serial
work are documented in [`EC20_ADAPTER.md`](EC20_ADAPTER.md).

## Licensing

The upstream `LICENSE`, `docs/THIRD_PARTY_NOTICES.md`, and vendored license texts
remain unchanged. KEARS CellDock is a derivative of CellDock and remains subject
to the upstream non-commercial license. Each vendored third-party component
continues to use its own license.
