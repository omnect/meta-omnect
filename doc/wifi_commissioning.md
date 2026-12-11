# Wifi Commissioning

`omnect-os` can commission Wi-Fi (join a network) over a BLE GATT interface and
a local Unix-socket API, provided by `wifi-commissioning-service` (wcs).

The build reads `files/device_caps/${MACHINE}.json`, the device reads its
installed copy `/etc/omnect/device_caps.json`; see
[device capabilities](device_caps.md). Two of its keys control this feature:

- `wifi` — `no` | `optional` | `yes`
- `bluetooth` — `no` | `optional` | `yes`

These two keys control both **what is installed/compiled** (build time) and
**what actually starts** (runtime). The interface is assumed to be `wlan0`.

## Build time: install and compile

`DISTRO_FEATURES` `wifi` and `bluetooth` are derived from the capability values
for the target `MACHINE` (see `conf/distro/include/omnect-os-distro.conf`). They are
independent: each follows its own `device_caps` value.

| `device_caps` value | `DISTRO_FEATURES` |
| --- | --- |
| `wifi` is `optional` or `yes` | `wifi` is set |
| `bluetooth` is `optional` or `yes` | `bluetooth` is set |

`wifi` and `bluetooth` are standard OE-core/meta-oe `DISTRO_FEATURES`, so setting
them also pulls in their usual upstream effects (wpa-supplicant, bluez5, kernel
config, and so on). On top of those, meta-omnect adds:

- `wifi`: installs `wifi-commissioning-service` and the `omnect-wifi-commissioning`
  oneshot in the image.
- `bluetooth`: when `wifi-commissioning-service` is built (i.e. `wifi` is also
  set), it is compiled with the `ble` cargo feature. On a `bluetooth`-only
  machine wcs is not built, but the standard bluetooth stack from OE-core is
  still installed and usable, e.g. by a container app.

`optional` and `yes` are treated identically at build time — both install and
compile the same bits. Only runtime behavior differs between them.

## MACHINE_FEATURES and device_caps must agree

The `wifi` and `bluetooth` values control install and runtime behavior. They do
not control the kernel side. The kernel wifi/
bluetooth driver and firmware still come from the BSP, through `MACHINE_FEATURES`.
The two must agree per machine, which the build enforces; see
[device capabilities](device_caps.md#machine_features-has-to-agree).

Setting `device_caps` to a capability the machine has no `MACHINE_FEATURES` for
does not add a driver. The userspace stack (wpa_supplicant, wcs) would install,
but the hardware has no driver, so it cannot work.

## Activating an `optional` capability before first boot

Because `optional` and `yes` produce the same image, a device shipped with
`wifi: "optional"` can be activated by injecting an overwritten
`/etc/omnect/device_caps.json` with the value set to `"yes"` before the device's
first boot. No rebuild is needed — the oneshot described below picks up the
edited value at boot.

## Runtime: what starts

At boot, the `omnect-wifi-commissioning` oneshot service reads
`/etc/omnect/device_caps.json`:

- `wifi == "yes"`: it starts `wpa_supplicant@wlan0.service`, which in turn pulls
  in `wifi-commissioning-service` via its `Wants=`.
- `wifi` is `"no"` or `"optional"`: the oneshot exits without starting anything.
  wpa_supplicant and wcs stay installed but inactive.
- `bluetooth == "yes"` (only with `wifi == "yes"`): wcs is started with BLE
  enabled, unless the operator turned it off (see "Disabling BLE at runtime").
- `bluetooth` is `"no"` or `"optional"`: BLE stays off (it also defaults off in
  the binary).

The oneshot service always targets `wlan0` and runs once at boot, so a machine
whose `device_caps.wifi` is `"yes"` must have a working `wlan0` present at boot.

## Bluetooth / BLE

`wifi-commissioning-service` serves a BLE GATT interface in addition to its
Unix-socket API. BLE support is a compile-time cargo feature (`ble`), gated on
`DISTRO_FEATURES bluetooth`, and its activation is a runtime flag
(`--enable-ble`), gated on `device_caps.bluetooth == "yes"`. These are two
separate decisions:

| `device_caps.bluetooth` | build: `ble` compiled? | runtime wcs arg | BLE state |
| --- | --- | --- | --- |
| `no` | no | (none) | off |
| `optional` | yes | (none) | off (default) |
| `yes` | yes | `--enable-ble` | on |

Because BLE defaults off in the binary and only turns on with the explicit
`--enable-ble` flag, editing `bluetooth` down to `optional`/`no` before first
boot cannot accidentally leave BLE enabled.

### Disabling BLE at runtime

A device may have wifi and bluetooth hardware and an image built with BLE support
(`device_caps.bluetooth == "yes"`), but a single unit must not expose the BLE
transport — for example to keep control over what travels over bluetooth.

Set `WCS_DISABLE_BLE` in `/etc/omnect/wifi-commissioning-service.env`:

```
WCS_DISABLE_BLE=1
```

The oneshot reads this at boot. Unless the value is empty, `0`, `false`, `no` or
`off` (case does not matter), wcs starts without `--enable-ble` even though
`device_caps.bluetooth` is `"yes"`. A value other than `1`, `true`, `yes` or `on`
also disables BLE, with a warning in the journal. The file uses the systemd
`EnvironmentFile=` syntax: quotes around the value and CRLF line endings are fine,
but a `#` after the value is not a comment. wcs still serves its Unix-socket API,
and wifi commissioning over the socket is unaffected. This is a per-device runtime
switch and needs no rebuild.

## Per device class

| Class | Example | `wifi` / `bluetooth` | Installed | Runs |
| --- | --- | --- | --- | --- |
| Fixed HW, wifi+BT | Raspberry Pi 4 | yes / yes | yes | wpa_supplicant + wcs (BLE on) |
| Fixed HW, neither | Phygate Tauri-L | no / no | no | — |
| Generic HW (x86) | Welotec Arrakis | optional / optional | yes | inactive until `device_caps.json` is set to `yes` on units that have a wlan/BT adapter |
