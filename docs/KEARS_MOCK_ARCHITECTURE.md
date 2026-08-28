# KEARS CellDock mock architecture

This branch provides a hardware-independent development path before the QDC507
and EC20 devices arrive.

```text
SwiftUI pages
  └─ KearsMockLabStore
       └─ ModemProtocol
            ├─ MockModem (implemented now)
            ├─ QDC507Adapter (future)
            └─ EC20Adapter (future)
```

## Included now

- Five top-level pages: Phone, Messages, Recordings, Lines, and Settings.
- Three ready-to-use mock lines: BeeSIM/DJI, China Unicom/EC20, and China
  Telecom/EC20.
- Simulated outgoing calls, incoming calls, SMS send/receive, call metadata,
  recording metadata, signal state, and BeeSIM Profile switching.
- No AT command, APDU, serial port, USB audio, or physical modem is required by
  the KEARS workbench.
- The Mock workbench is the default launch UI. The upstream hardware services
  remain in the project for future QDC507 and EC20 adapter integration, but are
  not started by this Mock branch.

## Hardware adapter boundary

A hardware adapter implements `ModemProtocol` and publishes the same
`KearsLineSnapshot` used by `MockModem`. The QDC507 adapter can wrap the existing
CellDock services. The EC20 adapter should keep port discovery, AT commands, and
UAC setup inside the adapter rather than in views or the lab store.

The `reference` git remote points to `imbbbbb/celldock-for-mac`. Its reversible
USB mode and recovery work is intentionally kept as reference until real
hardware is available for validation.

## Licensing

The upstream `LICENSE`, `docs/THIRD_PARTY_NOTICES.md`, and vendored license texts
remain unchanged. KEARS CellDock is a derivative of CellDock and remains subject
to the upstream non-commercial license. Each vendored third-party component
continues to use its own license.
