"""
GX17 BLE inspector (Milestone 2) - runs on Windows, macOS or Linux with Python 3.9+.

What it does, all against the REAL bracelet:
  1. Scans for nearby BLE devices and lists them (name, address, RSSI, advertised data).
  2. Connects to the one you pick (or --name / --address).
  3. Dumps every GATT service, characteristic and descriptor with its properties.
  4. Reads every readable characteristic.
  5. Subscribes to every notify/indicate characteristic and logs raw packets.
  6. Saves everything to gx17_report.json.

It writes NOTHING to the bracelet unless you pass --probe, which sends one
battery-level request using the frame format documented in OpenH59 (a related
band). Whether the GX17 answers is exactly what we want to find out.

Usage:
    pip install bleak
    python gx17_inspect.py                 # scan, pick from a list
    python gx17_inspect.py --name GX17     # auto-pick by name substring
    python gx17_inspect.py --probe         # also send the battery request
"""
import argparse
import asyncio
import json
import sys
from datetime import datetime, timezone

from bleak import BleakClient, BleakScanner

# Known from OpenH59 (H59 band, QWatch Pro family). NOT assumed for the GX17:
# the report only says whether these are present on your device.
KNOWN = {
    "6e400001-b5a3-f393-e0a9-e50e24dcca9e": "Nordic UART service (OpenH59: command channel)",
    "6e400002-b5a3-f393-e0a9-e50e24dcca9e": "UART RX / write (OpenH59: 16-byte commands)",
    "6e400003-b5a3-f393-e0a9-e50e24dcca9e": "UART TX / notify (OpenH59: 16-byte replies)",
    "de5bf72a-d711-4e47-af26-65e3012a5dc7": "OpenH59 'bc' write (sleep / SpO2 history)",
    "de5bf729-d711-4e47-af26-65e3012a5dc7": "OpenH59 'bc' notify (sleep / SpO2 history)",
}
UART_RX = "6e400002-b5a3-f393-e0a9-e50e24dcca9e"


def now():
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


def battery_frame():
    p = bytearray(16)
    p[0] = 3  # OpenH59 CMD_BATTERY
    p[15] = sum(p) & 0xFF
    return bytes(p)


async def scan(seconds):
    print(f"Scanning for {seconds:.0f}s ...")
    found = await BleakScanner.discover(timeout=seconds, return_adv=True)
    rows = []
    for addr, (dev, adv) in found.items():
        rows.append({
            "address": addr,
            "name": adv.local_name or dev.name or "",
            "rssi": adv.rssi,
            "service_uuids": list(adv.service_uuids or []),
            "manufacturer_data": {str(k): v.hex() for k, v in (adv.manufacturer_data or {}).items()},
            "service_data": {k: v.hex() for k, v in (adv.service_data or {}).items()},
            "_dev": dev,
        })
    rows.sort(key=lambda r: r["rssi"] if r["rssi"] is not None else -999, reverse=True)
    return rows


def choose(rows, name, address):
    if address:
        hits = [r for r in rows if r["address"].lower() == address.lower()]
    elif name:
        hits = [r for r in rows if name.lower() in r["name"].lower()]
    else:
        hits = [r for r in rows if any(k in r["name"].lower() for k in ("gx17", "viiv"))]
    if len(hits) == 1:
        return hits[0]
    print("\n  #  RSSI  ADDRESS            NAME")
    for i, r in enumerate(rows):
        print(f" {i:2d}  {r['rssi']!s:>4}  {r['address']:<18} {r['name'] or '(no name)'}")
    if not sys.stdin.isatty():
        return None
    print("\nTip: hold the bracelet next to the computer; it should be near the top (strongest RSSI).")
    ans = input("Number of your bracelet (Enter to quit): ").strip()
    return rows[int(ans)] if ans.isdigit() and int(ans) < len(rows) else None


