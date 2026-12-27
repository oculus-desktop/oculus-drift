/* Drift against a stand-in for the desktop's model service, playing into a sink that drops the sound, on a bus of the
 * test's own. Every case finds the service and the settings as they started. */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

delegate bool Condition ();

void wait_for (owned Condition done) {
    var until = get_monotonic_time () + 20 * TimeSpan.SECOND;
    while (!done ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, until);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

void settle (int milliseconds = 200) {
    var until = get_monotonic_time () + milliseconds * TimeSpan.MILLISECOND;
    wait_for (() => get_monotonic_time () > until);
}

/* The service: the music socket, and the D-Bus name an app asks to install a model */

class FakeService : Object {
    public uint generate_status = 200;
    public bool ai_enabled = true;
    public string install_state = "";
    public bool installed = false;
    public int made = 0;
    public string last_request = "";
    public string[] calls = {};

    private Soup.Server server = new Soup.Server (null, null);
    public string socket;

    public void listen (string dir) throws Error {
        socket = Path.build_filename (dir, "api.sock");
        server.add_handler (null, (s, message, path) => {
            if (path == "/oculus/v1/status") {
                answer (message, "{\"enabled\": %s}".printf (ai_enabled.to_string ()));
            } else if (path == "/oculus/v1/installs") {
                answer (message, install_state == "" ? "{\"installs\": []}"
                    : "{\"installs\": [{\"id\": \"%s\", \"state\": \"%s\", \"done\": 1, \"total\": 4}]}"
                      .printf (Drift.Installer.MODEL_ID, install_state));
            } else if (path == "/v1/models") {
                answer (message, installed ? "{\"data\": [{\"id\": \"%s\"}]}".printf (Drift.Installer.MODEL_ID) : "{\"data\": []}");
            } else if (path == "/oculus/v1/music/generate") {
                var body = message.get_request_body ().flatten ();
                last_request = ((string) body.get_data ()).substring (0, (long) body.get_size ());
                made++;
                if (generate_status != 200) {
                    message.set_status (generate_status, null);
                    return;
                }
                message.set_status (200, null);
                message.set_response ("audio/wav", Soup.MemoryUse.COPY, tone (1.5));
            } else {
                message.set_status (404, null);
            }
        });
        server.listen (new UnixSocketAddress (socket), 0);
    }

    private static void answer (Soup.ServerMessage message, string json) {
        message.set_status (200, null);
        message.set_response ("application/json", Soup.MemoryUse.COPY, json.data);
    }

    private static uint8[] tone (double seconds) {
        const int RATE = 8000;
        var samples = (int) (seconds * RATE);
        var stream = new MemoryOutputStream.resizable ();
        var out = new DataOutputStream (stream) { byte_order = DataStreamByteOrder.LITTLE_ENDIAN };
        try {
            out.put_string ("RIFF");
            out.put_uint32 (36 + samples * 2);
            out.put_string ("WAVEfmt ");
            out.put_uint32 (16);
            out.put_uint16 (1);
            out.put_uint16 (1);
            out.put_uint32 (RATE);
            out.put_uint32 (RATE * 2);
            out.put_uint16 (2);
            out.put_uint16 (16);
            out.put_string ("data");
            out.put_uint32 (samples * 2);
            for (var i = 0; i < samples; i++) {
                out.put_int16 ((int16) (8000 * Math.sin (2 * Math.PI * 440 * i / RATE)));
            }
            out.close ();
        } catch (Error e) {
            error (e.message);
        }
        var bytes = stream.steal_as_bytes ();
        return bytes.get_data ();
    }
}

[DBus (name = "com.oculusdesktop.Models1")]
class FakeModels : Object {
    public string get_catalog () throws Error {
        return "{\"models\": [{\"id\": \"other\", \"download_bytes\": 1}, {\"id\": \"%s\", \"download_bytes\": 4200000000}]}"
            .printf (Drift.Installer.MODEL_ID);
    }

    public void start_install (string id) throws Error {
        service.calls += "install " + id;
        service.install_state = "downloading";
    }

    public void cancel_install (string id) throws Error {
        service.install_state = "";
    }
}

FakeService service;
string home;
GenericArray<Drift.Radio> radios;
/* Kept for the whole process and only stopped: disposing of a TestDBus waits half a minute for the shared connections */
TestDBus test_bus;

/* A radio which the case's tear down shuts down, if the case has not */
Drift.Radio new_radio () {
    var radio = new Drift.Radio ();
    radios.add (radio);
    return radio;
}

/* Radio on its own */

void test_stations () {
    var seen = new GenericSet<string> (str_hash, str_equal);
    foreach (var station in Drift.Station.all ()) {
        assert_true (seen.add (station.id));
        assert_true (station.pick () in station.captions);
        assert_cmpstr (Drift.Station.find (station.id).name, CompareOperator.EQ, station.name);
    }
    assert_null (Drift.Station.find ("polka"));
}

string cached () {
    var names = "";
    try {
        var dir = Dir.open (Path.build_filename (Environment.get_user_cache_dir (), "drift"));
        string? name;
        while ((name = dir.read_name ()) != null) {
            names += name + " ";
        }
    } catch (Error e) {
        error (e.message);
    }
    return names;
}

/* Each way the service can fail to make music has its own state */
void test_radio_errors () {
    var radio = new_radio ();
    uint[] statuses = { 409, 404, 500 };
    Drift.State[] states = { INSTALLING, NO_MODEL, FAILED };
    service.generate_status = statuses[0];
    radio.tune_station (Drift.Station.find ("piano"));
    assert_cmpint (radio.state, CompareOperator.EQ, Drift.State.LOADING);
    for (var i = 0; i < statuses.length; i++) {
        service.generate_status = statuses[i];
        if (i > 0) {
            radio.retry ();
        }
        wait_for (() => radio.state == states[i]);
        assert_cmpstr (radio.message, CompareOperator.NE, "");
    }
    assert_null (radio.current);
    assert_null (radio.save_current ());

    // Nothing answers at all
    FileUtils.rename (service.socket, service.socket + ".away");
    var alone = new_radio ();
    alone.tune_custom ("rain on a tin roof");
    wait_for (() => alone.state == NO_SERVICE);
    FileUtils.rename (service.socket + ".away", service.socket);

    // Play tries again
    service.generate_status = 200;
    alone.toggle ();
    wait_for (() => alone.state == PLAYING);
    assert_true ("rain on a tin roof" in service.last_request);
}

void test_radio_plays () {
    var radio = new_radio ();
    radio.track_minutes = 0.5;
    radio.player.volume = 0.25;
    var heard = 0;
    double total = 0;
    radio.player.spectrum.connect ((levels) => {
        assert_cmpint (levels.length, CompareOperator.EQ, Drift.Player.BANDS);
        heard++;
    });
    radio.player.position_changed.connect ((position, length) => total = length);
    // Nothing to do without a station
    radio.toggle ();
    radio.skip ();
    assert_cmpint (radio.state, CompareOperator.EQ, Drift.State.IDLE);

    radio.tune_station (Drift.Station.find ("jazz"));
    wait_for (() => radio.state == PLAYING);
    assert_cmpstr (radio.current.station_name, CompareOperator.EQ, "Jazz café");
    assert_true (radio.current.caption in Drift.Station.find ("jazz").captions);
    // (once any request left over from the radios before has been and gone)
    settle (300);
    assert_true ("\"duration\":30" in service.last_request);
    assert_true ("[Instrumental]" in service.last_request);
    var first = radio.current;
    wait_for (() => heard > 0 && total > 1);

    radio.toggle ();
    assert_cmpint (radio.state, CompareOperator.EQ, Drift.State.PAUSED);
    radio.toggle ();
    assert_cmpint (radio.state, CompareOperator.EQ, Drift.State.PLAYING);

    // When a track ends the next one, made meanwhile, starts and the old file goes
    wait_for (() => radio.current != null && radio.current != first);
    wait_for (() => !first.file.query_exists ());

    var second = radio.current;
    radio.skip ();
    assert_true (radio.current != second);

    var saved = radio.save_current ();
    if (radio.current != null) {
        assert_true (saved.get_path ().has_prefix (home));
        assert_true (saved.query_exists ());
        assert_true (saved.get_basename ().has_prefix ("Jazz café "));
    }
    radio.shutdown ();
    assert_cmpstr (cached (), CompareOperator.EQ, "");
}

void test_radio_battery () {
    Environment.set_variable ("DRIFT_ON_BATTERY", "1", true);
    settle (300);
    var made = service.made;
    var radio = new_radio ();
    Environment.unset_variable ("DRIFT_ON_BATTERY");
    assert_true (radio.on_battery);
    radio.tune_station (Drift.Station.find ("lofi"));
    assert_cmpint (radio.state, CompareOperator.EQ, Drift.State.WAITING_FOR_CHARGER);
    settle ();
    assert_cmpint (service.made, CompareOperator.EQ, made);
    radio.play_on_battery_now ();
    wait_for (() => radio.state == PLAYING);
}

/* The whole app */

Drift.Application app;

Gtk.Window window_of (Type type) {
    Gtk.Window? found = null;
    wait_for (() => {
        var windows = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < windows.get_n_items (); i++) {
            var window = (Gtk.Window) windows.get_item (i);
            if (window.get_type () == type && window.visible) {
                found = window;
                return true;
            }
        }
        return false;
    });
    return found;
}

