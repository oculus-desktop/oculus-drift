/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Drift.MainWindow : Gtk.ApplicationWindow {
    private Radio radio;
    private GLib.Settings settings;

    private Gtk.Stack stack;
    private Gtk.Label station_label;
    private Gtk.Label caption_label;
    private Gtk.Label status_label;
    private Gtk.Button play_button;
    private Gtk.Button next_button;
    private Gtk.Button save_button;
    private Equalizer equalizer;
    private Gtk.Scale progress;
    private Gtk.Label time_label;
    private Gtk.Button battery_button;
    private Granite.Placeholder placeholder;
    private Gtk.Button placeholder_button;
    private Gtk.FlowBox station_box;
    private Gtk.Entry custom_entry;
    private Granite.Toast toast;
    private Marble.InstallView install_view;
    private Installer installer = new Installer ();
    private bool looking_for_install = false;
    private bool updating = false;

    public MainWindow (Gtk.Application application, Radio radio) {
        Object (application: application, title: _("Drift"), default_width: 520, default_height: 720);
        this.radio = radio;
        settings = new GLib.Settings (Application.ID);
        radio.allow_battery = settings.get_boolean ("play-on-battery");
        radio.track_minutes = settings.get_double ("track-minutes");
        radio.player.volume = settings.get_double ("volume");
        build ();
        // Start on Play, so Space does what it says; on the stations it would pick one again
        set_focus (play_button);

        radio.state_changed.connect (update);
        radio.track_changed.connect (update);
        radio.player.position_changed.connect (on_position);

        var s = Station.find (settings.get_string ("station")) ?? Station.all ()[0];
        select_station (s);
        update ();

        // For checking the window off-screen: DRIFT_SCREENSHOT=<file>[,<seconds>] saves the window and quits
        var shot = Environment.get_variable ("DRIFT_SCREENSHOT");
        if (shot != null) {
            var parts = shot.split (",");
            Timeout.add_seconds (parts.length > 1 ? (uint) int.parse (parts[1]) : 6, () => {
                save_screenshot (parts[0]);
                return Source.REMOVE;
            });
        }
    }

    private void save_screenshot (string path) {
        var paintable = new Gtk.WidgetPaintable (this);
        var snapshot = new Gtk.Snapshot ();
        paintable.snapshot (snapshot, get_width (), get_height ());
        var node = snapshot.free_to_node ();
        var texture = get_native ().get_renderer ().render_texture (node, null);
        texture.save_to_png (path);
        print ("saved %s\n", path);
        application.quit ();
    }

    private void build () {
        var header = new Gtk.HeaderBar ();
        header.add_css_class (Granite.STYLE_CLASS_FLAT);

        // Now playing
        station_label = new Gtk.Label ("") { xalign = 0.5f };
        station_label.add_css_class ("title-2");
        caption_label = new Gtk.Label ("") {
            xalign = 0.5f,
            wrap = true,
            max_width_chars = 40,
            justify = CENTER,
            lines = 3,
            ellipsize = END
        };
        caption_label.add_css_class (Granite.CssClass.DIM);
        status_label = new Gtk.Label ("") { xalign = 0.5f, wrap = true, justify = CENTER };

        var art = new Gtk.Image.from_icon_name (Application.ID) {
            pixel_size = 128,
            margin_top = 12
        };

        equalizer = new Equalizer () { margin_top = 6 };
        radio.player.spectrum.connect (equalizer.feed);

        progress = new Gtk.Scale.with_range (HORIZONTAL, 0, 1, 0.01) {
            draw_value = false,
            sensitive = false,
            hexpand = true
        };
        time_label = new Gtk.Label ("") { xalign = 1 };
        time_label.add_css_class (Granite.CssClass.DIM);
        time_label.add_css_class (Granite.CssClass.NUMERIC);

        play_button = new Gtk.Button.from_icon_name ("media-playback-start-symbolic") {
            tooltip_text = _("Play or pause")
        };
        play_button.add_css_class (Granite.CssClass.CIRCULAR);
        play_button.add_css_class (Granite.CssClass.SUGGESTED);
        play_button.set_size_request (56, 56);
        play_button.clicked.connect (radio.toggle);

        next_button = new Gtk.Button.from_icon_name ("media-skip-forward-symbolic") {
            tooltip_text = _("Next track")
        };
        // Plain on the background: only Play is a filled circle
        next_button.add_css_class ("flat");
        next_button.set_size_request (40, 40);
        next_button.clicked.connect (radio.skip);

        save_button = new Gtk.Button.from_icon_name ("document-save-symbolic") {
            tooltip_text = _("Keep this track in your Music folder")
        };
        // Plain on the background: only Play is a filled circle
        save_button.add_css_class ("flat");
        save_button.set_size_request (40, 40);
        save_button.clicked.connect (save);

        var volume = new Gtk.Scale.with_range (HORIZONTAL, 0, 1, 0.05) {
            draw_value = false,
            width_request = 120,
            tooltip_text = _("Volume")
        };
        volume.set_value (radio.player.volume);
        volume.value_changed.connect (() => {
            radio.player.volume = volume.get_value ();
            settings.set_double ("volume", volume.get_value ());
        });

        var controls = new Gtk.Box (HORIZONTAL, 12) { halign = CENTER, valign = CENTER };
        controls.append (save_button);
        controls.append (play_button);
        controls.append (next_button);

        var volume_row = new Gtk.Box (HORIZONTAL, 6) { halign = CENTER };
        volume_row.append (new Gtk.Image.from_icon_name ("audio-volume-medium-symbolic"));
        volume_row.append (volume);

        battery_button = new Gtk.Button.with_label (_("Play on Battery Anyway")) {
            halign = CENTER,
            visible = false
        };
        battery_button.clicked.connect (() => radio.play_on_battery_now ());

        var now = new Gtk.Box (VERTICAL, 8) {
            margin_start = 24,
            margin_end = 24,
            margin_top = 12
        };
        now.append (art);
        now.append (equalizer);
        now.append (station_label);
        now.append (caption_label);
        now.append (status_label);
        now.append (battery_button);
        now.append (progress);
        now.append (time_label);
        now.append (controls);
        now.append (volume_row);

        // Stations
        station_box = new Gtk.FlowBox () {
            selection_mode = SINGLE,
            max_children_per_line = 4,
            min_children_per_line = 2,
            homogeneous = true,
            column_spacing = 6,
            row_spacing = 6,
            margin_start = 18,
            margin_end = 18
        };
        foreach (var s in Station.all ()) {
            var item = new Gtk.Box (VERTICAL, 4) { margin_top = 8, margin_bottom = 8 };
            item.append (new Gtk.Image.from_icon_name (s.icon));
            item.append (new Gtk.Label (s.name));
            var child = new Gtk.FlowBoxChild () { child = item, name = s.id };
            station_box.append (child);
        }
        station_box.child_activated.connect ((c) => {
            var s = Station.find (c.name);
            if (s != null) select_station (s);
        });

        custom_entry = new Gtk.Entry () {
            placeholder_text = _("Or describe the music you want…"),
            margin_start = 18,
            margin_end = 18,
            margin_bottom = 18
        };
        custom_entry.activate.connect (() => {
            var text = custom_entry.text.strip ();
            if (text != "") {
                station_box.unselect_all ();
                radio.tune_custom (text);
            }
        });

        var player_page = new Gtk.Box (VERTICAL, 12);
        player_page.append (now);
        player_page.append (new Gtk.Separator (HORIZONTAL));
        player_page.append (new Granite.HeaderLabel (_("Stations")) { margin_start = 18 });
        player_page.append (station_box);
        player_page.append (custom_entry);

        // When the service or the model is missing
        placeholder = new Granite.Placeholder ("") { vexpand = true };
        placeholder_button = placeholder.append_button (new ThemedIcon ("preferences-system"), _("Open AI Settings"), "");
        // It holds only a label here, so it needs a frame to look like a button
        placeholder_button.has_frame = true;
        placeholder_button.clicked.connect (on_placeholder_button);
        // The download the service is making, in every state of it: the same card in every app that needs a model
        install_view = new Marble.InstallView (installer.watch) { visible = false, vexpand = true };
        installer.watch.changed.connect (update);
        installer.watch.finished.connect (on_install_finished);
        installer.read_size.begin ();

        stack = new Gtk.Stack ();
        stack.add_named (new Gtk.ScrolledWindow () { child = player_page, hscrollbar_policy = NEVER }, "player");
        var placeholder_box = new Gtk.Box (VERTICAL, 0);
        placeholder_box.append (placeholder);
        placeholder_box.append (install_view);
        stack.add_named (placeholder_box, "placeholder");

        toast = new Granite.Toast ("");
        var overlay = new Gtk.Overlay () { child = stack };
        overlay.add_overlay (toast);
        // A flat window, which Stained Glass turns to glass: the header bar is part of the page
        titlebar = new Gtk.Grid () { visible = false };
        var page = new Marble.FlatPage ();
        page.append (header);
        overlay.vexpand = true;
        page.append (overlay);
        child = page;

        // Space plays and pauses and N skips, but only when nothing that takes text has the focus, and after the focused
        // widget has had its turn (a button keeps its own Space). A shortcut would swallow them before the description box
        var keys = new Gtk.EventControllerKey () { propagation_phase = BUBBLE };
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (focus_widget is Gtk.Editable) return false;
            if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK)) != 0) return false;
            if (keyval == Gdk.Key.space) {
                radio.toggle ();
                return true;
            }
            if (keyval == Gdk.Key.n || keyval == Gdk.Key.N) {
                radio.skip ();
                return true;
            }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        var save_action = new SimpleAction ("save", null);
        save_action.activate.connect (save);
        add_action (save_action);
    }

    private void select_station (Station s) {
        updating = true;
        for (var c = station_box.get_first_child (); c != null; c = c.get_next_sibling ()) {
            if (c is Gtk.FlowBoxChild && c.name == s.id) station_box.select_child ((Gtk.FlowBoxChild) c);
        }
        updating = false;
        settings.set_string ("station", s.id);
        radio.tune_station (s);
    }

    private void on_placeholder_button () {
        if (radio.state == State.NO_MODEL) {
            installer.watch.start.begin ();
            update ();
        } else {
            open_ai_settings ();
        }
    }

    // The install is over. Installed: the music starts. Failed: the card says why and offers another try. Cancelled: the
    // button comes back.
    private void on_install_finished (bool installed, string error) {
        if (installed) {
            radio.retry ();
        }
        update ();
    }

    // A model that is installing (started here before, in another app or in AI Settings) is followed, not offered again
    private void look_for_install () {
        if (looking_for_install || installer.busy) return;
        looking_for_install = true;
        installer.watch.attach.begin ((obj, res) => {
            var found = installer.watch.attach.end (res);
            looking_for_install = false;
            if (!found && radio.state == State.INSTALLING) {
                // It ended between the answer and the look: try the music again in a moment
                Timeout.add_seconds (2, () => {
                    if (radio.state == State.INSTALLING && !installer.busy) radio.retry ();
                    return Source.REMOVE;
                });
            }
        });
    }

    private void open_ai_settings () {
        try {
            AppInfo.launch_default_for_uri ("settings://system/ai", null);
        } catch (Error e) {
            warning ("Could not open the AI settings: %s", e.message);
        }
    }

    private void save () {
        try {
            var dest = radio.save_current ();
            if (dest != null) {
                toast.title = _("Saved to Music, Drift");
                toast.send_notification ();
            }
        } catch (Error e) {
            toast.title = _("Could not save the track");
            toast.send_notification ();
        }
    }

    private static string format_time (double seconds) {
        int s = (int) seconds;
        return "%d:%02d".printf (s / 60, s % 60);
    }

    private void on_position (double pos, double total) {
        progress.set_range (0, total > 0 ? total : 1);
        progress.set_value (pos);
        time_label.label = "%s / %s".printf (format_time (pos), format_time (total));
    }

    private void update () {
        var state = radio.state;

        if (state == State.NO_MODEL || state == State.INSTALLING) look_for_install ();
        var failed_install = installer.watch.status != null && installer.watch.status.state == "failed";
        if ((state == State.NO_MODEL || state == State.INSTALLING) && (installer.busy || failed_install)) {
            install_view.visible = true;
            placeholder.visible = false;
            stack.visible_child_name = "placeholder";
            return;
        }
        install_view.visible = false;
        placeholder.visible = true;
        if (state == State.INSTALLING) {
            placeholder.title = _("Getting the Music Model");
            placeholder.description = _("The music model is being installed.");
            placeholder_button.child = new Gtk.Label (_("Open AI Settings"));
            stack.visible_child_name = "placeholder";
            return;
        }
        if (state == State.NO_SERVICE || state == State.NO_MODEL) {
            placeholder.title = state == State.NO_MODEL ? _("Get the Music Model") : _("Turn on AI");
            placeholder.description = state == State.NO_MODEL
                ? _("Drift makes music with a model that runs on this computer. Install it here, or manage models in AI Settings.")
                : _("Drift makes music with the model service, which is not running. Open AI Settings to check it.");
            // The button installs the model itself; only a stopped service needs Settings
            var label = state == State.NO_MODEL
                ? (installer.download_gb > 0
                    ? _("Install Music Model (%.1f GB)").printf (installer.download_gb)
                    : _("Install Music Model"))
                : _("Open AI Settings");
            placeholder_button.child = new Gtk.Label (label);
            stack.visible_child_name = "placeholder";
            return;
        }
        stack.visible_child_name = "player";

        station_label.label = radio.current != null ? radio.current.station_name : radio.station_name;
        caption_label.label = radio.current != null ? radio.current.caption : "";

        switch (state) {
            case State.LOADING:
                status_label.label = _("Making the next track…");
                break;
            case State.WAITING_FOR_CHARGER:
            case State.FAILED:
                status_label.label = radio.message;
                break;
            case State.PAUSED:
                status_label.label = _("Paused");
                break;
            default:
                status_label.label = "";
                break;
        }
        status_label.visible = status_label.label != "";
        battery_button.visible = state == State.WAITING_FOR_CHARGER;

        var playing = state == State.PLAYING;
        play_button.icon_name = playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic";
        var has_track = radio.current != null;
        next_button.sensitive = has_track;
        save_button.sensitive = has_track;
        if (!has_track) {
            progress.set_value (0);
            time_label.label = "";
        }
    }
}
