#!/usr/bin/env python3
"""Interactive Wayland screenshot capture via org.freedesktop.portal.Screenshot.

Saves the captured PNG directly to the destination path passed as argv[1]
(inside LocalVault's RAM-backed $XDG_RUNTIME_DIR/localvault_temp_shots/) and
deletes the portal's temporary file immediately so nothing stays in ~/Pictures.
"""

import os
import shutil
import sys
import urllib.parse
import uuid

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib


def main() -> int:
    if len(sys.argv) < 2 or len(sys.argv) > 3:
        print("Usage: capture_portal.py <dest_png_path> [--full]", file=sys.stderr)
        return 2

    dest_path = sys.argv[1]
    interactive = not (len(sys.argv) == 3 and sys.argv[2] == "--full")
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()

    token = f"localvault_{uuid.uuid4().hex[:12]}"
    sender = bus.get_unique_name().lstrip(":").replace(".", "_")
    expected_req_path = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"

    loop = GLib.MainLoop()
    result_code = {"code": 1}

    def on_response(response_code, results):
        try:
            if int(response_code) != 0:
                # User cancelled or portal dismissed.
                result_code["code"] = 0
                return
            uri = str(results.get("uri", ""))
            if not uri.startswith("file://"):
                print(f"Unexpected portal URI: {uri}", file=sys.stderr)
                result_code["code"] = 1
                return
            src_path = urllib.parse.unquote(urllib.parse.urlparse(uri).path)
            if not os.path.isfile(src_path):
                print(f"Portal file not found: {src_path}", file=sys.stderr)
                result_code["code"] = 1
                return
            shutil.copyfile(src_path, dest_path)
            os.chmod(dest_path, 0o600)
            # Remove the portal's temporary copy so nothing lingers on disk.
            try:
                os.unlink(src_path)
            except OSError:
                pass
            result_code["code"] = 0
        finally:
            loop.quit()

    bus.add_signal_receiver(
        on_response,
        signal_name="Response",
        dbus_interface="org.freedesktop.portal.Request",
        bus_name="org.freedesktop.portal.Desktop",
        path=expected_req_path,
    )

    portal = bus.get_object(
        "org.freedesktop.portal.Desktop",
        "/org/freedesktop/portal/desktop",
    )
    screenshot_iface = dbus.Interface(portal, "org.freedesktop.portal.Screenshot")
    screenshot_iface.Screenshot(
        "",
        dbus.Dictionary(
            {
                "interactive": dbus.Boolean(interactive),
                "handle_token": dbus.String(token),
            },
            signature="sv",
        ),
    )

    GLib.timeout_add_seconds(60, lambda: (loop.quit(), False)[1])
    loop.run()
    return result_code["code"]


if __name__ == "__main__":
    raise SystemExit(main())