void walk (Gtk.Widget widget, Type type, GenericArray<Gtk.Widget> found) {
    if (widget.get_type ().is_a (type)) {
        found.add (widget);
    }
    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        walk (child, type, found);
    }
}

GenericArray<Gtk.Widget> find_all (Gtk.Widget root, Type type) {
    var found = new GenericArray<Gtk.Widget> ();
    walk (root, type, found);
    return found;
}

bool shows (Gtk.Widget root, string text) {
    var labels = find_all (root, typeof (Gtk.Label));
    for (var i = 0; i < labels.length; i++) {
        var label = (Gtk.Label) labels[i];
        if (label.get_mapped () && text in label.label) {
            return true;
        }
    }
    return false;
}

Gtk.Button tipped (Gtk.Widget root, string tooltip) {
    var buttons = find_all (root, typeof (Gtk.Button));
    for (var i = 0; i < buttons.length; i++) {
        if (((Gtk.Button) buttons[i]).tooltip_text == tooltip) {
            return (Gtk.Button) buttons[i];
        }
    }
    assert_not_reached ();
}

Gtk.Button labelled (Gtk.Widget root, string label) {
    var buttons = find_all (root, typeof (Gtk.Button));
    for (var i = 0; i < buttons.length; i++) {
        var child = ((Gtk.Button) buttons[i]).child as Gtk.Label;
        if (child != null && child.label == label) {
            return (Gtk.Button) buttons[i];
        }
    }
    assert_not_reached ();
}

