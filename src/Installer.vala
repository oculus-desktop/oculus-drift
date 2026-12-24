/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Gets the music model through the model service, the same install AI Settings makes. The service downloads it (about
// 4 GiB), checks it and keeps it, and goes on doing so whatever Drift does; Drift asks, then follows the install, and
// picks it up again when it finds one already running (started here earlier, or in AI Settings).
public class Drift.Installer : Object {
    public const string MODEL_ID = "ace-step-1.5-turbo";

    public Marble.ModelsClient client { get; private set; default = new Marble.ModelsClient (); }
    public Marble.InstallWatch watch { get; private set; }
    public double download_gb { get; private set; default = 0; }

    public Installer () {
        watch = new Marble.InstallWatch (client, MODEL_ID);
        watch.model_name = _("Music model");
    }

    public bool busy {
        get { return watch.watching; }
    }

    // The size to show on the button, from the service's catalog
    public async void read_size () {
        try {
            var bytes = yield catalog_bytes ();
            download_gb = bytes / 1e9;
        } catch (Error e) {
            debug ("No catalog: %s", e.message);
        }
    }

    private async int64 catalog_bytes () throws Error {
        var bus = yield Bus.get (BusType.SESSION);
        var reply = yield bus.call ("com.oculusdesktop.Models1", "/com/oculusdesktop/Models1", "com.oculusdesktop.Models1",
                                    "GetCatalog", null, new VariantType ("(s)"), DBusCallFlags.NO_AUTO_START, 5000);
        string text;
        reply.get ("(s)", out text);
        var parser = new Json.Parser ();
        parser.load_from_data (text);
        var root = parser.get_root ();
        Json.Array models = root.get_node_type () == Json.NodeType.ARRAY
            ? root.get_array () : root.get_object ().get_array_member ("models");
        foreach (var n in models.get_elements ()) {
            var o = n.get_object ();
            if (o.get_string_member ("id") == MODEL_ID) return o.get_int_member ("download_bytes");
        }
        return 0;
    }
}