async def inspect(row, listen, probe):
    report = {
        "captured_at": now(),
        "device": {k: v for k, v in row.items() if k != "_dev"},
        "services": [], "reads": [], "notifications": [], "errors": [],
    }
    print(f"\nConnecting to {row['name'] or row['address']} ...")
    async with BleakClient(row["_dev"], timeout=30) as client:
        print("Connected.\n")
        try:
            report["mtu"] = client.mtu_size
        except Exception:
            pass
        notify_chars = []
        for svc in client.services:
            s = {"uuid": svc.uuid, "description": svc.description,
                 "known": KNOWN.get(svc.uuid.lower()), "characteristics": []}
            print(f"SERVICE {svc.uuid}  {svc.description}")
            for ch in svc.characteristics:
                c = {"uuid": ch.uuid, "handle": ch.handle, "properties": list(ch.properties),
                     "description": ch.description, "known": KNOWN.get(ch.uuid.lower()),
                     "descriptors": [{"uuid": d.uuid, "handle": d.handle} for d in ch.descriptors]}
                tag = f"   <-- {c['known']}" if c["known"] else ""
                print(f"  CHAR {ch.uuid}  [{', '.join(ch.properties)}]{tag}")
                if "read" in ch.properties:
                    try:
                        val = bytes(await client.read_gatt_char(ch))
                        c["value_hex"] = val.hex()
                        c["value_text"] = val.decode("utf-8", "replace")
                        report["reads"].append({"uuid": ch.uuid, "hex": val.hex()})
                        print(f"       value: {val.hex()}  {val!r}")
                    except Exception as e:
                        report["errors"].append(f"read {ch.uuid}: {e}")
                if "notify" in ch.properties or "indicate" in ch.properties:
                    notify_chars.append(ch)
                s["characteristics"].append(c)
            report["services"].append(s)

        def make_cb(uuid):
            def cb(_, data):
                rec = {"t": now(), "uuid": uuid, "hex": bytes(data).hex(), "len": len(data)}
                report["notifications"].append(rec)
                print(f"  NOTIFY {rec['t']} {uuid[:8]}  {rec['hex']}")
            return cb

        for ch in notify_chars:
            try:
                await client.start_notify(ch, make_cb(ch.uuid))
            except Exception as e:
                report["errors"].append(f"subscribe {ch.uuid}: {e}")

        all_chars = {c["uuid"].lower() for s in report["services"] for c in s["characteristics"]}
        report["openh59_uuids_present"] = {u: (u in all_chars) for u in KNOWN if u != "6e400001-b5a3-f393-e0a9-e50e24dcca9e"}

        if probe:
            if UART_RX in all_chars:
                frame = battery_frame()
                print(f"\nPROBE: writing battery request {frame.hex()} to {UART_RX}")
                report["probe"] = {"t": now(), "written_hex": frame.hex()}
                try:
                    await client.write_gatt_char(UART_RX, frame, response=False)
                except Exception as e:
                    report["errors"].append(f"probe write: {e}")
            else:
                print("\nPROBE skipped: the UART write characteristic is not on this device.")

        print(f"\nListening for notifications for {listen:.0f}s (move your wrist, wait) ...")
        await asyncio.sleep(listen)
    return report


async def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--name")
    ap.add_argument("--address")
    ap.add_argument("--scan", type=float, default=15)
    ap.add_argument("--listen", type=float, default=30)
    ap.add_argument("--probe", action="store_true")
    ap.add_argument("--out", default="gx17_report.json")
    a = ap.parse_args()

    rows = await scan(a.scan)
    if not rows:
        print("No BLE devices found. Is Bluetooth on? Is the bracelet disconnected from the phone?")
        return
    row = choose(rows, a.name, a.address)
    if not row:
        print("No device chosen.")
        return
    report = await inspect(row, a.listen, a.probe)
    report["scan"] = [{k: v for k, v in r.items() if k != "_dev"} for r in rows]
    with open(a.out, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)
    print(f"\nSaved {a.out}: {len(report['services'])} services, "
          f"{len(report['notifications'])} notifications, {len(report['errors'])} errors.")
    print("OpenH59 characteristics present on this device:")
    for u, ok in report["openh59_uuids_present"].items():
        print(f"  {'YES' if ok else 'no '}  {u}  {KNOWN[u]}")


if __name__ == "__main__":
    asyncio.run(main())
