import 'dart:math';
import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:matrix/matrix.dart' as matrix;
import '../../controllers/voice_controller.dart';
import '../../main.dart';
import '../../services/matrix_service.dart';
import '../../utils/avatar.dart';
import '../../utils/member_label.dart';
import '../user_context_menu.dart';
import 'helpers.dart';
import 'stream_widgets.dart';

class MemberTile extends StatefulWidget {
  final String displayName;
  final bool isMuted;
  final bool isLocal;
  final bool isSpeaking;
  final Uri? avatarUrl;
  final VideoTrack? videoTrack;
  final matrix.User? user;
  final matrix.Room? room;
  final VoiceController? voiceController;
  final bool isMutedByMe;

  const MemberTile({
    super.key,
    required this.displayName,
    required this.isMuted,
    required this.isLocal,
    this.isSpeaking = false,
    this.avatarUrl,
    this.videoTrack,
    this.user,
    this.room,
    this.voiceController,
    this.isMutedByMe = false,
  });

  @override
  State<MemberTile> createState() => _MemberTileState();
}

class _MemberTileState extends State<MemberTile> {
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    if (widget.videoTrack == null) _resolveAvatar();
  }

  @override
  void didUpdateWidget(MemberTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final showsVideo = widget.videoTrack != null;
    if (!showsVideo && (oldWidget.avatarUrl != widget.avatarUrl || oldWidget.videoTrack != null)) {
      _resolveAvatar();
    }
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
      widget.avatarUrl,
      MatrixService.instance.client,
    );
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  void _onSecondaryTap(TapDownDetails d) => openMemberContextMenu(
        context: context,
        details: d,
        user: widget.user,
        room: widget.room,
        voiceController: widget.voiceController,
      );

  @override
  Widget build(BuildContext context) {
    final canShowMenu =
        !widget.isLocal && widget.user != null && widget.room != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = min(constraints.maxWidth, constraints.maxHeight);
        final nameFontSize = (size * 0.06).clamp(11.0, 16.0);
        final badgeSize = (size * 0.25 * 0.4).clamp(14.0, 22.0);
        final badgeIconSize = (badgeSize * 0.55).clamp(8.0, 13.0);

        final body = Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceDark,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.isLocal
                  ? const Color(0xFFC62828).withValues(alpha: 0.4)
                  : Colors.white.withValues(alpha: 0.06),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: widget.videoTrack != null
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    VideoTrackRenderer(widget.videoTrack!),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Colors.black87, Colors.transparent],
                          ),
                        ),
                        child: Text(
                          formatMemberLabel(widget.displayName, isLocal: widget.isLocal),
                          style: TextStyle(
                            color: Colors.grey.shade300,
                            fontSize: nameFontSize,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    if (widget.isMuted)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: _MutedBadge(
                          mutedByRemote: true,
                          size: badgeSize,
                          iconSize: badgeIconSize,
                        ),
                      ),
                    if (widget.isMutedByMe)
                      Positioned(
                        top: 6 + (widget.isMuted ? badgeSize + 4 : 0),
                        right: 6,
                        child: _MutedBadge(
                          mutedByRemote: false,
                          size: badgeSize,
                          iconSize: badgeIconSize,
                        ),
                      ),
                    Positioned(
                      top: 6,
                      left: 6,
                      child: IconBtn(
                        icon: Icons.fullscreen_rounded,
                        tooltip: 'Fullscreen',
                        onTap: () => openFullscreenStream(
                          context,
                          widget.videoTrack!,
                          formatMemberLabel(widget.displayName, isLocal: widget.isLocal),
                        ),
                      ),
                    ),
                  ],
                )
              : _buildAvatarLayout(size, nameFontSize, badgeSize, badgeIconSize),
        );

        if (!canShowMenu) return body;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: _onSecondaryTap,
          child: body,
        );
      },
    );
  }

  Widget _buildAvatarLayout(double size, double nameFontSize, double badgeSize, double badgeIconSize) {
    final avatarRadius = (size * 0.25).clamp(24.0, 48.0);
    final fontSize = (avatarRadius * 0.7).clamp(14.0, 32.0);

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Stack(
          alignment: Alignment.bottomRight,
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: widget.isSpeaking
                    ? Border.all(color: AppColors.speakingIndicator, width: 2)
                    : null,
                boxShadow: [
                  if (!widget.isMuted)
                    BoxShadow(
                      color: const Color(0xFFC62828).withValues(alpha: 0.3),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                ],
              ),
              child: CircleAvatar(
                radius: avatarRadius,
                backgroundColor: const Color(0xFF7F1D1D),
                backgroundImage: _avatarImage,
                child: _avatarImage == null
                    ? Text(
                        avatarInitial(widget.displayName),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: fontSize,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : null,
              ),
            ),
            if (widget.isMuted)
              _MutedBadge(
                mutedByRemote: true,
                size: badgeSize,
                iconSize: badgeIconSize,
                borderColor: AppColors.surfaceDark,
              ),
            if (widget.isMutedByMe)
              Positioned(
                top: 0,
                right: 0,
                child: _MutedBadge(
                  mutedByRemote: false,
                  size: badgeSize,
                  iconSize: badgeIconSize,
                  borderColor: AppColors.surfaceDark,
                ),
              ),
          ],
        ),
        SizedBox(height: (size * 0.05).clamp(6.0, 14.0)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            formatMemberLabel(widget.displayName, isLocal: widget.isLocal),
            style: TextStyle(
              color: Colors.grey.shade300,
              fontSize: nameFontSize,
              fontWeight: FontWeight.w500,
            ),
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class SmallMemberTile extends StatefulWidget {
  final String displayName;
  final bool isMuted;
  final bool isSpeaking;
  final Uri? avatarUrl;
  final matrix.User? user;
  final matrix.Room? room;
  final VoiceController? voiceController;
  final bool isMutedByMe;

  const SmallMemberTile({
    super.key,
    required this.displayName,
    required this.isMuted,
    this.isSpeaking = false,
    this.avatarUrl,
    this.user,
    this.room,
    this.voiceController,
    this.isMutedByMe = false,
  });

  @override
  State<SmallMemberTile> createState() => _SmallMemberTileState();
}

class _SmallMemberTileState extends State<SmallMemberTile> {
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _resolveAvatar();
  }

  @override
  void didUpdateWidget(SmallMemberTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarUrl != widget.avatarUrl) {
      _resolveAvatar();
    }
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
      widget.avatarUrl,
      MatrixService.instance.client,
    );
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  void _onSecondaryTap(TapDownDetails d) => openMemberContextMenu(
        context: context,
        details: d,
        user: widget.user,
        room: widget.room,
        voiceController: widget.voiceController,
      );

  @override
  Widget build(BuildContext context) {
    final canShowMenu = widget.user != null && widget.room != null;
    final body = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Container(
        width: 80,
        decoration: BoxDecoration(
          color: AppColors.sidebar,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              alignment: Alignment.bottomRight,
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: widget.isSpeaking
                        ? Border.all(color: AppColors.speakingIndicator, width: 2)
                        : null,
                  ),
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: const Color(0xFF7F1D1D),
                    backgroundImage: _avatarImage,
                    child: _avatarImage == null
                        ? Text(
                            avatarInitial(widget.displayName),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : null,
                  ),
                ),
                if (widget.isMuted)
                  const _MutedBadge(
                    mutedByRemote: true,
                    size: 12,
                    iconSize: 7,
                    borderColor: AppColors.sidebar,
                    borderWidth: 1.5,
                  ),
                if (widget.isMutedByMe)
                  const Positioned(
                    top: 0,
                    right: 0,
                    child: _MutedBadge(
                      mutedByRemote: false,
                      size: 12,
                      iconSize: 7,
                      borderColor: AppColors.sidebar,
                      borderWidth: 1.5,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              widget.displayName,
              style: TextStyle(color: Colors.grey.shade300, fontSize: 9),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );

    if (!canShowMenu) return body;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: _onSecondaryTap,
      child: body,
    );
  }
}

class _MutedBadge extends StatelessWidget {
  final bool mutedByRemote;
  final double size;
  final double iconSize;
  final Color? borderColor;
  final double borderWidth;

  const _MutedBadge({
    required this.mutedByRemote,
    required this.size,
    required this.iconSize,
    this.borderColor,
    this.borderWidth = 2,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: mutedByRemote ? Colors.red.shade700 : Colors.grey.shade600,
        shape: BoxShape.circle,
        border: borderColor != null
            ? Border.all(color: borderColor!, width: borderWidth)
            : null,
      ),
      child: Icon(
        mutedByRemote ? Icons.mic_off_rounded : Icons.volume_off_rounded,
        size: iconSize,
        color: Colors.white,
      ),
    );
  }
}
