import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// Tiny self-contained sound engine. Synthesises all effects as 16-bit PCM WAV
/// byte arrays at startup — no asset files, no network. Everything is wrapped
/// in try/catch so the game keeps running if audio is unavailable (e.g. a
/// platform without the plugin registered, or the web autoplay policy).
///
/// The palette leans "slot machine": bright square-wave ticks, rising merge
/// chimes and a sparkly jackpot arpeggio.
class SoundEngine {
  static const int _sr = 22050;

  bool enabled = true;
  bool _ready = false;

  final List<AudioPlayer> _players = [];
  int _rr = 0;

  final Map<String, Uint8List> _bank = {};

  Future<void> init() async {
    try {
      for (int i = 0; i < 6; i++) {
        final p = AudioPlayer();
        await p.setReleaseMode(ReleaseMode.stop);
        _players.add(p);
      }
      _buildBank();
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  void toggle() => enabled = !enabled;

  // ---- Public triggers ----------------------------------------------------

  void tick() => _play('tick');
  void drop() => _play('drop');
  void land() => _play('land');
  void button() => _play('button');
  void gameOver() => _play('gameover');
  void jackpot() => _play('jackpot');

  /// Merge chime whose pitch rises with the combo depth.
  void merge(int combo) => _play('merge${combo.clamp(1, 8)}');

  /// Ascending sting layered on top of a combo.
  void combo(int depth) => _play('combo${depth.clamp(2, 6)}');

  // ---- Playback -----------------------------------------------------------

  void _play(String key) {
    if (!enabled || !_ready) return;
    final bytes = _bank[key];
    if (bytes == null) return;
    try {
      final p = _players[_rr++ % _players.length];
      // Fire and forget; swallow async errors so a hiccup never crashes a frame.
      unawaited(p.play(BytesSource(bytes, mimeType: 'audio/wav')).catchError((_) {}));
    } catch (_) {}
  }

  // ---- Sound bank ---------------------------------------------------------

  void _buildBank() {
    _bank['tick'] = _wav(_tone(freq: 1050, dur: 0.03, vol: 0.22, wave: _Wave.square, release: 0.02));
    _bank['button'] = _wav(_seq([
      _tone(freq: 660, dur: 0.05, vol: 0.3, wave: _Wave.square),
      _tone(freq: 990, dur: 0.09, vol: 0.3, wave: _Wave.square),
    ]));

    // Drop: a quick descending "pew".
    _bank['drop'] = _wav(_glide(from: 720, to: 300, dur: 0.13, vol: 0.28, wave: _Wave.tri));

    // Land: short low thunk.
    _bank['land'] = _wav(_mix([
      _tone(freq: 150, dur: 0.10, vol: 0.5, wave: _Wave.tri, release: 0.08),
      _tone(freq: 90, dur: 0.10, vol: 0.35, wave: _Wave.sine, release: 0.08),
    ]));

    // Merge chimes — two-note rising bells, higher for deeper combos.
    for (int c = 1; c <= 8; c++) {
      final base = 392.0 * math.pow(2, (c - 1) / 7.0); // G4 up ~1 octave
      _bank['merge$c'] = _wav(_seq([
        _bell(base, 0.09, 0.34),
        _bell(base * 1.5, 0.16, 0.34),
      ]));
    }

    // Combo stings — short ascending arpeggios of increasing brightness.
    for (int d = 2; d <= 6; d++) {
      final notes = <List<double>>[];
      const root = 523.25; // C5
      for (int i = 0; i < d; i++) {
        final f = root * math.pow(2, i / 12.0 * 4); // stacked thirds-ish
        notes.add(_bell(f.toDouble(), 0.06, 0.26));
      }
      _bank['combo$d'] = _wav(_seq(notes));
    }

    // Jackpot: sparkly major arpeggio + shimmer.
    final jack = <List<double>>[];
    const roots = [523.25, 659.25, 783.99, 1046.5, 1318.5];
    for (final f in roots) {
      jack.add(_bell(f, 0.08, 0.3));
    }
    jack.add(_mix([
      _bell(1046.5, 0.34, 0.24),
      _bell(1567.98, 0.34, 0.18),
    ]));
    _bank['jackpot'] = _wav(_seq(jack));

    // Game over: descending minor tones.
    _bank['gameover'] = _wav(_seq([
      _tone(freq: 392, dur: 0.14, vol: 0.32, wave: _Wave.tri, release: 0.1),
      _tone(freq: 311, dur: 0.14, vol: 0.32, wave: _Wave.tri, release: 0.1),
      _tone(freq: 233, dur: 0.28, vol: 0.32, wave: _Wave.tri, release: 0.2),
    ]));
  }

  // ---- Synthesis ----------------------------------------------------------

  List<double> _tone({
    required double freq,
    required double dur,
    double vol = 0.4,
    _Wave wave = _Wave.sine,
    double attack = 0.004,
    double release = 0.06,
  }) {
    final n = (dur * _sr).round();
    final out = List<double>.filled(n, 0);
    final atk = math.max(1, attack * _sr);
    final rel = math.max(1, release * _sr);
    for (int i = 0; i < n; i++) {
      final t = i / _sr;
      final ph = (freq * t) % 1.0;
      double s;
      switch (wave) {
        case _Wave.square:
          s = ph < 0.5 ? 1.0 : -1.0;
          break;
        case _Wave.saw:
          s = 2 * ph - 1;
          break;
        case _Wave.tri:
          s = 2 * (2 * ph - 1).abs() - 1;
          break;
        case _Wave.sine:
          s = math.sin(2 * math.pi * ph);
          break;
      }
      double env = 1.0;
      if (i < atk) env = i / atk;
      final left = n - i;
      if (left < rel) env = math.min(env, left / rel);
      out[i] = s * vol * env;
    }
    return out;
  }

  /// A bell-ish note: sine fundamental + a softer harmonic, plucky decay.
  List<double> _bell(double freq, double dur, double vol) {
    final n = (dur * _sr).round();
    final out = List<double>.filled(n, 0);
    for (int i = 0; i < n; i++) {
      final t = i / _sr;
      final env = math.exp(-t * 9.0); // fast plucky decay
      final s = math.sin(2 * math.pi * freq * t) +
          0.35 * math.sin(2 * math.pi * freq * 2 * t);
      out[i] = s * vol * env;
    }
    return out;
  }

  /// A tone that glides in pitch from [from] to [to].
  List<double> _glide({
    required double from,
    required double to,
    required double dur,
    double vol = 0.3,
    _Wave wave = _Wave.tri,
  }) {
    final n = (dur * _sr).round();
    final out = List<double>.filled(n, 0);
    double phase = 0;
    const rel = 0.05 * _sr;
    for (int i = 0; i < n; i++) {
      final k = i / n;
      final freq = from + (to - from) * k;
      phase += freq / _sr;
      final ph = phase % 1.0;
      double s;
      switch (wave) {
        case _Wave.square:
          s = ph < 0.5 ? 1.0 : -1.0;
          break;
        case _Wave.saw:
          s = 2 * ph - 1;
          break;
        case _Wave.tri:
          s = 2 * (2 * ph - 1).abs() - 1;
          break;
        case _Wave.sine:
          s = math.sin(2 * math.pi * ph);
          break;
      }
      double env = 1.0;
      final left = n - i;
      if (left < rel) env = left / rel;
      out[i] = s * vol * env;
    }
    return out;
  }

  /// Concatenate segments end to end.
  List<double> _seq(List<List<double>> parts) {
    final out = <double>[];
    for (final p in parts) {
      out.addAll(p);
    }
    return out;
  }

  /// Sum overlapping segments (padded to the longest).
  List<double> _mix(List<List<double>> parts) {
    int n = 0;
    for (final p in parts) {
      if (p.length > n) n = p.length;
    }
    final out = List<double>.filled(n, 0);
    for (final p in parts) {
      for (int i = 0; i < p.length; i++) {
        out[i] += p[i];
      }
    }
    return out;
  }

  // ---- WAV packaging ------------------------------------------------------

  Uint8List _wav(List<double> samples) {
    final n = samples.length;
    final dataSize = n * 2;
    final buffer = Uint8List(44 + dataSize);
    final bd = ByteData.sublistView(buffer);

    void writeString(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        buffer[offset + i] = s.codeUnitAt(i);
      }
    }

    writeString(0, 'RIFF');
    bd.setUint32(4, 36 + dataSize, Endian.little);
    writeString(8, 'WAVE');
    writeString(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little); // PCM chunk size
    bd.setUint16(20, 1, Endian.little); // PCM
    bd.setUint16(22, 1, Endian.little); // mono
    bd.setUint32(24, _sr, Endian.little);
    bd.setUint32(28, _sr * 2, Endian.little); // byte rate
    bd.setUint16(32, 2, Endian.little); // block align
    bd.setUint16(34, 16, Endian.little); // bits per sample
    writeString(36, 'data');
    bd.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < n; i++) {
      var s = samples[i];
      if (s > 1.0) s = 1.0;
      if (s < -1.0) s = -1.0;
      bd.setInt16(44 + i * 2, (s * 32767).round(), Endian.little);
    }
    return buffer;
  }

  void dispose() {
    for (final p in _players) {
      try {
        p.dispose();
      } catch (_) {}
    }
    _players.clear();
  }
}

enum _Wave { sine, square, saw, tri }
