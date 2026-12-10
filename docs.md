# PadStation pointer input and local event stream

PadStation accepts plus/minus and touch/pen input from the iPad and turns it
into desktop input on Linux. This file documents the pointer backends, the
pressure behaviour, the Linux/Wayland limitations, and the localhost event
store that apps can pull from.

## Pointer modes

Switch at runtime from the iPad UI or from the host:

```sh
padctl input set pen|touch|mouse|websocket|xtest|log
padctl input status
padctl input doctor
```

| Mode | Device | What it does | Pressure |
| --- | --- | --- | --- |
| `pen` | `PadStation Pen` (uinput) | Virtual pen tablet with `BTN_TOOL_PEN`, proximity, hover and eraser (`BTN_TOOL_RUBBER`) | Yes, `ABS_PRESSURE` 0–4095 |
| `touch` | `PadStation Touch` (uinput) | Multitouch protocol-B touchscreen (`ABS_MT_*`, `BTN_TOUCH`) | Yes, `ABS_MT_PRESSURE` 0–255 |
| `mouse` | `PadStation Pointer` (uinput) | Absolute pointer (`ABS_X/ABS_Y`, `BTN_LEFT`) | Yes, `ABS_PRESSURE` 0–4095 |
| `websocket` | none | Does not inject; keeps strokes in memory and streams/serves them on localhost | Yes, in the event records |
| `xtest` | X11 XTEST | Moves/clicks only inside Xwayland/X11; cannot move the Wayland compositor cursor | No |
| `log` | none | Accepts and logs strokes only (used by tests) | No |

`padctl input touches` runs the server's `/api/pointer/selftest` for the touch
and mouse devices: it creates the real kernel device, emits a short stroke and
reads the events back from evdev, so failures are reported at the device level.

### Mouse pressure

The mouse profile declares `ABS_PRESSURE` with the same 0–4095 resolution as
the pen. Every mouse move while pressed, the press itself and the release emit
the real pressure from the iPad (`0` on release) instead of dropping it. Apps
that read XI2 valuators can use it; compositors that only implement the core
Wayland pointer protocol still move the cursor but cannot deliver pressure.

## Why pen and touch may do nothing

The uinput layer is not enough: the compositor must route the device to apps.

* Touch requires the compositor to advertise the `wl_seat` **touch**
  capability (`zwp_touch`/touch events).
* Pen requires the compositor to implement **tablet-v2**
  (`zwp_tablet_manager_v2`) or to bridge tablet input into Xwayland.
* A compositor may also ignore devices hot-plugged after it started.

`/api/state` now contains a `wayland` object and `padctl input status` prints
it:

```json
"wayland": {"checked": true, "display": "wayland-0",
            "pointer": true, "keyboard": true, "touch": false,
            "tablet": false}
```

Mode entries get a `warn` field when the compositor cannot deliver them, for
example:

```
Warning:  pen: the Wayland compositor does not advertise tablet (pen) input; this device cannot reach apps
Warning:  touch: the Wayland compositor does not advertise touch input; this device cannot reach apps
```

If the probe cannot run (no `wayland-info`, no display, or
`PADSTATION_WAYLAND_PROBE=0`) it reports `checked: false` and no warnings.

Measured on this host (a minimal `swc`-based compositor, `charawc`): the seat
advertises only `pointer keyboard`, even while the pen/touch uinput devices
exist. The kernel devices emit correct tablet/touch events (verified with the
self-test), but no Wayland app can receive them. On such a compositor use
`mouse`, or use `websocket` plus an app that pulls the events. Fixing pen/touch
delivery itself requires compositor support for touch and tablet-v2; the next
section describes how to add those to a compositor.

XTEST was verified separately: injecting a move changes Xwayland's pointer
coordinates (`XQueryPointer`), so it works for X11 clients only. It cannot move
the compositor's real cursor, which is why it is not a general replacement.

## Adding touch and tablet support to charawc (swc)

