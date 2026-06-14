import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import '../../controllers/voice_controller.dart';
import '../../main.dart';
import 'helpers.dart';

void openFullscreenStream(
  BuildContext context,
  VideoTrack track,
  String label,
) {
  Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => FullscreenStream(track: track, label: label),
    ),
  );
}

Future<void> showScreenShareContextMenu({
  required BuildContext context,
  required Offset position,
  required VoiceController vc,
  required RemoteScreenShare share,
  required VoidCallback onStopWatching,
}) async {
  final overlay =
      Overlay.of(context).context.findRenderObject() as RenderBox;
  await showMenu<void>(
    context: context,
    color: AppColors.surfaceDark,
    position: RelativeRect.fromRect(
      Rect.fromPoints(position, position),
      Offset.zero & overlay.size,
    ),
    items: [
      PopupMenuItem<void>(
        padding: EdgeInsets.zero,
        onTap: () => vc.toggleScreenShareMute(share),
        child: AnimatedBuilder(
          animation: vc,
          builder: (_, _) {
            final muted = vc.isScreenShareMuted(share);
            return ListTile(
              dense: true,
              leading: Icon(
                muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                color: Colors.white,
                size: 20,
              ),
              title: Text(
                muted ? 'Unmute audio' : 'Mute audio',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            );
          },
        ),
      ),
      PopupMenuItem<void>(
        enabled: false,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SizedBox(
          width: 220,
          child: AnimatedBuilder(
            animation: vc,
            builder: (_, _) {
              final vol = vc.screenShareVolume(share);
              return Row(
                children: [
                  const Icon(
                    Icons.volume_down_rounded,
                    color: Colors.white70,
                    size: 18,
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                      ),
                      child: Slider(
                        value: vol,
                        min: 0.0,
                        max: 1.0,
                        activeColor: const Color(0xFFC62828),
                        inactiveColor: Colors.white24,
                        onChanged: (v) => vc.setScreenShareVolume(share, v),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: Text(
                      '${(vol * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
      const PopupMenuDivider(),
      PopupMenuItem<void>(
        padding: EdgeInsets.zero,
        onTap: onStopWatching,
        child: const ListTile(
          dense: true,
          leading: Icon(
            Icons.stop_circle_outlined,
            color: Colors.redAccent,
            size: 20,
          ),
          title: Text(
            'Stop watching',
            style: TextStyle(color: Colors.redAccent, fontSize: 13),
          ),
        ),
      ),
    ],
  );
}

class FocusedStream extends StatelessWidget {
  final RemoteScreenShare share;
  final String label;
  final VoidCallback onClose;
  final VoidCallback onFullscreen;
  final ValueChanged<Offset>? onContextMenu;

  const FocusedStream({
    super.key,
    required this.share,
    required this.label,
    required this.onClose,
    required this.onFullscreen,
    this.onContextMenu,
  });

  @override
  Widget build(BuildContext context) {
    final track = share.track;
    return GestureDetector(
      onSecondaryTapUp: onContextMenu == null
          ? null
          : (d) => onContextMenu!(d.globalPosition),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.black),
          if (track != null) VideoTrackRenderer(track),
        // Top bar
        Positioned(
          top: 12,
          left: 16,
          right: 16,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              IconBtn(
                icon: Icons.close_rounded,
                tooltip: 'Stop watching',
                onTap: onClose,
              ),
              const SizedBox(width: 8),
              IconBtn(
                icon: Icons.fullscreen_rounded,
                tooltip: 'Fullscreen',
                onTap: onFullscreen,
              ),
            ],
          ),
        ),
        ],
      ),
    );
  }
}

class FullscreenStream extends StatelessWidget {
  final VideoTrack track;
  final String label;

  const FullscreenStream({
    super.key,
    required this.track,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          VideoTrackRenderer(track),
          Positioned(
            top: 16,
            left: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Positioned(
            top: 16,
            right: 16,
            child: IconBtn(
              icon: Icons.fullscreen_exit_rounded,
              tooltip: 'Exit fullscreen',
              onTap: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }
}

class SubscribedThumbnail extends StatefulWidget {
  final RemoteScreenShare share;
  final String label;
  final bool isFocused;
  final VoidCallback onTap;
  final VoidCallback onUnsubscribe;
  final ValueChanged<Offset>? onContextMenu;

  const SubscribedThumbnail({
    super.key,
    required this.share,
    required this.label,
    required this.isFocused,
    required this.onTap,
    required this.onUnsubscribe,
    this.onContextMenu,
  });

  @override
  State<SubscribedThumbnail> createState() => _SubscribedThumbnailState();
}

class _SubscribedThumbnailState extends State<SubscribedThumbnail> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final track = widget.share.track;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onSecondaryTapUp: widget.onContextMenu == null
              ? null
              : (d) => widget.onContextMenu!(d.globalPosition),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 160,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: widget.isFocused
                    ? const Color(0xFFC62828)
                    : _hovering
                    ? Colors.white30
                    : Colors.white12,
                width: widget.isFocused ? 2 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: Colors.black),
                  if (track != null) VideoTrackRenderer(track),
                  // Hover overlay with unsubscribe
                  if (_hovering)
                    Container(
                      color: Colors.black45,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.remove_red_eye_outlined,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: widget.onUnsubscribe,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.red.shade700,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'Stop watching',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  // Label
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      child: Text(
                        widget.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AvailableShareTile extends StatefulWidget {
  final RemoteScreenShare share;
  final String label;
  final VoidCallback onSubscribe;

  const AvailableShareTile({
    super.key,
    required this.share,
    required this.label,
    required this.onSubscribe,
  });

  @override
  State<AvailableShareTile> createState() => _AvailableShareTileState();
}

class _AvailableShareTileState extends State<AvailableShareTile> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onSubscribe,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: _hovering ? AppColors.hoverBackground : AppColors.surfaceDark,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hovering ? const Color(0xFFC62828) : Colors.white.withValues(alpha: 0.06),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.screen_share_outlined,
                color: _hovering ? const Color(0xFFC62828) : Colors.grey.shade500,
                size: 28,
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  widget.label,
                  style: TextStyle(
                    color: _hovering ? Colors.white : Colors.grey.shade400,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Watch',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LocalScreenThumbnail extends StatelessWidget {
  final VideoTrack track;

  const LocalScreenThumbnail({super.key, required this.track});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Container(
        width: 160,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.green.shade700),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoTrackRenderer(track),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  color: Colors.black54,
                  child: const Text(
                    'Your screen',
                    style: TextStyle(color: Colors.white, fontSize: 10),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LocalScreenGridTile extends StatelessWidget {
  final VideoTrack track;

  const LocalScreenGridTile({super.key, required this.track});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade700, width: 2),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Stack(
          fit: StackFit.expand,
          children: [
            VideoTrackRenderer(track),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: Colors.black54,
                child: const Text(
                  'Your screen',
                  style: TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
