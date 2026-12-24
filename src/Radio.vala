/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public enum Drift.State {
    IDLE,
    LOADING,
    PLAYING,
    PAUSED,
    WAITING_FOR_CHARGER,
    NO_SERVICE,
    NO_MODEL,
    // The music model is being downloaded by the service
    INSTALLING,
    FAILED
}

public class Drift.Track : Object {
    public File file;
    public string caption;
    public string station_name;
}

// The endless part: while one track plays the next is being made, and when it ends the next one starts. Tracks are
// made one at a time, because the model service has one model server for music.
public class Drift.Radio : Object {
    public signal void state_changed ();
    public signal void track_changed ();

    public State state { get; private set; default = State.IDLE; }
    public string message { get; private set; default = ""; }
    public Track? current { get; private set; default = null; }
    public Player player { get; private set; default = new Player (); }
    public string station_name { get; private set; default = ""; }

    public bool allow_battery { get; set; default = false; }
    public double track_minutes { get; set; default = 1.5; }

    private ModelsApi api = new ModelsApi ();
    private Power power = new Power ();
    private Station? station = null;
    private string? custom_caption = null;
    private Track? next = null;
    private bool making = false;
    private int generation = 0;
    private int counter = 0;
    private string cache_dir;

    public Radio () {
        cache_dir = Path.build_filename (Environment.get_user_cache_dir (), "drift");
        DirUtils.create_with_parents (cache_dir, 0700);
        clear_cache ();
        player.finished.connect (advance);
        player.failed.connect ((m) => fail (State.FAILED, m));
        power.notify["on-battery"].connect (() => {
            if (!power.on_battery && state == State.WAITING_FOR_CHARGER) {
                want_track ();
            }
            state_changed ();
        });
    }

    public bool on_battery {
        get { return power.on_battery; }
    }

    public void tune_station (Station s) {
        station = s;
        custom_caption = null;
        station_name = s.name;
        restart ();
    }

    public void tune_custom (string caption) {
        station = null;
        custom_caption = caption;
        station_name = _("Your own");
        restart ();
    }

    public void toggle () {
        switch (state) {
            case State.PLAYING:
                player.pause ();
                change_state (State.PAUSED);
                break;
            case State.PAUSED:
                player.resume ();
                change_state (State.PLAYING);
                break;
            case State.IDLE:
            case State.FAILED:
            case State.NO_SERVICE:
            case State.NO_MODEL:
            case State.INSTALLING:
            case State.WAITING_FOR_CHARGER:
                if (station != null || custom_caption != null) restart ();
                break;
            default:
                break;
        }
    }

    // After the model was installed or the service started
    public void retry () {
        if (station != null || custom_caption != null) restart ();
    }

    public void skip () {
        if (state == State.PLAYING || state == State.PAUSED) advance ();
    }

    public void play_on_battery_now () {
        allow_battery = true;
        if (state == State.WAITING_FOR_CHARGER) want_track ();
    }

    public void shutdown () {
        generation++;
        player.stop ();
        clear_cache ();
    }

    public File? save_current () throws Error {
        if (current == null) return null;
        var dir = Path.build_filename (Environment.get_user_special_dir (UserDirectory.MUSIC) ?? Environment.get_home_dir (), "Drift");
        DirUtils.create_with_parents (dir, 0755);
        var stamp = new DateTime.now_local ().format ("%Y-%m-%d %H.%M");
        var dest = File.new_for_path (Path.build_filename (dir, "%s %s.mp3".printf (current.station_name, stamp)));
        current.file.copy (dest, FileCopyFlags.OVERWRITE);
        return dest;
    }

    private void restart () {
        generation++;
        player.stop ();
        discard (current);
        discard (next);
        current = null;
        next = null;
        making = false;
        track_changed ();
        want_track ();
    }

    private void change_state (State s) {
        state = s;
        state_changed ();
    }

    private void fail (State s, string m) {
        message = m;
        change_state (s);
    }

    private bool blocked_by_battery () {
        return power.on_battery && !allow_battery;
    }

    // Makes sure a track is being made for the next slot
    private void want_track () {
        if (making || next != null) return;
        if (blocked_by_battery ()) {
            if (current == null) fail (State.WAITING_FOR_CHARGER, _("Waiting for the charger. Making music uses a lot of power."));
            return;
        }
        if (current == null) change_state (State.LOADING);
        making = true;
        make.begin (generation, (obj, res) => {
            var t = make.end (res);
            making = false;
            if (t == null) return;
            next = t;
            if (current == null) advance ();
        });
    }

    private void advance () {
        var old = current;
        if (next == null) {
            // The next track is not ready yet: wait for it
            player.stop ();
            current = null;
            discard (old);
            track_changed ();
            change_state (State.LOADING);
            want_track ();
            return;
        }
        current = next;
        next = null;
        player.play (current.file);
        discard (old);
        track_changed ();
        change_state (State.PLAYING);
        want_track ();
    }

    private async Track? make (int gen) {
        var caption = custom_caption ?? station.pick ();
        var name = station_name;
        try {
            var audio = yield api.generate (caption, track_minutes * 60.0, -1);
            if (gen != generation) return null;
            var file = File.new_for_path (Path.build_filename (cache_dir, "%d.mp3".printf (counter++)));
            file.replace_contents (audio.get_data (), null, false, FileCreateFlags.PRIVATE, null);
            var t = new Track ();
            t.file = file;
            t.caption = caption;
            t.station_name = name;
            return t;
        } catch (ApiError.NO_SERVICE e) {
            if (gen == generation) fail (State.NO_SERVICE, e.message);
        } catch (ApiError.NO_MODEL e) {
            if (gen == generation) fail (State.NO_MODEL, e.message);
        } catch (ApiError.INSTALLING e) {
            if (gen == generation) fail (State.INSTALLING, e.message);
        } catch (Error e) {
            if (gen == generation) fail (State.FAILED, e.message);
        }
        return null;
    }

    private void discard (Track? t) {
        if (t != null) FileUtils.unlink (t.file.get_path ());
    }

    private void clear_cache () {
        try {
            var dir = Dir.open (cache_dir);
            string? name;
            while ((name = dir.read_name ()) != null) {
                if (name.has_suffix (".mp3")) FileUtils.unlink (Path.build_filename (cache_dir, name));
            }
        } catch (Error e) {
            debug ("No cache to clear: %s", e.message);
        }
    }
}
