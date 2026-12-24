/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public errordomain ApiError {
    NO_SERVICE,
    NO_MODEL,
    // The model is being installed right now (maybe by another app): follow that, do not offer to install it
    INSTALLING,
    FAILED
}

// The desktop's model service, on a private socket in the run directory. It makes the music; this only asks.
public class Drift.ModelsApi : Object {
    private Soup.Session session;
    private string socket_path;

    public ModelsApi () {
        socket_path = Environment.get_variable ("OCULUS_MODELS_SOCKET")
            ?? Path.build_filename (Environment.get_user_runtime_dir (), "oculus-models", "api.sock");
        session = (Soup.Session) Object.new (typeof (Soup.Session),
            "remote-connectable", new UnixSocketAddress (socket_path),
            "timeout", 0u, "idle-timeout", 0u, null);
    }

    // Makes one track and returns its audio (MP3). Throws NO_SERVICE when the service is not running and NO_MODEL when
    // no music model is installed.
    public async Bytes generate (string caption, double seconds, int64 seed) throws Error {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("caption").add_string_value (caption);
        b.set_member_name ("lyrics").add_string_value ("[Instrumental]");
        b.set_member_name ("duration").add_double_value (seconds);
        if (seed >= 0) b.set_member_name ("seed").add_int_value (seed);
        b.set_member_name ("format").add_string_value ("mp3");
        b.end_object ();
        var gen = new Json.Generator ();
        gen.root = b.get_root ();

        var msg = new Soup.Message ("POST", "http://localhost/oculus/v1/music/generate");
        msg.set_request_body_from_bytes ("application/json", new Bytes (gen.to_data (null).data));
        Bytes reply;
        try {
            reply = yield session.send_and_read_async (msg, Priority.DEFAULT, null);
        } catch (Error e) {
            throw new ApiError.NO_SERVICE ("The model service is not running: %s", e.message);
        }
        if (msg.status_code == 409) throw new ApiError.INSTALLING ("The music model is still being installed.");
        if (msg.status_code == 404) throw new ApiError.NO_MODEL ("No music model is installed.");
        if (msg.status_code != 200) {
            throw new ApiError.FAILED ("The model service could not make a track (%u).", msg.status_code);
        }
        return reply;
    }
}
