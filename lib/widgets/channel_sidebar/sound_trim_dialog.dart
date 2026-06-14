import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../main.dart';
import '../../utils/audio_trim.dart';

/// Result of the trim picker: the chosen start/end offsets in seconds, plus
/// the probed source duration so callers can pass it through to ffmpeg and
/// skip a second ffprobe.
class SoundTrimResult {
  final double startSec;
  final double endSec;
  final double sourceDurationSec;
  const SoundTrimResult({
    required this.startSec,
    required this.endSec,
    required this.sourceDurationSec,
  });
}

class SoundTrimDialog extends StatefulWidget {
  final String sourcePath;

  const SoundTrimDialog({super.key, required this.sourcePath});

  @override
  State<SoundTrimDialog> createState() => _SoundTrimDialogState();
}

class _SoundTrimDialogState extends State<SoundTrimDialog> {
  static const double _minWindowSec = 0.25;

  double? _sourceDuration;
  String? _probeError;

  double _startSec = 0.0;
  double _endSec = AudioTrim.maxDurationSec;

  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<void>? _completeSub;

  @override
  void initState() {
    super.initState();
    _probe();
    _positionSub = _player.onPositionChanged.listen((pos) {
      if (_playing && pos.inMilliseconds / 1000.0 >= _endSec) {
        _player.pause();
        if (mounted) setState(() => _playing = false);
      }
    });
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  Future<void> _probe() async {
    try {
      final dur = await AudioTrim.probeDuration(widget.sourcePath);
      if (!mounted) return;
      setState(() {
        _sourceDuration = dur;
        _endSec = dur < AudioTrim.maxDurationSec ? dur : AudioTrim.maxDurationSec;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _probeError = e is AudioTrimException ? e.message : '$e');
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _completeSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    try {
      await _player.stop();
      await _player.play(
        DeviceFileSource(widget.sourcePath),
        position: Duration(milliseconds: (_startSec * 1000).round()),
      );
      if (mounted) setState(() => _playing = true);
    } catch (_) {
      if (mounted) setState(() => _playing = false);
    }
  }

  void _onRangeChanged(RangeValues v) {
    final dur = _sourceDuration;
    if (dur == null) return;
    final maxWin = AudioTrim.maxDurationSec;
    var start = v.start;
    var end = v.end;

    // RangeSlider emits both values each tick; infer which thumb moved and
    // slide the *other* to enforce the min/max window without stretching.
    final startMoved = (start - _startSec).abs() >= (end - _endSec).abs();
    if (startMoved) {
      end = end.clamp(start + _minWindowSec, start + maxWin).clamp(0.0, dur);
    } else {
      start = start.clamp(end - maxWin, end - _minWindowSec).clamp(0.0, dur);
    }

    setState(() {
      _startSec = start;
      _endSec = end;
    });
    if (_playing) {
      _player.pause();
      _playing = false;
    }
  }

  String _fmt(double sec) {
    final m = sec ~/ 60;
    final s = sec - m * 60;
    return '$m:${s.toStringAsFixed(1).padLeft(4, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final fileName = p.basename(widget.sourcePath);
    final dur = _sourceDuration;
    final loading = dur == null && _probeError == null;

    return AlertDialog(
      backgroundColor: AppColors.sidebar,
      title: const Text('Trim sound', style: TextStyle(color: Colors.white)),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              fileName,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_probeError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Could not read audio: $_probeError',
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              )
            else ...[
              Row(
                children: [
                  IconButton(
                    style: kClickCursorStyle,
                    onPressed: _togglePlay,
                    icon: Icon(
                      _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                    ),
                    tooltip: _playing ? 'Pause' : 'Play selection',
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${_fmt(_startSec)} → ${_fmt(_endSec)}'
                      '  (${(_endSec - _startSec).toStringAsFixed(1)}s)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              RangeSlider(
                values: RangeValues(_startSec, _endSec),
                min: 0.0,
                max: dur!,
                onChanged: _onRangeChanged,
                activeColor: AppColors.accent,
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(
                  'Max ${AudioTrim.maxDurationSec.toStringAsFixed(0)}s. '
                  'Source: ${_fmt(dur)}.',
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          style: kClickCursorStyle,
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: kClickCursorStyle,
          onPressed: (dur == null)
              ? null
              : () => Navigator.pop(
                    context,
                    SoundTrimResult(
                      startSec: _startSec,
                      endSec: _endSec,
                      sourceDurationSec: dur,
                    ),
                  ),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}
