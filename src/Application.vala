/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Drift.Application : Gtk.Application {
    public const string ID = "com.oculusdesktop.Drift";

    private MainWindow? window = null;
    private Radio radio;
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
        radio = new Radio ();
        mpris = new Mpris (this, radio);

        var quit_action = new SimpleAction ("quit", null);
        quit_action.activate.connect (quit);
        add_action (quit_action);
        set_accels_for_action ("app.quit", { "<Control>q" });
        set_accels_for_action ("window.close", { "<Control>w" });
        set_accels_for_action ("win.toggle", { "space" });
        set_accels_for_action ("win.next", { "n" });
        set_accels_for_action ("win.save", { "<Control>s" });
    }

    protected override void activate () {
        if (window == null) {
            window = new MainWindow (this, radio);
        }
        window.present ();
    }

    protected override void shutdown () {
        radio.shutdown ();
        base.shutdown ();
    }
}