charawc links `libswc`, whose input layer only knows keyboard and pointer:
`libswc/seat.c` reads `libinput` events in `handle_libinput_data()` and routes
`LIBINPUT_EVENT_KEYBOARD_KEY` and the pointer/motion events, and the
`wl_seat` it exposes only ever advertises `pointer | keyboard`. Neither
`wl_touch` nor tablet-v2 is implemented, so a device the compositor does not
handle is silently ignored even though the kernel device is valid.

The input plumbing is in libswc, not in the window-manager code. The practical
way to modify it is to vendor/fork swc next to charawc and build against that
fork (patching the distro package also works, but a fork survives updates):

```
charawc/
  vendor/swc/        # fork of michaelforney/swc
  ...
```

Add the two features in this order. Touch is simpler and does not carry
pressure; tablet-v2 is what gives drawing apps pressure.

### 1. Touch (`wl_touch` + seat capability)

Files to touch in the fork: `libswc/seat.c`, `libswc/seat.h` (and
`libswc/seat.c`'s `seat_interface`/`get_touch` request).

1. **Track touch devices.** In the `struct seat`, keep a touch counter plus
the active touch points (id, surface, seat slot, client resource). In the
`LIBINPUT_EVENT_DEVICE_ADDED` / `DEVICE_REMOVED` cases:

   ```c
   if (libinput_device_has_capability(dev, LIBINPUT_DEVICE_CAP_TOUCH))
           seat->touch_devices += added ? 1 : -1;
   seat_update_capabilities(seat);
   ```

2. **Advertise the capability.** Find where swc already sends the pointer and
keyboard capabilities and add `WL_SEAT_CAPABILITY_TOUCH` when
`seat->touch_devices > 0`. Send it again on every device add/remove and when
the seat resource is created, otherwise a hot-plugged PadStation touch device
stays invisible (this is exactly the current symptom).

3. **Implement `wl_seat.get_touch`.** In the seat interface handler, create a
`wl_touch` resource for that client, store it on the seat keyed by client, and
set an implementation. `wl_touch.release` destroys it.

4. **Route libinput touch events.** In `handle_libinput_data()` add:

   | libinput event | Wayland call |
   | --- | --- |
   | `LIBINPUT_EVENT_TOUCH_DOWN` | find the surface under the point, set touch focus, `wl_touch_send_down(touch, serial, time, surface, id, wl_fixed_from_double(sx), wl_fixed_from_double(sy))` |
   | `LIBINPUT_EVENT_TOUCH_MOTION` | `wl_touch_send_motion(touch, time, id, sx, sy)` |
   | `LIBINPUT_EVENT_TOUCH_UP` | `wl_touch_send_up(touch, serial, time, id)` |
   | `LIBINPUT_EVENT_TOUCH_CANCEL` | `wl_touch_send_cancel(touch)` |
   | `LIBINPUT_EVENT_TOUCH_FRAME` | `wl_touch_send_frame(touch)` on every client with active touches |

   Coordinates: `libinput_event_touch_get_x_transformed(ev, width)` /
   `..._get_y_transformed(ev, height)` give compositor-global pixels; convert
   to surface-local by subtracting the surface position. Use
   `libinput_event_touch_get_seat_slot()` for the Wayland touch id (do not use
   the MT slot id directly unless you guarantee it is stable). Generate the
   down/up serial with `wl_display_next_serial(display)`.

5. **Focus and lifecycle.** Pick the topmost mapped surface at the touch
point (reuse the same surface-at-point helper the pointer uses), send the
touch to that surface's client, and keep it for the sequence. Send `cancel`
if the surface is unmapped/destroyed mid-sequence, and never send a `motion`
to a client that never received `down`.

Important limitation: `wl_touch` has **no pressure, tilt or tool type**. A
correct touch implementation makes the touchscreen usable (tap, drag, scroll
gestures) but cannot give drawing apps pressure. Touch pressure only travels
through tablet-v2.

### 2. Tablet-v2 (pressure, tool, eraser, tilt)

This is the protocol drawing apps use for pressure. `libswc` has no tablet
code, so add it as a new module (e.g. `libswc/tablet.c`) and hook it into the
same libinput dispatch loop.

1. **Generate the protocol.** Add `tablet-v2.xml` from wayland-protocols
(`stable/tablet/tablet-v2.xml`) and generate server code with
`wayland-scanner private-code` / `wayland-scanner server-header`; add both
files to the swc build (`local.mk`). The interfaces are
`zwp_tablet_manager_v2`, `zwp_tablet_seat_v2`, `zwp_tablet_v2`,
`zwp_tablet_tool_v2` and `zwp_tablet_pad_v2`.

2. **Create the global.** `wl_global_create(display,
&zwp_tablet_manager_v2_interface, 1, seat, tablet_manager_bind)`. The only
manager request is `get_tablet_seat(seat)`; implement it to create a
`zwp_tablet_seat_v2` resource and immediately replay the tablets and tools
that already exist, ending with `done`.

3. **Enumerate tablets.** On `LIBINPUT_EVENT_DEVICE_ADDED` with
`libinput_device_has_capability(dev, LIBINPUT_DEVICE_CAP_TABLET_TOOL)`, create
one `zwp_tablet_v2` per libinput device and send `tablet_added` to every
bound tablet seat. Fill it with `name` (`libinput_device_get_name`), `id`
(`libinput_device_get_id_vendor` / `_get_id_product`), `path`
(`libinput_device_get_sysname`) and `done`.

4. **Tools.** One `zwp_tablet_tool_v2` per tool used on that tablet, announced
with `tool_added(tool, type)`. Map libinput to protocol types:

   | libinput | zwp_tablet_tool_v2 |
   | --- | --- |
   | `LIBINPUT_TABLET_TOOL_TYPE_PEN` | `TYPE_PEN` |
   | `..._ERASER` | `TYPE_ERASER` |
   | `..._BRUSH` | `TYPE_BRUSH` |
   | `..._PENCIL` | `TYPE_PENCIL` |
   | `..._AIRBRUSH` | `TYPE_AIRBRUSH` |

   Send `hardware_serial` (`libinput_tablet_tool_get_serial`) and
   `hardware_id_wacom` (`..._get_tool_id`) where available, then `done`.

5. **Route tool events** from `handle_libinput_data()`:

   | libinput event | Wayland calls |
   | --- | --- |
   | `TABLET_TOOL_PROXIMITY` (in) | pick the surface under the tool point, `proximity_in(serial, tablet, surface)` |
   | `TABLET_TOOL_PROXIMITY` (out) | `proximity_out()` |
   | `TABLET_TOOL_AXIS` | `motion`, `pressure`, `distance`, `tilt`, `rotation`, `slider` (each only when the source reports it) |
   | `TABLET_TOOL_TIP` | `down` / `up` with a new serial; start the implicit grab on `down` |
   | `TABLET_TOOL_BUTTON` | `button(serial, button, state)` |
   | `TABLET_TOOL_FRAME` | `frame(time)` |

   Convert coordinates with
   `libinput_event_tablet_tool_get_x_transformed(ev, width)` / `_y_...` and
   send surface-local coordinates. Pressure is already normalized 0–1:
   `libinput_event_tablet_tool_get_pressure()`; send it as
   `wl_fixed_from_double(pressure)`. Distance, tilt (`get_tilt_x/y`, range
   −1..1) and rotation/slider/wheel have matching protocol events.

6. **Frames and focus.** Group every batch with exactly one
   `zwp_tablet_tool_v2.frame` after the axis/tip/button events for that
   libinput frame. Keep the tool's relationship to the focused surface even
   while out of proximity, and drive the compositor's cursor position from the
   tablet events so the surface picker works.

7. **Optional pads.** `zwp_tablet_pad_v2` is only needed for ExpressKey-style
   buttons/rings. Skip it initially; padstation only sends pen/touch.

### 3. Testing the compositor work

```sh
# seat must now list touch, and tablet-v2 must appear
wayland-info | grep -A3 "interface: 'wl_seat'"
wayland-info | grep -i tablet

# kernel side is already known-good
padctl input touches
```

Then switch each backend and check the client side:

```sh
padctl input set touch   # a wl_touch test client (e.g. wev) shows down/motion/up
padctl input set pen     # a tablet-v2 client shows proximity, pressure, tip
```

`padctl input set pen` followed by the self-test stroke emits pressure 0.7 and
0.9, so a tablet-v2 client should report those values (Xwayland maps
`zwp_tablet_manager_v2` onto XI2 tablet devices automatically, which is why
Krita/GIMP under Xwayland get pressure once the compositor implements it).

If you only need pressure in your own app and do not want to maintain the
compositor fork, `padctl input set websocket` plus the localhost event store
below is the shorter path.

## Localhost event store (`websocket` mode)

`websocket` is a real pointer mode, so it can be selected like any other
backend:

```sh
padctl input set websocket
padctl input status
```

Nothing is injected into the desktop. Every accepted stroke is stored in a
bounded in-memory buffer (last 512 events) and made available two ways:
live WebSocket push and HTTP pull.

### HTTP pull

```http
GET /api/pointer/events?after=<seq>&limit=<n>
```

* `after` – return only events with `seq` greater than this value (default 0).
* `limit` – 1–512 (default 128).

Response:

```json
{
  "ok": true,
  "seq": 412,
  "pointer_mode": "websocket",
  "pressure": true,
  "events": [
    {"type": "pointer", "seq": 411, "kind": "down",
     "x": 0.42, "y": 0.31, "w": 1024, "h": 768,
     "pressure": 0.37, "tool": "pen", "time": 1765310000.1}
  ]
}
```

Poll with the newest `seq` as `after`; no event is lost between polls because
the buffer is ordered by `seq`.

```sh
curl -s 'http://127.0.0.1:8765/api/pointer/events?after=0&limit=64' | jq .
```

### WebSocket stream

Connect to `ws://127.0.0.1:8765/ws` (standard RFC 6455 handshake, no path
parameters). On connect the server sends:

1. `{"type":"hello","pointer":"websocket-store","pointer_mode":"websocket",
   "pressure":true,"ips":[...],"port":8765,"seq":N,"smoothing":true}`
2. the last 64 stored events, in order.

After that every accepted event is pushed as its own JSON message (same record
shape as above). Events sent by the client are written to the store and
broadcast to the other clients, skipping the sender. Ping frames are answered
with pong; a `{"type":"ping"}` message gets `{"type":"pong","seq":N}`.

The iPad app itself uses this socket. A local app can connect read-only (just
do not send events) and consume pressure/tool data that Wayland pointer input
cannot carry.

### Posting events

Both the HTTP endpoint and the WebSocket accept the same event objects:

```http
POST /api/pointer
Content-Type: application/json

{"events": [
  {"type": "down", "x": 0.5, "y": 0.5, "w": 100, "h": 100,
   "pressure": 0.6, "tool": "pen"}
]}
```

`type` is `down`, `move`, `up` or `tap`; `x`/`y` are normalized 0–1; `w`/`h`
are the source dimensions; `pressure` is 0–1; `tool` is `pen`, `eraser` or
`finger` (anything else becomes `finger`). 1–512 events per batch. This works
in every mode; in `websocket` mode the events are stored but not injected.

## Environment

| Variable | Default | Meaning |
| --- | --- | --- |
| `PADSTATION_POINTER` | saved mode / `pen` | Force `pen`, `touch`, `mouse`, `websocket`, `xtest`, `log` |
| `PADSTATION_STATE` | `padstation/state` | Where `pointer-mode` and `mode` are saved |
| `PADSTATION_SMOOTH` | `1` | One-Euro pointer smoothing (`0`/`off` disables) |
| `PADSTATION_WAYLAND_PROBE` | `1` | Set `0` to skip the compositor capability probe |
| `HOST`, `PORT` | `0.0.0.0`, `8765` | HTTP/WebSocket bind address |

## Tests

```sh
python3 -m unittest tests.test_pointer_api tests.test_input_device
```

`tests/test_input_device.py` checks the uinput descriptor and emitted pressure
for each profile without touching `/dev/uinput`.
`tests/test_pointer_api.py` starts a temporary server with `PADSTATION_POINTER=log`
and covers mode switching, the batched event API and the `/api/pointer/events`
pull endpoint.
