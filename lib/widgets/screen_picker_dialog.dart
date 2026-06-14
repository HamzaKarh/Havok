import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import '../main.dart';

class ScreenShareSettings {
  final rtc.DesktopCapturerSource source;
  final double fps;

  /// null = no audio; '' = system audio (full); 'X' = specific app ID.
  final String? audioSourceId;

  ScreenShareSettings({
    required this.source,
    required this.fps,
    this.audioSourceId,
  });
}

class ScreenSelectDialog extends StatefulWidget {
  const ScreenSelectDialog({super.key});

  @override
  State<ScreenSelectDialog> createState() => _ScreenSelectDialogState();
}

class _ScreenSelectDialogState extends State<ScreenSelectDialog> {
  List<rtc.DesktopCapturerSource> _screenSources = [];
  rtc.DesktopCapturerSource? _selectedSource;
  bool _loading = true;
  double _fps = 30.0;

  // Audio source: null=no audio, ''=system audio, 'X'=specific app id.
  String? _audioSourceId;
  List<rtc.AudioCaptureSource> _audioSources = [];
  bool _loadingAudioSources = false;

  @override
  void initState() {
    super.initState();
    if (!Platform.isLinux) {
      _fetchScreens();
    } else {
      setState(() => _loading = false);
    }
    _fetchAudioSources();
  }

  Future<void> _fetchAudioSources() async {
    if (!mounted) return;
    setState(() => _loadingAudioSources = true);
    try {
      final sources = await rtc.desktopCapturer.getAudioSources();
      if (mounted) {
        setState(() {
          _audioSources = sources;
          _loadingAudioSources = false;
        });
      }
    } catch (e) {
      debugPrint('fetchAudioSources error: $e');
      if (mounted) setState(() => _loadingAudioSources = false);
    }
  }

