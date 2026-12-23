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
            flowboxchild { border-radius: 6px; }
            flowboxchild:selected { background-color: color-mix(in srgb, var(--selected-bg-color) 25%, transparent); color: inherit; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), style,
                                                   Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        Gtk.Window.set_default_icon_name (ID);

        var quit_action = new SimpleAction ("quit", null);
        quit_action.activate.connect (quit);
        add_action (quit_action);
        set_accels_for_action ("app.quit", { "<Control>q" });
        set_accels_for_action ("window.close", { "<Control>w" });
        set_accels_for_action ("win.toggle", { "space" });
        set_accels_for_action ("win.next", { "n" });
        set_accels_for_action ("win.save", { "<Control>s" });
    }


    private bool checking = false;
    private bool answered = false;
    private bool ai_on = false;

    // Hold the app until we know whether AI is on: with AI off it quits without ever showing a window
    protected override void activate () {
        if (answered) {
            if (ai_on) show_window ();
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
            }
            release ();
            if (!ai_on) quit ();
        });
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
