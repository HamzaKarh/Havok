import 'dart:async';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart' hide ConnectionState;
import '../../controllers/voice_controller.dart';
import '../../main.dart';
import '../../services/session_service.dart';
import '../../utils/noise_gate_processor.dart';

class VoiceVideoSection extends StatefulWidget {
  final VoiceController? voiceController;

  const VoiceVideoSection({super.key, this.voiceController});

  @override
  State<VoiceVideoSection> createState() => _VoiceVideoSectionState();
}

final Listenable _alwaysIdleListenable = ChangeNotifier();

class _VoiceVideoSectionState extends State<VoiceVideoSection> {
  List<MediaDevice> _audioInputs = [];
  List<MediaDevice> _audioOutputs = [];
  List<MediaDevice> _videoInputs = [];
  StreamSubscription<List<MediaDevice>>? _deviceChangeSub;
  // Pending slider value while the user drags. We avoid re-attaching the
  // noise gate processor on every change — only commit on release.
  double? _pendingNoiseGateSlider;

  @override
  void initState() {
    super.initState();
    _loadDevices();
    _deviceChangeSub = Hardware.instance.onDeviceChange.stream.listen((_) {
      _loadDevices();
    });
  }

  @override
  void dispose() {
    _deviceChangeSub?.cancel();
    super.dispose();
  }

