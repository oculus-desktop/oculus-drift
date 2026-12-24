/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Plays one file at a time with GStreamer.
public class Drift.Player : Object {
    public signal void finished ();
    public signal void failed (string message);
    // The loudness of each band of the sound being played, 0 (silent) to 1, about 25 times a second
    public signal void spectrum (float[] levels);
    public const int BANDS = 24;
    private const int FLOOR_DB = -70;

    public double volume {
        get {
            double v;
            playbin.get ("volume", out v);
            return v;
        }
        set { playbin.set ("volume", value); }
    }

    private Gst.Element playbin;
    private uint position_source = 0;
    public signal void position_changed (double seconds, double total);

    public Player () {
        playbin = Gst.ElementFactory.make ("playbin", "drift");
        var sink = Environment.get_variable ("DRIFT_AUDIO_SINK");
        if (sink != null && sink != "") {
            var element = Gst.ElementFactory.make (sink, null);
            // A sink that drops the audio must still play in real time, or a track ends at once
            if (((ObjectClass) element.get_class ()).find_property ("sync") != null) element.set ("sync", true);
            playbin.set ("audio-sink", element);
        }
        // The equalizer listens to the sound on its way to the speakers
        var analyzer = Gst.ElementFactory.make ("spectrum", "analyzer");
        if (analyzer != null) {
            analyzer.set ("bands", BANDS);
            analyzer.set ("threshold", FLOOR_DB);
            analyzer.set ("interval", (uint64) 40 * Gst.MSECOND);
            analyzer.set ("post-messages", true);
            analyzer.set ("message-magnitude", true);
            playbin.set ("audio-filter", analyzer);
        }
        var bus = playbin.get_bus ();
        bus.add_signal_watch ();
        bus.message["element"].connect ((msg) => {
            unowned var structure = msg.get_structure ();
            if (structure == null || !structure.has_name ("spectrum")) return;
            var magnitudes = structure.get_value ("magnitude");
            if (magnitudes == null) return;
            var count = (int) Gst.ValueList.get_size (magnitudes);
            var levels = new float[count];
            for (var i = 0; i < count; i++) {
                var db = Gst.ValueList.get_value (magnitudes, i).get_float ();
                levels[i] = (float) double.min (1.0, double.max (0.0, (db - FLOOR_DB) / (double) (-FLOOR_DB)));
            }
            spectrum (levels);
        });
        bus.message["eos"].connect (() => finished ());
        bus.message["error"].connect ((msg) => {
            Error e;
            string debug;
            msg.parse_error (out e, out debug);
            failed (e.message);
        });
    }

    public void play (File file) {
        playbin.set_state (Gst.State.NULL);
        playbin.set ("uri", file.get_uri ());
        playbin.set_state (Gst.State.PLAYING);
        if (position_source == 0) {
            position_source = Timeout.add (500, report_position);
        }
    }

    public void pause () {
        playbin.set_state (Gst.State.PAUSED);
    }

    public void resume () {
        playbin.set_state (Gst.State.PLAYING);
    }

    public void stop () {
        playbin.set_state (Gst.State.NULL);
        if (position_source != 0) {
            Source.remove (position_source);
            position_source = 0;
        }
    }

    private bool report_position () {
        int64 pos = 0;
        int64 dur = 0;
        if (playbin.query_position (Gst.Format.TIME, out pos) && playbin.query_duration (Gst.Format.TIME, out dur)) {
            position_changed ((double) pos / Gst.SECOND, (double) dur / Gst.SECOND);
        }
        return Source.CONTINUE;
    }
}
