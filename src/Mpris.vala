/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Lets the media keys, the panel and other players' controls see and drive Drift (the MPRIS 2 interfaces).

[DBus (name = "org.mpris.MediaPlayer2")]
public class Drift.MprisRoot : Object {
    private Application app;

    public MprisRoot (Application app) {
        this.app = app;
    }

    public bool can_quit { get { return true; } }
    public bool can_raise { get { return true; } }
    public bool has_track_list { get { return false; } }
    public string identity { owned get { return "Drift"; } }
    public string desktop_entry { owned get { return Application.ID; } }
    public string[] supported_uri_schemes { owned get { return {}; } }
    public string[] supported_mime_types { owned get { return {}; } }

    public void raise () throws DBusError, IOError {
        app.activate ();
    }

    public void quit () throws DBusError, IOError {
        app.quit ();
    }
}

[DBus (name = "org.mpris.MediaPlayer2.Player")]
public class Drift.MprisPlayer : Object {
    private Radio radio;
    private int tracks = 0;
    private int64 position_us = 0;
    // Set once the object is on the bus; the sound indicator and the media keys learn of changes from the signal below
    internal DBusConnection? connection = null;

    public MprisPlayer (Radio radio) {
        this.radio = radio;
        radio.state_changed.connect (() => announce ({ "PlaybackStatus", "CanGoNext", "CanPause" }));
    }

    // Sends org.freedesktop.DBus.Properties.PropertiesChanged with the current values of the named properties
    internal void announce (string[] names) {
        if (connection == null) return;
        var changed = new VariantBuilder (new VariantType ("a{sv}"));
        foreach (var name in names) {
            switch (name) {
                case "PlaybackStatus": changed.add ("{sv}", name, new Variant.string (playback_status)); break;
                case "CanGoNext": changed.add ("{sv}", name, new Variant.boolean (can_go_next)); break;
                case "CanPause": changed.add ("{sv}", name, new Variant.boolean (can_pause)); break;
                case "Metadata": changed.add ("{sv}", name, metadata_variant ()); break;
            }
        }
        try {
            connection.emit_signal (null, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                new Variant ("(sa{sv}as)", "org.mpris.MediaPlayer2.Player", changed, new VariantBuilder (new VariantType ("as"))));
        } catch (Error e) {
            warning ("Could not tell the media controls what changed: %s", e.message);
        }
    }

    private Variant metadata_variant () {
        var builder = new VariantBuilder (new VariantType ("a{sv}"));
        var table = metadata;
        table.foreach ((k, v) => builder.add ("{sv}", k, v));
        return builder.end ();
    }

    public string playback_status {
        owned get {
            switch (radio.state) {
                case State.PLAYING: return "Playing";
                case State.PAUSED: return "Paused";
                default: return "Stopped";
            }
        }
    }

    public double rate { get { return 1.0; } }
    public double minimum_rate { get { return 1.0; } }
    public double maximum_rate { get { return 1.0; } }
    public int64 position { get { return position_us; } }
    public bool can_go_next { get { return can_control_track (); } }
    public bool can_go_previous { get { return false; } }
    public bool can_play { get { return true; } }
    public bool can_pause { get { return can_control_track (); } }
    public bool can_seek { get { return false; } }
    public bool can_control { get { return true; } }

    public double volume {
        get { return radio.player.volume; }
        set { radio.player.volume = double.max (0, double.min (1, value)); }
    }

    public HashTable<string, Variant> metadata {
        owned get {
            var table = new HashTable<string, Variant> (str_hash, str_equal);
            if (radio.current != null) {
                table["mpris:trackid"] = new Variant.object_path ("/com/oculusdesktop/Drift/track/%d".printf (tracks));
                table["xesam:title"] = radio.current.caption;
                table["xesam:album"] = radio.current.station_name;
                table["xesam:artist"] = new string[] { "Drift" };
            } else {
                table["mpris:trackid"] = new Variant.object_path ("/org/mpris/MediaPlayer2/TrackList/NoTrack");
            }
            return table;
        }
    }

    // Playing and paused are the only states in which a track is there to control
    private bool can_control_track () {
        return radio.state == State.PLAYING || radio.state == State.PAUSED;
    }

    internal void track_changed () {
        tracks++;
    }

    internal void follow_position () {
        radio.player.position_changed.connect ((seconds, total) => position_us = (int64) (seconds * 1000000));
    }

    public void play_pause () throws DBusError, IOError {
        radio.toggle ();
    }

    public void play () throws DBusError, IOError {
        if (radio.state != State.PLAYING) radio.toggle ();
    }

    public void pause () throws DBusError, IOError {
        if (radio.state == State.PLAYING) radio.toggle ();
    }

    public void stop () throws DBusError, IOError {
        if (radio.state == State.PLAYING) radio.toggle ();
    }

    public void next () throws DBusError, IOError {
        radio.skip ();
    }

    // Generated music cannot be rewound, sought or opened from a link
    public void previous () throws DBusError, IOError {}
    public void seek (int64 offset) throws DBusError, IOError {}
    public void set_position (ObjectPath track, int64 position) throws DBusError, IOError {}
    public void open_uri (string uri) throws DBusError, IOError {}
}

public class Drift.Mpris : Object {
    private const string NAME = "org.mpris.MediaPlayer2.com.oculusdesktop.Drift";
    private const string PATH = "/org/mpris/MediaPlayer2";

    private MprisRoot root;
    private MprisPlayer player;

    public Mpris (Application app, Radio radio) {
        root = new MprisRoot (app);
        player = new MprisPlayer (radio);
        player.follow_position ();
        radio.track_changed.connect (() => {
            player.track_changed ();
            player.announce ({ "Metadata", "PlaybackStatus" });
        });
        Bus.own_name (BusType.SESSION, NAME, BusNameOwnerFlags.NONE, (c, n) => {
            try {
                c.register_object (PATH, root);
                c.register_object (PATH, player);
                player.connection = c;
            } catch (Error e) {
                warning ("Could not publish the media controls: %s", e.message);
            }
        }, null, (c, n) => warning ("Could not own %s: media keys will not reach Drift", n));
    }
}