Variant mpris (string method, string interface_name = "org.mpris.MediaPlayer2.Player", Variant? arguments = null) {
    Variant? reply = null;
    var bus = app.get_dbus_connection ();
    bus.call.begin ("org.mpris.MediaPlayer2.com.oculusdesktop.Drift", "/org/mpris/MediaPlayer2", interface_name, method,
                    arguments, null, DBusCallFlags.NONE, -1, null, (obj, res) => {
        try {
            reply = bus.call.end (res);
        } catch (Error e) {
            error (e.message);
        }
    });
    wait_for (() => reply != null);
    return reply;
}

Variant property (string name) {
    var reply = mpris ("Get", "org.freedesktop.DBus.Properties",
                       new Variant ("(ss)", "org.mpris.MediaPlayer2.Player", name));
    return reply.get_child_value (0).get_variant ();
}

string status () {
    return property ("PlaybackStatus").get_string ();
}

void test_app_plays () {
    var settings = new Settings (Drift.Application.ID);
    var window = window_of (typeof (Drift.MainWindow));
    // A flat window, which themes can turn to glass
    assert_true (window.has_css_class ("glass"));
    var stack = (Gtk.Stack) find_all (window, typeof (Gtk.Stack))[0];
    var play = tipped (window, "Play or pause");
    var next = tipped (window, "Next track");

    wait_for (() => play.icon_name == "media-playback-pause-symbolic");
    assert_cmpstr (stack.visible_child_name, CompareOperator.EQ, "player");
    assert_true (shows (window, "Ambient"));
    assert_true (next.sensitive);
    wait_for (() => shows (window, " / 0:01"));

    play.clicked ();
    assert_cmpstr (play.icon_name, CompareOperator.EQ, "media-playback-start-symbolic");
    assert_true (shows (window, "Paused"));
    play.clicked ();
    next.clicked ();

    // The media keys and the panel
    wait_for (() => status () == "Playing");
    var metadata = property ("Metadata");
    assert_cmpstr (metadata.lookup_value ("xesam:album", null).get_string (), CompareOperator.EQ, "Ambient");
    mpris ("Pause");
    assert_cmpstr (status (), CompareOperator.EQ, "Paused");
    assert_true (property ("CanPause").get_boolean ());
    mpris ("Play");
    assert_cmpstr (status (), CompareOperator.NE, "Paused");
    mpris ("PlayPause");
    mpris ("PlayPause");
    mpris ("Stop");
    mpris ("Next");
    mpris ("Previous");
    mpris ("Set", "org.freedesktop.DBus.Properties",
           new Variant ("(ssv)", "org.mpris.MediaPlayer2.Player", "Volume", new Variant.double (4)));
    assert_cmpfloat (property ("Volume").get_double (), CompareOperator.EQ, 1);
    mpris ("Raise", "org.mpris.MediaPlayer2");

    // Choosing a station, or describing one, retunes and is remembered
    var stations = (Gtk.FlowBox) find_all (window, typeof (Gtk.FlowBox))[0];
    var chosen = stations.get_child_at_index (4);
    chosen.activate ();
    assert_cmpstr (settings.get_string ("station"), CompareOperator.EQ, "jazz");
    wait_for (() => shows (window, "Jazz café") && status () == "Playing");

    tipped (window, "Keep this track in your Music folder").clicked ();
    var toasts = Path.build_filename (home, "Drift");
    wait_for (() => FileUtils.test (toasts, FileTest.IS_DIR));

    var entry = (Gtk.Entry) find_all (window, typeof (Gtk.Entry))[0];
    entry.text = "  ";
    entry.activate ();
    assert_cmpuint (stations.get_selected_children ().length (), CompareOperator.EQ, 1);
    entry.text = "harp by a river";
    entry.activate ();
    assert_cmpuint (stations.get_selected_children ().length (), CompareOperator.EQ, 0);
    wait_for (() => shows (window, "harp by a river"));
    assert_true (shows (window, "Your own"));

    var volume = (Gtk.Scale) find_all (window, typeof (Gtk.Scale))[1];
    volume.set_value (0.3);
    assert_cmpfloat (settings.get_double ("volume"), CompareOperator.EQ, 0.3);
}

