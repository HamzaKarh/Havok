import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../controllers/notification_controller.dart';
import '../../controllers/voice_controller.dart';
import '../../screens/user_settings.dart';
import '../../services/matrix_service.dart';
import '../../utils/avatar.dart';
import '../../utils/voice_participants.dart' show mxidLocalpart;
import '../common/clickable.dart';
import '../screen_picker_dialog.dart';
import 'soundboard_popup.dart';

const _kPingGoodMs = 150;
const _kPingWarnMs = 250;

class UserPanel extends StatefulWidget {
  final VoiceController voiceController;
  final NotificationController notificationController;

  const UserPanel({
    super.key,
    required this.voiceController,
    required this.notificationController,
  });

  @override
  State<UserPanel> createState() => _UserPanelState();
}

class _UserPanelState extends State<UserPanel> {
  NetworkImage? _avatarImage;
  bool _fetching = false;
  Uri? _lastMxcUrl;

  @override
  void initState() {
    super.initState();
    _fetchAvatar();
    MatrixService.instance.profileChanged.addListener(_onProfileChanged);
  }

  @override
  void dispose() {
    MatrixService.instance.profileChanged.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    _lastMxcUrl = null; // force re-resolve
    _fetchAvatar();
  }

  Future<void> _fetchAvatar() async {
    if (_fetching) return;
    _fetching = true;
    try {
      final client = MatrixService.instance.client;
      final profile = await client.fetchOwnProfile();
      if (!mounted) return;
      final mxcUrl = profile.avatarUrl;
      if (mxcUrl == _lastMxcUrl) return;
      _lastMxcUrl = mxcUrl;
      final image = await resolveAvatarImage(mxcUrl, client);
      if (mounted) {
        setState(() => _avatarImage = image);
      }
    } catch (_) {
    } finally {
      _fetching = false;
    }
  }

  Color _pingColor(int? pingMs) {
    if (pingMs == null) return Colors.grey.shade500;
    if (pingMs < _kPingGoodMs) return AppColors.pingGood;
    if (pingMs < _kPingWarnMs) return AppColors.pingWarn;
    return AppColors.pingBad;
  }

  String _voiceLabel() {
    final roomId = widget.voiceController.currentMatrixRoomId;
    if (roomId == null) return '';
    final client = MatrixService.instance.client;
    final room = client.getRoomById(roomId);
    if (room == null) return '';
    final roomName = room.getLocalizedDisplayname();
    final spaceParents = room.spaceParents;
    if (spaceParents.isNotEmpty) {
      final spaceId = spaceParents.first.roomId;
      if (spaceId != null) {
        final space = client.getRoomById(spaceId);
        if (space != null) return '${space.getLocalizedDisplayname()}/$roomName';
      }
    }
    return roomName;
  }

