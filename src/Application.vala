/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Drift.Application : Gtk.Application {
    public const string ID = "com.oculusdesktop.Drift";

    private MainWindow? window = null;
    private Radio? radio = null;
    private Mpris? mpris = null;

    public Application () {
        Object (application_id: ID, flags: ApplicationFlags.DEFAULT_FLAGS);
    }

    protected override void startup () {
        base.startup ();
        Granite.init ();
        var style = new Gtk.CssProvider ();
        style.load_from_string ("""
            .drift-equalizer { color: @accent_color; }
            flowboxchild { border-radius: 6px; }
            flowboxchild:selected { background-color: color-mix(in srgb, @accent_color 25%, transparent); color: inherit; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), style,
                                                   Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        Gtk.Window.set_default_icon_name (ID);

        var quit_action = new SimpleAction ("quit", null);
        quit_action.activate.connect (quit);
        add_action (quit_action);
        set_accels_for_action ("app.quit", { "<Control>q" });
        set_accels_for_action ("window.close", { "<Control>w" });
        // Space and N are handled by the window after the focused widget, so they can still be typed into the description box
        set_accels_for_action ("win.save", { "<Control>s" });
    }


    private bool checking = false;
    private bool answered = false;
    private bool ai_on = false;
    private AiOffDialog? off_dialog = null;

    // Hold the app until we know whether AI is on: with AI off it shows only a dialog that says so (no window of the app)
    protected override void activate () {
        if (answered) {
            if (ai_on) show_window ();
            else show_ai_off ();
            return;
        }
        if (checking) return;
        checking = true;
        hold ();
        AiCheck.is_on.begin ((obj, res) => {
            ai_on = AiCheck.is_on.end (res);
            answered = true;
            if (ai_on) {
                begin_session ();
                show_window ();
            } else {
                show_ai_off ();
            }
            release ();
        });
    }

    // The app stays alive while the dialog is open and ends when it closes
    private void show_ai_off () {
        if (off_dialog == null) {
            off_dialog = new AiOffDialog ();
            off_dialog.close_request.connect (() => {
                off_dialog = null;
                return false;
            });
            add_window (off_dialog);
        }
        off_dialog.present ();
    }

    private void begin_session () {
        radio = new Radio ();
        mpris = new Mpris (this, radio);
    }

    private void show_window () {
        if (window == null) window = new MainWindow (this, radio);
        window.present ();
    }


    protected override void shutdown () {
        if (radio != null) radio.shutdown ();
        base.shutdown ();
    }
}
