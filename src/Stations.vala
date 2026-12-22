/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// A mood. Each track picks one of its descriptions, so the music keeps changing without the person writing anything.
public class Drift.Station : Object {
    public string id;
    public string name;
    public string icon;
    public string[] captions;

    public Station (string id, string name, string icon, string[] captions) {
        this.id = id;
        this.name = name;
        this.icon = icon;
        this.captions = captions;
    }

    public string pick () {
        return captions[Random.int_range (0, captions.length)];
    }

    public static Station[] all () {
        return {
            new Station ("lofi", _("Lo-fi"), "audio-headphones-symbolic", {
                "lo-fi hip hop beat, mellow electric piano, vinyl crackle, relaxed, study music",
                "chillhop, dusty drums, warm bass, soft jazz chords, late night",
                "lo-fi beat with a gentle guitar loop, tape hiss, slow and cosy"
            }),
            new Station ("ambient", _("Ambient"), "weather-clear-night-symbolic", {
                "ambient soundscape, soft evolving synth pads, slow and calm, no drums",
                "ethereal ambient drone with gentle bells, spacious, meditative",
                "warm ambient textures, distant piano notes, slow tape swells"
            }),
            new Station ("focus", _("Deep focus"), "find-location-symbolic", {
                "minimal electronic music for concentration, steady soft pulse, subtle arpeggios, no vocals",
                "deep focus downtempo, muted kick, airy pads, repetitive and calm",
                "instrumental IDM for working, light percussion, evolving synth patterns"
            }),
            new Station ("synthwave", _("Synthwave"), "weather-clear-night-symbolic", {
                "synthwave, retro analog synths, driving bassline, gated drums, neon night drive",
                "dreamy outrun with arpeggios and a soaring lead synth, 80s",
                "dark synthwave, pulsing bass, cinematic pads, steady beat"
            }),
            new Station ("jazz", _("Jazz café"), "audio-x-generic-symbolic", {
                "smooth jazz trio, upright bass, brushed drums, warm piano, cafe in the evening",
                "bossa nova, nylon guitar, soft percussion, relaxed",
                "late night jazz, muted trumpet, piano, slow swing"
            }),
            new Station ("piano", _("Piano"), "audio-x-generic-symbolic", {
                "solo piano, gentle and reflective, soft dynamics, modern classical",
                "romantic piano piece, flowing arpeggios, expressive, calm",
                "minimalist piano, repeating patterns, slow, spacious"
            }),
            new Station ("acoustic", _("Acoustic"), "audio-x-generic-symbolic", {
                "fingerstyle acoustic guitar, warm and gentle, instrumental, morning",
                "folk instrumental, acoustic guitar and soft strings, peaceful",
                "light acoustic pop instrumental, strummed guitar, handclaps, sunny"
            }),
            new Station ("nature", _("Nature and calm"), "weather-showers-symbolic", {
                "calm piano with the sound of rain, peaceful, slow",
                "soft pads and gentle flute, forest atmosphere, relaxing",
                "sleep music, very soft, slow, warm drones, no percussion"
            })
        };
    }

    public static Station? find (string id) {
        foreach (var s in all ()) {
            if (s.id == id) return s;
        }
        return null;
    }
}