  @override
  Widget build(BuildContext context) {
    final client = MatrixService.instance.client;
    final userId = client.userID ?? '';
    final displayName = mxidLocalpart(userId);

    return AnimatedBuilder(
      animation: widget.voiceController,
      builder: (context, _) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceDark,
            border: Border(
              top: BorderSide(color: AppColors.background, width: 1),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Ping indicator + voice action buttons — only when connected
              if (widget.voiceController.isConnected) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Tooltip(
                        message: widget.voiceController.pingMs != null
                            ? '${widget.voiceController.pingMs}ms'
                            : 'Measuring...',
                        child: Container(
                          width: 32,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _pingColor(widget.voiceController.pingMs)
                                .withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Center(
                            child: Transform.rotate(
                              angle: math.pi / 4,
                              child: Icon(
                                Icons.wifi,
                                size: 18,
                                color: _pingColor(widget.voiceController.pingMs),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _voiceLabel(),
                          style: TextStyle(
                            color: Colors.grey.shade300,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      _PanelIconButton(
                        icon: Icons.graphic_eq_rounded,
                        tooltip: widget.voiceController.isSoundboardMuted
                            ? 'Unmute soundboard'
                            : 'Mute soundboard',
                        active: true,
                        danger: widget.voiceController.isSoundboardMuted,
                        crossed: true,
                        onTap: widget.voiceController.toggleSoundboardMute,
                      ),
                      const SizedBox(width: 8),
                      _PanelIconButton(
                        icon: Icons.call_end_rounded,
                        tooltip: 'Disconnect',
                        active: true,
                        danger: true,
                        onTap: widget.voiceController.leaveVoice,
                      ),
                    ],
                  ),
                ),
                // Voice action buttons row
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _PanelIconButton(
                        icon: Icons.graphic_eq_rounded,
                        tooltip: 'Soundboard',
                        active: widget.voiceController.playingSound != null,
                        size: 38,
                        iconSize: 20,
                        onTap: () => SoundboardPopup.show(
                          context,
                          widget.voiceController,
                        ),
                      ),
                      _PanelIconButton(
                        icon: widget.voiceController.isSharingScreen
                            ? Icons.stop_screen_share_rounded
                            : Icons.screen_share_rounded,
                        tooltip: widget.voiceController.isSharingScreen
                            ? 'Stop sharing'
                            : 'Share screen',
                        active: true,
                        danger: widget.voiceController.isSharingScreen,
                        size: 38,
                        iconSize: 20,
                        onTap: () {
                          final messenger = ScaffoldMessenger.of(context);
                          widget.voiceController.toggleScreenShare(
                            messenger: messenger,
                            showPicker: () => showDialog<ScreenShareSettings>(
                              context: context,
                              builder: (_) => const ScreenSelectDialog(),
                            ),
                          );
                        },
                      ),
                      _PanelIconButton(
                        icon: widget.voiceController.isCameraEnabled
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        tooltip: widget.voiceController.isCameraEnabled
                            ? 'Turn off camera'
                            : 'Turn on camera',
                        active: widget.voiceController.isCameraEnabled,
                        size: 38,
                        iconSize: 20,
                        onTap: widget.voiceController.toggleCamera,
                      ),
                      _PanelIconButton(
                        icon: widget.voiceController.isMuted
                            ? Icons.mic_off_rounded
                            : Icons.mic_rounded,
                        tooltip: widget.voiceController.isMuted ? 'Unmute' : 'Mute',
                        active: !widget.voiceController.isMuted,
                        danger: widget.voiceController.isMuted,
                        size: 38,
                        iconSize: 20,
                        onTap: widget.voiceController.toggleMute,
                      ),
                      _PanelIconButton(
                        icon: widget.voiceController.isDeafened
                            ? Icons.headset_off_rounded
                            : Icons.headset_rounded,
                        tooltip: widget.voiceController.isDeafened ? 'Undeafen' : 'Deafen',
                        active: !widget.voiceController.isDeafened,
                        danger: widget.voiceController.isDeafened,
                        size: 38,
                        iconSize: 20,
                        onTap: widget.voiceController.toggleDeafen,
                      ),
                    ],
                  ),
                ),
              ],
              // Avatar + Name + Status + notification + settings (+ disconnect when in voice)
              Row(
                children: [
                  Clickable(
                    onTap: () => UserSettingsPage.show(context, widget.voiceController),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: AppColors.accent,
                        backgroundImage: _avatarImage,
                        child: _avatarImage == null
                            ? Text(
                                avatarInitial(displayName),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: widget.voiceController.isConnected
                                    ? Colors.red.shade400
                                    : Colors.green.shade400,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              widget.voiceController.isConnected ? 'In voice' : 'Online',
                              style: TextStyle(
                                color: Colors.grey.shade400,
                                fontSize: 10.5,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _NotificationBell(controller: widget.notificationController),
                  const SizedBox(width: 4),
                  _PanelIconButton(
                    icon: Icons.settings_rounded,
                    tooltip: 'User Settings',
                    active: true,
                    onTap: () => UserSettingsPage.show(context, widget.voiceController),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PanelIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final bool danger;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final bool crossed;

  const _PanelIconButton({
    required this.icon,
    required this.tooltip,
    required this.active,
    this.danger = false,
    this.onTap,
    this.size = 32,
    this.iconSize = 18,
    this.crossed = false,
  });

  @override
  State<_PanelIconButton> createState() => _PanelIconButtonState();
}

class _PanelIconButtonState extends State<_PanelIconButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: _hovering
                  ? AppColors.hoverBackground
                  : widget.danger && widget.active
                      ? Colors.red.shade400.withValues(alpha: 0.1)
                      : widget.active
                          ? Colors.grey.shade300.withValues(alpha: 0.05)
                          : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Builder(builder: (_) {
              final color = widget.onTap == null
                  ? Colors.grey.shade600
                  : widget.danger
                      ? Colors.red.shade400
                      : Colors.grey.shade300;
              final icon = Icon(
                widget.icon,
                size: widget.iconSize,
                color: color,
              );
              if (!widget.crossed) return icon;
              return Stack(
                alignment: Alignment.center,
                children: [
                  icon,
                  Transform.rotate(
                    angle: -math.pi / 4,
                    child: Container(
                      width: widget.iconSize,
                      height: 2,
                      color: color,
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Notification bell with badge + popup
// ---------------------------------------------------------------------------

class _NotificationBell extends StatefulWidget {
  final NotificationController controller;

  const _NotificationBell({required this.controller});

  @override
  State<_NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<_NotificationBell> {
  bool _hovering = false;

  void _showPopup(BuildContext context) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => _NotificationPopup(controller: widget.controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final count = widget.controller.count;

        return Tooltip(
          message: 'Notifications',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovering = true),
            onExit: (_) => setState(() => _hovering = false),
            child: GestureDetector(
              onTap: () => _showPopup(context),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: _hovering
                      ? AppColors.hoverBackground
                      : Colors.grey.shade300.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      Icons.notifications_rounded,
                      size: 18,
                      color: Colors.grey.shade300,
                    ),
                    if (count > 0)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 14,
                            minHeight: 14,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            '$count',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Notification popup dialog
// ---------------------------------------------------------------------------

class _NotificationPopup extends StatefulWidget {
  final NotificationController controller;

  const _NotificationPopup({required this.controller});

  @override
  State<_NotificationPopup> createState() => _NotificationPopupState();
}

class _NotificationPopupState extends State<_NotificationPopup> {
  bool _processing = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _accept(Room room) async {
    if (_processing) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _processing = true);
    try {
      if (room.isSpace) {
        await widget.controller.acceptSpace(room);
        return;
      }

      // Check for a pending parent space invite.
      final pendingSpace = widget.controller.pendingSpaceInviteFor(room);
      if (pendingSpace != null) {
        final spaceName = pendingSpace.getLocalizedDisplayname();
        final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AlertDialog(
            title: const Text('Join Space Required'),
            content: Text(
              'Joining this room requires joining "$spaceName".',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Confirm'),
              ),
            ],
          ),
        );
        // User cancelled → leave both invites unanswered.
        if (confirmed != true) return;
        await widget.controller.acceptRoom(room, alsoAcceptSpace: pendingSpace);
      } else {
        await widget.controller.acceptRoom(room);
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to accept: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _decline(Room room) async {
    if (_processing) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _processing = true);
    try {
      if (room.isSpace) {
        await widget.controller.declineSpace(room);
      } else {
        await widget.controller.declineRoom(room);
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to decline: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invites = widget.controller.invites;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 440,
          constraints: const BoxConstraints(maxHeight: 480),
          decoration: BoxDecoration(
            color: AppColors.sidebar,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
                child: Row(
                  children: [
                    Icon(
                      Icons.notifications_rounded,
                      size: 20,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Notifications',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Divider(color: AppColors.background, height: 16),

              // Content
              if (invites.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Column(
                    children: [
                      Icon(
                        Icons.notifications_none_rounded,
                        size: 40,
                        color: Colors.grey.shade600,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No notifications',
                        style: TextStyle(
                          color: Colors.grey.shade500,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: invites.length,
                    itemBuilder: (_, i) => _InviteRow(
                      room: invites[i],
                      onAccept: _processing ? null : () => _accept(invites[i]),
                      onDecline: _processing ? null : () => _decline(invites[i]),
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

// ---------------------------------------------------------------------------
// Invite row inside popup
// ---------------------------------------------------------------------------

class _InviteRow extends StatefulWidget {
  final Room room;
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;

  const _InviteRow({
    required this.room,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  State<_InviteRow> createState() => _InviteRowState();
}

class _InviteRowState extends State<_InviteRow> {
  bool _hovering = false;

  String get _label {
    final roomName = widget.room.getLocalizedDisplayname();
    final inviter = _inviterName;

    if (widget.room.isSpace) {
      return inviter != null
          ? '$inviter invited you to $roomName'
          : 'You were invited to $roomName';
    }

    final spaceName = _parentSpaceName;
    if (spaceName != null) {
      return inviter != null
          ? '$inviter invited you to #$roomName in $spaceName'
          : 'You were invited to #$roomName in $spaceName';
    }

    return inviter != null
        ? '$inviter invited you to #$roomName'
        : 'You were invited to #$roomName';
  }

  String? get _inviterName {
    final myId = widget.room.client.userID;
    if (myId == null) return null;
    final memberEvent = widget.room.getState(EventTypes.RoomMember, myId);
    if (memberEvent == null) return null;
    final senderId = memberEvent.senderId;
    if (senderId == myId) return null;
    final inviterProfile =
        widget.room.getState(EventTypes.RoomMember, senderId);
    final displayName =
        inviterProfile?.content.tryGet<String>('displayname');
    if (displayName != null && displayName.isNotEmpty) return displayName;
    return mxidLocalpart(senderId);
  }

  String? get _parentSpaceName {
    final client = widget.room.client;
    // Access states map directly — spaceParents filters by via.isNotEmpty
    // which fails for stripped state on invited rooms.
    final parentStates = widget.room.states[EventTypes.SpaceParent];
    if (parentStates != null) {
      for (final spaceId in parentStates.keys) {
        final space = client.getRoomById(spaceId);
        if (space != null) return space.getLocalizedDisplayname();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: _hovering ? AppColors.hoverBackground : Colors.transparent,
        child: Row(
          children: [
            Icon(
              widget.room.isSpace ? Icons.workspaces_outlined : Icons.tag,
              size: 18,
              color: Colors.grey.shade400,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _label,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            _ActionButton(
              icon: Icons.check,
              color: Colors.green,
              tooltip: 'Accept',
              onTap: widget.onAccept,
            ),
            const SizedBox(width: 6),
            _ActionButton(
              icon: Icons.close,
              color: Colors.red,
              tooltip: 'Decline',
              onTap: widget.onDecline,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Action button (accept / decline)
// ---------------------------------------------------------------------------

class _ActionButton extends StatefulWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onTap;

  const _ActionButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.4,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: _hovering && enabled
                    ? widget.color.withValues(alpha: 0.2)
                    : widget.color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(widget.icon, size: 16, color: widget.color),
            ),
          ),
        ),
      ),
    );
  }
}