  Future<void> _fetchScreens() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final sources = await rtc.desktopCapturer.getSources(
        types: [rtc.SourceType.Screen],
        thumbnailSize: rtc.ThumbnailSize(320, 180),
      );
      if (mounted) {
        setState(() {
          _screenSources = sources;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('fetchScreens error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _confirm() {
    if (Platform.isLinux) {
      Navigator.of(context).pop(
        ScreenShareSettings(
          source: _DummySource(),
          fps: _fps,
          audioSourceId: _audioSourceId,
        ),
      );
    } else if (_selectedSource != null) {
      Navigator.of(context).pop(
        ScreenShareSettings(
          source: _selectedSource!,
          fps: _fps,
          audioSourceId: _audioSourceId,
        ),
      );
    }
  }

  void _cancel() => Navigator.of(context).pop(null);

  @override
  Widget build(BuildContext context) {
    final isLinux = Platform.isLinux;
    return Dialog(
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: isLinux ? 340 : 660,
        child: IntrinsicHeight(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 12, 0),
                child: Row(
                  children: [
                    const Icon(
                      Icons.screen_share_outlined,
                      color: Colors.white70,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      isLinux
                          ? 'Screen share settings'
                          : 'Choose what to share',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(
                        Icons.close,
                        color: Colors.white54,
                        size: 18,
                      ),
                      onPressed: _cancel,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 4),

              // Source grid — non-Linux only
              if (!isLinux)
                SizedBox(
                  height: 320,
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _SourceGrid(
                          sources: _screenSources,
                          selected: _selectedSource,
                          onSelect: (s) => setState(() => _selectedSource = s),
                          emptyMessage: 'No screens found',
                        ),
                ),

              const SizedBox(height: 8),

              // FPS selector
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    const Text(
                      'FPS',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(width: 12),
                    _FpsButton(
                      label: '15',
                      selected: _fps == 15,
                      onTap: () => setState(() => _fps = 15),
                    ),
                    const SizedBox(width: 8),
                    _FpsButton(
                      label: '30',
                      selected: _fps == 30,
                      onTap: () => setState(() => _fps = 30),
                    ),
                    const SizedBox(width: 8),
                    _FpsButton(
                      label: '60',
                      selected: _fps == 60,
                      onTap: () => setState(() => _fps = 60),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // Audio source selector
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Audio',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(width: 12),
                        if (_loadingAudioSources)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white38),
                          )
                        else ...[
                          _FpsButton(
                            label: 'None',
                            selected: _audioSourceId == null,
                            onTap: () => setState(() => _audioSourceId = null),
                          ),
                          const SizedBox(width: 8),
                          _FpsButton(
                            label: 'System',
                            selected: _audioSourceId == '',
                            onTap: () => setState(() => _audioSourceId = ''),
                          ),
                          if (_audioSources.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            _FpsButton(
                              label: 'App',
                              selected: _audioSourceId != null &&
                                  _audioSourceId!.isNotEmpty,
                              onTap: () {
                                if (_audioSourceId == null ||
                                    _audioSourceId!.isEmpty) {
                                  setState(() =>
                                      _audioSourceId = _audioSources.first.id);
                                }
                              },
                            ),
                          ],
                        ],
                      ],
                    ),
                    if (_audioSourceId != null && _audioSourceId!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.sidebar,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.white12),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 2),
                          child: DropdownButton<String>(
                            value: _audioSources
                                    .any((s) => s.id == _audioSourceId)
                                ? _audioSourceId!
                                : _audioSources.first.id,
                            dropdownColor: AppColors.sidebar,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13),
                            underline: const SizedBox(),
                            isExpanded: true,
                            icon: const Icon(Icons.expand_more,
                                color: Colors.white38, size: 18),
                            items: _audioSources
                                .map((s) => DropdownMenuItem(
                                      value: s.id,
                                      child: Text(s.name,
                                          overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _audioSourceId = v),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // Footer
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  children: [
                    if (!isLinux && _selectedSource != null)
                      Expanded(
                        child: Text(
                          'Selected: ${_selectedSource!.name}',
                          style: TextStyle(
                            color: Colors.grey.shade400,
                            fontSize: 12,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    else
                      const Spacer(),
                    TextButton(
                      onPressed: _cancel,
                      child: const Text(
                        'Cancel',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: (isLinux || _selectedSource != null)
                            ? const Color(0xFFC62828)
                            : Colors.grey.shade700,
                      ),
                      icon: const Icon(Icons.screen_share_outlined, size: 16),
                      label: const Text('Share'),
                      onPressed: (isLinux || _selectedSource != null)
                          ? _confirm
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FpsButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FpsButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFC62828) : AppColors.sidebar,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? const Color(0xFFC62828) : Colors.white12,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.white60,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

/// Dummy source for Linux — C++ resolves the actual source via the portal.
class _DummySource implements rtc.DesktopCapturerSource {
  final _nameChanged = StreamController<String>.broadcast();
  final _thumbnailChanged = StreamController<Uint8List>.broadcast();

  @override
  String get id => '0';

  @override
  String get name => 'Screen';

  @override
  Uint8List? get thumbnail => null;

  @override
  rtc.ThumbnailSize get thumbnailSize => rtc.ThumbnailSize(0, 0);

  @override
  rtc.SourceType get type => rtc.SourceType.Screen;

  @override
  StreamController<String> get onNameChanged => _nameChanged;

  @override
  StreamController<Uint8List> get onThumbnailChanged => _thumbnailChanged;
}

class _SourceGrid extends StatelessWidget {
  final List<rtc.DesktopCapturerSource> sources;
  final rtc.DesktopCapturerSource? selected;
  final ValueChanged<rtc.DesktopCapturerSource> onSelect;
  final String emptyMessage;

  const _SourceGrid({
    required this.sources,
    required this.selected,
    required this.onSelect,
    required this.emptyMessage,
  });

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) {
      return Center(
        child: Text(
          emptyMessage,
          style: TextStyle(color: Colors.grey.shade500),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.4,
      ),
      itemCount: sources.length,
      itemBuilder: (_, i) => _SourceTile(
        source: sources[i],
        isSelected: selected?.id == sources[i].id,
        onTap: () => onSelect(sources[i]),
      ),
    );
  }
}

class _SourceTile extends StatefulWidget {
  final rtc.DesktopCapturerSource source;
  final bool isSelected;
  final VoidCallback onTap;

  const _SourceTile({
    required this.source,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_SourceTile> createState() => _SourceTileState();
}

class _SourceTileState extends State<_SourceTile> {
  final List<StreamSubscription> _subs = [];
  Uint8List? _thumbnail;
  String _name = '';
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _name = widget.source.name;
    _thumbnail = widget.source.thumbnail?.isNotEmpty == true
        ? widget.source.thumbnail
        : null;
    _subs.add(
      widget.source.onThumbnailChanged.stream.listen((t) {
        if (mounted) setState(() => _thumbnail = t);
      }),
    );
    _subs.add(
      widget.source.onNameChanged.stream.listen((n) {
        if (mounted) setState(() => _name = n);
      }),
    );
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? const Color(0xFFC62828).withValues(alpha: 0.15)
                : _hovering
                ? AppColors.hoverBackground
                : AppColors.sidebar,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: widget.isSelected
                  ? const Color(0xFFC62828)
                  : _hovering
                  ? Colors.white24
                  : Colors.white10,
              width: widget.isSelected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(7),
                  ),
                  child: _buildThumbnail(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Text(
                  _name,
                  style: TextStyle(
                    color: widget.isSelected
                        ? Colors.white
                        : Colors.grey.shade300,
                    fontSize: 11,
                    fontWeight: widget.isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThumbnail() {
    if (_thumbnail == null || _thumbnail!.length < 100) {
      return Container(
        color: AppColors.deepBackground,
        child: Icon(
          Icons.monitor_outlined,
          color: Colors.grey.shade600,
          size: 32,
        ),
      );
    }
    return Image.memory(
      _thumbnail!,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => Container(
        color: AppColors.deepBackground,
        child: Icon(
          Icons.broken_image_outlined,
          color: Colors.grey.shade700,
          size: 28,
        ),
      ),
    );
  }
}
