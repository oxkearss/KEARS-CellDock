# EC20 Adapter status

`EC20Adapter` is the hardware-neutral implementation of `ModemProtocol` for
Quectel EC20 lines. It is usable with an injected transport in tests; the
default transport is deliberately unconfigured and never scans or opens a
serial port.

## Implemented without hardware

- Stable adapter identity for two independent EC20 slots.
- Pure parsing for `AT`, `AT+CPIN?`, `AT+CSQ`, `AT+COPS?`, `AT+CNUM`, and
  `AT+CLCC` responses.
- SIM, signal, carrier, phone-number, and call-state mapping.
- Dial (`ATD`), answer (`ATA`), and hang-up (`ATH`) action boundaries.
- SMS action boundary delegated to the future serial/PDU transport.
- Basic `RING`, `+CLIP`, `NO CARRIER`, `BUSY`, `NO ANSWER`, and `+CSQ` URCs.
- A safe unconfigured transport that always remains offline.
- In-memory adapter tests covering connection, queries, SMS delegation, dial,
  caller ID, hang-up, and disconnect.

## Hardware-lab preview

The Settings page can replace the three Mock adapters with one disconnected
QDC507 adapter and two disconnected EC20 adapters. Entering this preview only
constructs adapter objects. It does not scan USB, open a serial port, or send
AT/APDU commands. A connection attempt requires a separate manual action on the
Lines page.

Returning to Mock mode first disconnects every hardware adapter. Hardware mode
is intentionally not restored automatically on the next app launch.

## Still requires physical EC20 modules

1. Record the USB VID/PID and interface layout for each purchased EC20 board.
2. Select the correct AT port without confusing it with diagnostic, NMEA, or
   PPP interfaces.
3. Implement cancellable serial open/read/write with line and prompt framing.
4. Validate response variants for both China Unicom and China Telecom firmware.
5. Implement UCS2/PDU SMS sending, stored-message reading, multipart assembly,
   delivery confirmation, and deduplication.
6. Validate call URCs and `AT+CLCC` polling for local and remote hang-up cases.
7. Confirm voice capability, VoLTE provisioning, and the EC20 USB Audio/UAC
   initialization required by the exact firmware.
8. Route real call audio and recording only after loopback and permission tests.

No firmware update, USB composition write, SIM write, or network-mode write is
implemented by this adapter skeleton.