/* Without a model the window offers to install it, follows the download and starts the music when it is done */
void test_app_installs () {
    var window = window_of (typeof (Drift.MainWindow));
    var stack = (Gtk.Stack) find_all (window, typeof (Gtk.Stack))[0];
    var stations = (Gtk.FlowBox) find_all (window, typeof (Gtk.FlowBox))[0];

    service.generate_status = 404;
    stations.get_child_at_index (0).activate ();
    wait_for (() => stack.visible_child_name == "placeholder" && shows (window, "Get the Music Model"));
    wait_for (() => shows (window, "Install Music Model"));
    settle ();
    labelled (window, "Install Music Model (4.2 GB)").clicked ();
    wait_for (() => "install " + Drift.Installer.MODEL_ID in service.calls);
    var card = (Gtk.Widget) find_all (window, typeof (Marble.InstallView))[0];
    wait_for (() => card.get_mapped () && !shows (window, "Get the Music Model"));

    service.generate_status = 200;
    service.installed = true;
    service.install_state = "done";
    wait_for (() => stack.visible_child_name == "player" && status () == "Playing");

    // A service that is gone is named as such
    FileUtils.rename (service.socket, service.socket + ".away");
    stations.get_child_at_index (1).activate ();
    wait_for (() => shows (window, "Turn on AI"));
    FileUtils.rename (service.socket + ".away", service.socket);
    app.activate_action ("quit", null);
}

void test_ai_off () {
    var on = false;
    var answered = 0;
    Condition ask = () => answered > 0;
    service.ai_enabled = false;
    Drift.AiCheck.is_on.begin ((obj, res) => {
        on = Drift.AiCheck.is_on.end (res);
        answered++;
    });
    wait_for ((owned) ask);
    assert_false (on);
    service.ai_enabled = true;
    Drift.AiCheck.is_on.begin ((obj, res) => {
        on = Drift.AiCheck.is_on.end (res);
        answered++;
    });
    wait_for (() => answered == 2);
    assert_true (on);

    var dialog = new Drift.AiOffDialog ();
    dialog.present ();
    assert_true (shows (dialog, "AI is turned off"));
    dialog.response (Gtk.ResponseType.CLOSE);
    assert_false (dialog.visible);
}

/* The service and the settings as they started; afterwards no radio left playing and no track left behind */
class ServiceCase {
    private TestFunc body;

    public ServiceCase (owned TestFunc body) {
        this.body = (owned) body;
    }

