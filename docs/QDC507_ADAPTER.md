# QDC507 Adapter status

`QDC507Adapter` is the first real-hardware implementation of `ModemProtocol`.
It compiles and is connected to the existing CellDock services. The optional
hardware-lab preview can register it offline, but only a separate manual action
starts the hardware service.

## Implemented bridge

- `ModemService.onSnapshot` → line state, carrier, number, signal, and SIM state.
- `ModemService.onMessages` → incoming `KearsModemEvent.smsReceived` events.
- `ModemService.onCallSnapshot` → incoming/outgoing/connected/ended call events.
- `ModemService` dial, answer, hang-up, and SMS actions → async adapter methods.
- `EUICCService.onSnapshot` → stable KEARS Profile IDs and active Profile state.
- `EUICCService.enable` → async Profile activation with failure and timeout handling.
- `KearsHardwareAdapterFactory` and `ModemRegistry.registerQDC507` composition hooks.
- `KearsMockLabStore.attachQDC507Adapter` registration hook. Registering does not
  access USB; `connect()` explicitly starts the underlying hardware service.

The adapter must own a dedicated `ModemService`, because it installs the three
service callbacks. Do not pass the `ModemService` instance already owned by
`AppState`.

## Still requires a physical module

1. Confirm USB location ID and VID/PID in DJI factory mode and CellDock mode.
2. Confirm the selected AT interface and QDC507 firmware version.
3. Verify snapshot transitions during insertion, initialization, restart, and removal.
4. Verify incoming SMS deduplication and outgoing delivery confirmation.
5. Verify dial, incoming call, answer, local/remote hang-up, and failure reasons.
6. Verify USB Audio/UAC routing, microphone permission, and real recording.
7. Verify eUICC detection, stable ICCID mapping, and Profile activation timeout.
8. After those checks, promote the current guarded hardware-lab preview into a
   supported device selector.

No USB mode write or firmware-changing command was added by this adapter skeleton.