  Future<void> _loadDevices() async {
    final results = await Future.wait([
      Hardware.instance.audioInputs(),
      Hardware.instance.audioOutputs(),
      Hardware.instance.videoInputs(),
    ]);
    if (mounted) {
      setState(() {
        _audioInputs = results[0];
        _audioOutputs = results[1];
        _videoInputs = results[2];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vc = widget.voiceController;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Voice & Video',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'VOICE',
          style: TextStyle(
            color: Colors.grey.shade500,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 12),
        _DeviceSelector(
          label: 'Audio Input',
          devices: _audioInputs,
          selectedId: vc?.selectedAudioInputId,
          onChanged: (id) => setState(() => vc?.selectedAudioInputId = id),
        ),
        const SizedBox(height: 1),
        _DeviceSelector(
          label: 'Audio Output',
          devices: _audioOutputs,
          selectedId: vc?.selectedAudioOutputId,
          onChanged: (id) => setState(() => vc?.selectedAudioOutputId = id),
        ),
        const SizedBox(height: 32),
        Text(
          'AUDIO PROCESSING',
          style: TextStyle(
            color: Colors.grey.shade500,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: vc ?? _alwaysIdleListenable,
          builder: (context, _) {
            final ncEnabled = vc?.noiseCancellationEnabled ?? false;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  decoration: const BoxDecoration(color: Color(0xFF2B2D31)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Noise Cancellation',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 14),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Suppresses background noise like fans, typing, and ambient sounds',
                              style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: ncEnabled,
                        onChanged: vc == null
                            ? null
                            : (value) {
                                vc.setNoiseCancellationEnabled(value);
                                SessionService.instance
                                    .saveNoiseCancellationEnabled(value);
                              },
                        activeThumbColor: AppColors.accent,
                      ),
                    ],
                  ),
                ),
                if (ncEnabled) ...[
                  const SizedBox(height: 1),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: const BoxDecoration(color: Color(0xFF2B2D31)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Noise Gate Sensitivity',
                              style: TextStyle(
                                color: Colors.grey.shade400,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              '${(((_pendingNoiseGateSlider ?? vc!.noiseGateSlider)) * 100).round()}%',
                              style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SliderTheme(
                          data: SliderThemeData(
                            activeTrackColor: AppColors.accent,
                            inactiveTrackColor: Colors.grey.shade700,
                            thumbColor: Colors.white,
                            overlayColor: AppColors.accent.withAlpha(40),
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 7),
                          ),
                          child: Slider(
                            value:
                                _pendingNoiseGateSlider ?? vc!.noiseGateSlider,
                            min: 0.0,
                            max: 1.0,
                            onChanged: (value) {
                              setState(
                                  () => _pendingNoiseGateSlider = value);
                            },
                            onChangeEnd: (value) {
                              vc!.setNoiseGateThreshold(value);
                              SessionService.instance
                                  .saveNoiseGateThreshold(value);
                              setState(() => _pendingNoiseGateSlider = null);
                            },
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Off',
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontSize: 10,
                              ),
                            ),
                            Text(
                              'Aggressive',
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _NoiseGateGauge(
                          voiceController: vc!,
                          overrideThreshold: _pendingNoiseGateSlider,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 32),
        Text(
          'VIDEO',
          style: TextStyle(
            color: Colors.grey.shade500,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 12),
        _DeviceSelector(
          label: 'Video Input',
          devices: _videoInputs,
          selectedId: vc?.selectedVideoInputId,
          onChanged: (id) => setState(() => vc?.selectedVideoInputId = id),
        ),
      ],
    );
  }
}

class _DeviceSelector extends StatelessWidget {
  final String label;
  final List<MediaDevice> devices;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  const _DeviceSelector({
    required this.label,
    required this.devices,
    required this.selectedId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final filtered = devices
        .where((d) => !d.deviceId.startsWith('default:'))
        .toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(color: Color(0xFF2B2D31)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.grey.shade500,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButton<String?>(
            value: filtered.any((d) => d.deviceId == selectedId)
                ? selectedId
                : null,
            isExpanded: true,
            dropdownColor: AppColors.sidebar,
            underline: const SizedBox.shrink(),
            style: const TextStyle(color: Colors.white, fontSize: 14),
            icon: Icon(Icons.arrow_drop_down, color: Colors.grey.shade400),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('System Default'),
              ),
              ...filtered.map(
                (d) => DropdownMenuItem<String?>(
                  value: d.deviceId,
                  child: Text(
                    d.label.isNotEmpty ? d.label : d.deviceId,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _NoiseGateGauge extends StatefulWidget {
  final VoiceController voiceController;
  final double? overrideThreshold;

  const _NoiseGateGauge({
    required this.voiceController,
    this.overrideThreshold,
  });

  @override
  State<_NoiseGateGauge> createState() => _NoiseGateGaugeState();
}

class _NoiseGateGaugeState extends State<_NoiseGateGauge> {
  VoiceController get _vc => widget.voiceController;

  @override
  void initState() {
    super.initState();
    _vc.addListener(_onChanged);
  }

  @override
  void dispose() {
    _vc.removeListener(_onChanged);
    if (_vc.isTesting) _vc.stopMicTest();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final testing = _vc.isTesting;
    final gateOpen = testing ? _vc.isGateOpen : false;

    // Everything in slider-space (0–1) so the gauge tracks the slider above.
    final thresholdPos = widget.overrideThreshold ?? _vc.noiseGateSlider;

    // Convert normalized dB level → raw RMS → slider-equivalent position
    double levelPos = 0.0;
    if (testing) {
      final normalized = _vc.currentAudioLevel;
      final rawLevel = NoiseGateProcessor.normalizedToLinear(normalized);
      levelPos = NoiseGateProcessor.rawToSlider(rawLevel);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Audio level gauge
        SizedBox(
          height: 20,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final thresholdX = thresholdPos * width;
              return ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Stack(
                  children: [
                    // Background
                    Container(
                      width: width,
                      height: 20,
                      color: const Color(0xFF1E1F22),
                    ),
                    // Level fill
                    if (testing)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 100),
                        width: (levelPos * width).clamp(0.0, width),
                        height: 20,
                        color: gateOpen
                            ? AppColors.accent.withAlpha(180)
                            : Colors.grey.shade700,
                      ),
                    // Threshold marker line
                    Positioned(
                      left: thresholdX.clamp(0.0, width - 2),
                      top: 0,
                      bottom: 0,
                      child: Container(
                        width: 2,
                        color: Colors.white.withAlpha(200),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        // Mic test button
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            onPressed: () {
              if (testing) {
                _vc.stopMicTest();
              } else {
                _vc.startMicTest();
              }
            },
            icon: Icon(
              testing ? Icons.stop : Icons.mic,
              size: 16,
              color: testing ? Colors.red.shade300 : Colors.grey.shade400,
            ),
            label: Text(
              testing ? 'Stop Test' : 'Let Me Hear Myself',
              style: TextStyle(
                color: testing ? Colors.red.shade300 : Colors.grey.shade400,
                fontSize: 12,
              ),
            ),
            style: TextButton.styleFrom(
              backgroundColor: const Color(0xFF1E1F22),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
