# Drift

Endless music in a mood you pick, made on this computer. Drift asks the desktop's model service
(`oculus-models`, see ADR 0039) for one track after another: while a track plays the next is being
made. Pick a station (Lo-fi, Ambient, Deep focus, Synthwave, Jazz café, Piano, Acoustic, Nature and
calm) or describe your own. Space pauses, N skips, Ctrl+S keeps the track in `~/Music/Drift`.

- Written in Vala on GTK 4 and Granite 9. A Flatpak (`com.oculusdesktop.Drift.yml`).
- Its only door to the model is `xdg-run/oculus-models`: no network and no GPU access of its own.
- On battery it waits for the charger (UPower) unless the person chooses "Play on Battery Anyway".
- Without the service or the music model it shows a prompt that points to Settings, AI.

## Checking it off-screen

`DRIFT_SCREENSHOT=<file>[,<seconds>]` saves the window and quits. `OCULUS_MODELS_SOCKET` points at a
different service socket, `DRIFT_AUDIO_SINK=fakesink` silences it, `DRIFT_ON_BATTERY=1` pretends the
charger is out.

## Not built yet

A per-track history, and a battery limit on track length.

## Media keys (MPRIS)

Drift publishes `org.mpris.MediaPlayer2.com.oculusdesktop.Drift` (play, pause, next, volume, now-playing title and
station; no previous or seek, since generated music cannot be rewound), so the media keys and anything that speaks MPRIS
can drive it. The sound indicator in the panel already lists MPRIS players, so it is the mini-player. The Flatpak has `--own-name` for that name. Checked on a private bus in the idle state (properties,
PlayPause, Next, Volume, Quit); not checked while a track is playing, which needs a model.
