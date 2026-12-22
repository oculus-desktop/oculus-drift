/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Whether the computer is running on battery, from UPower.
public class Drift.Power : Object {
    public bool on_battery { get; private set; default = false; }

    private DBusProxy? proxy = null;

    public Power () {
        if (Environment.get_variable ("DRIFT_ON_BATTERY") != null) {
            on_battery = Environment.get_variable ("DRIFT_ON_BATTERY") == "1";
            return;
        }
        try {
            proxy = new DBusProxy.for_bus_sync (BusType.SYSTEM, DBusProxyFlags.NONE, null,
                "org.freedesktop.UPower", "/org/freedesktop/UPower", "org.freedesktop.UPower");
            proxy.g_properties_changed.connect (read);
            read ();
        } catch (Error e) {
            debug ("No UPower: %s", e.message);
        }
    }

    private void read () {
        var v = proxy.get_cached_property ("OnBattery");
        on_battery = v != null && v.get_boolean ();
    }
}