    public virtual void set_up (void* fixture) {
        Environment.set_variable ("DRIFT_ON_BATTERY", "0", true);
        service.generate_status = 200;
        service.ai_enabled = true;
        service.install_state = "";
        service.installed = false;
        service.made = 0;
        service.last_request = "";
        service.calls = {};
        var settings = new Settings (Drift.Application.ID);
        foreach (unowned var key in settings.settings_schema.list_keys ()) {
            settings.reset (key);
        }
        radios = new GenericArray<Drift.Radio> ();
    }

    public void run (void* fixture) {
        body ();
    }

    public virtual void tear_down (void* fixture) {
        for (var i = 0; i < radios.length; i++) {
            radios[i].shutdown ();
        }
        radios = null;
        Posix.system ("rm -rf '%s/Drift'".printf (home));
    }
}

/* The app, playing its ambient station. A process can publish the app's media controls once, so the cases share it */
class AppCase : ServiceCase {
    public AppCase (owned TestFunc body) {
        base ((owned) body);
    }

    public override void set_up (void* fixture) {
        base.set_up (fixture);
        /* The app asks UPower, which nothing on the test's bus is */
        Environment.unset_variable ("DRIFT_ON_BATTERY");
        new Settings (Drift.Application.ID).set_string ("station", "ambient");
        app.activate ();
        window_of (typeof (Drift.MainWindow));
    }
}

GenericArray<ServiceCase> cases;

void add (TestSuite suite, string name, ServiceCase service_case) {
    cases.add (service_case);
    suite.add (new TestCase (name, service_case.set_up, service_case.run, service_case.tear_down));
}

public int main (string[] args) {
    try {
        home = DirUtils.make_tmp ("drift-test-XXXXXX");
    } catch (Error e) {
        error (e.message);
    }
    Environment.set_variable ("HOME", home, true);
    Environment.set_variable ("XDG_CACHE_HOME", home + "/cache", true);
    Environment.set_variable ("XDG_CONFIG_HOME", home + "/config", true);
    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Environment.set_variable ("DRIFT_AUDIO_SINK", "fakesink", true);
    Environment.set_variable ("DRIFT_ON_BATTERY", "0", true);
    Environment.set_variable ("GDK_DEBUG", "no-portals", true);
    Environment.set_variable ("ADW_DISABLE_PORTAL", "1", true);
    Environment.set_variable ("OCULUS_MODELS_SOCKET", home + "/api.sock", true);
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }

    /* Up before GTK starts, as the bus's watcher must not inherit its drivers. up () clears the display. */
    var display = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    var runtime = Environment.get_variable ("XDG_RUNTIME_DIR");
    test_bus = new TestDBus (TestDBusFlags.NONE);
    test_bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }
    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }
    if (runtime != null) {
        Environment.set_variable ("XDG_RUNTIME_DIR", runtime, true);
    }
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", test_bus.get_bus_address (), true);

    Gst.init (ref args);
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check ()) {
        test_bus.stop ();
        return 77;
    }

    service = new FakeService ();
    try {
        service.listen (home);
        var bus = Bus.get_sync (BusType.SESSION);
        bus.register_object ("/com/oculusdesktop/Models1", new FakeModels ());
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                       new Variant ("(su)", "com.oculusdesktop.Models1", 0), null, DBusCallFlags.NONE, -1);
        app = new Drift.Application ();
        app.register ();
    } catch (Error e) {
        error (e.message);
    }

    Test.add_func ("/stations", test_stations);
    cases = new GenericArray<ServiceCase> ();
    var radio = new TestSuite ("radio");
    add (radio, "errors", new ServiceCase (test_radio_errors));
    add (radio, "plays", new ServiceCase (test_radio_plays));
    add (radio, "battery", new ServiceCase (test_radio_battery));
    TestSuite.get_root ().add_suite ((owned) radio);
    var whole = new TestSuite ("app");
    add (whole, "plays", new AppCase (test_app_plays));
    add (whole, "installs", new AppCase (test_app_installs));
    add (whole, "ai-off", new ServiceCase (test_ai_off));
    TestSuite.get_root ().add_suite ((owned) whole);
    var result = Test.run ();
    /* Stopping the bus closes the shared connections, which must not end the process first */
    try {
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
        Bus.get_sync (BusType.SYSTEM).exit_on_close = false;
    } catch (IOError e) {
        error (e.message);
    }
    test_bus.stop ();
    Posix.system ("rm -rf '%s'".printf (home));
    return result;
}
