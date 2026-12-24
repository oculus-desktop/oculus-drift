/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Bars that follow the music: each one is a band of the sound, rising at once and falling smoothly.
public class Drift.Equalizer : Gtk.DrawingArea {
    private float[] target = new float[Player.BANDS];
    private float[] shown = new float[Player.BANDS];
    private int64 last_data = 0;
    private uint tick = 0;

    public Equalizer () {
        Object (width_request: 260, height_request: 48, halign: Gtk.Align.CENTER, hexpand: false);
        set_draw_func (draw);
        add_css_class ("drift-equalizer");
        // The animation only runs while the widget is on screen
        map.connect (() => { tick = add_tick_callback (on_tick); });
        unmap.connect (() => {
            if (tick != 0) remove_tick_callback (tick);
            tick = 0;
        });
    }

    // New levels from the player
    public void feed (float[] levels) {
        last_data = get_monotonic_time ();
        for (var i = 0; i < target.length; i++) {
            // Music has little energy in its high bands, so the quiet levels are lifted to keep every bar alive
            var level = i < levels.length ? levels[i] : 0.0f;
            target[i] = level * (2.0f - level);
        }
    }

    // The bars sink to nothing when the music stops
    public void silence () {
        for (var i = 0; i < target.length; i++) target[i] = 0;
    }

    private bool on_tick (Gtk.Widget widget, Gdk.FrameClock clock) {
        // No new data for a moment means paused or between tracks
        if (get_monotonic_time () - last_data > 250000) silence ();
        var moving = false;
        for (var i = 0; i < shown.length; i++) {
            var diff = target[i] - shown[i];
            shown[i] += diff > 0 ? diff * 0.6f : diff * 0.12f;
            if (diff > 0.002f || diff < -0.002f) moving = true;
        }
        if (moving) queue_draw ();
        return Source.CONTINUE;
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        var color = area.get_color ();
        var n = shown.length;
        var gap = 3.0;
        var bar = (width - gap * (n - 1)) / n;
        for (var i = 0; i < n; i++) {
            // Every bar is at least a dot, so the row reads as an equalizer even when it is quiet
            var h = double.max (bar, shown[i] * height);
            var x = i * (bar + gap);
            var y = height - h;
            var radius = double.min (bar / 2, h / 2);
            cr.new_sub_path ();
            cr.arc (x + radius, y + radius, radius, Math.PI, 1.5 * Math.PI);
            cr.arc (x + bar - radius, y + radius, radius, 1.5 * Math.PI, 2 * Math.PI);
            cr.arc (x + bar - radius, y + h - radius, radius, 0, 0.5 * Math.PI);
            cr.arc (x + radius, y + h - radius, radius, 0.5 * Math.PI, Math.PI);
            cr.close_path ();
            // The accent colour, paler where the band is quiet and full where it is loud
            cr.set_source_rgba (color.red, color.green, color.blue, 0.3 + 0.7 * shown[i]);
            cr.fill ();
        }
    }
}
