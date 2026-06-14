import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart'
    show RemoteParticipant, TrackSource;
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../controllers/room_controller.dart';
import '../../controllers/voice_controller.dart';
import '../../services/matrix_service.dart';
import '../../services/voice_service.dart';
import '../../utils/voice_participants.dart';
import '../../utils/avatar.dart';
import '../../utils/responsive.dart';
import '../room_context_menu.dart';
import '../user_context_menu.dart';

class ChannelTile extends StatefulWidget {
  final Room room;
  final bool isVoice;
  final RoomController roomController;
  final VoiceController voiceController;
  final VoidCallback onTap;

  const ChannelTile({
    super.key,
    required this.room,
    required this.isVoice,
    required this.roomController,
    required this.voiceController,
    required this.onTap,
  });

  @override
  State<ChannelTile> createState() => _ChannelTileState();
}

class _ChannelTileState extends State<ChannelTile> {
  bool _hovering = false;
  StreamSubscription? _syncSub;
  List<String>? _lastSeenStateKeys;
  String _lastVoiceSig = '';

  bool get _isSelected =>
      widget.roomController.selectedRoom?.id == widget.room.id;

  bool get _isPublic =>
      widget.room.joinRules == JoinRules.public;

  @override
  void initState() {
    super.initState();
    _lastVoiceSig = _computeVoiceSig();
    widget.roomController.addListener(_onRoomControllerChanged);
    widget.voiceController.addListener(_onVoiceControllerChanged);
    if (widget.isVoice) {
      if (kDebugMode) {
        final raw = widget.room.states[kCallMemberEventType];
        debugPrint(
          '[voice-debug] INIT tile room=${widget.room.id} '
          'partial=${widget.room.partial} '
          'rawStateKeys=${raw?.keys.toList()}',
        );
      }
      _syncSub = MatrixService.instance.client.onSync.stream.listen((update) {
        if (kDebugMode) {
          final roomUpdate = update.rooms?.join?[widget.room.id];
          final stateEvents = roomUpdate?.state
              ?.where((e) => e.type == kCallMemberEventType)
              .toList();
          if (stateEvents != null && stateEvents.isNotEmpty) {
            debugPrint(
              '[voice-debug] SYNC delivered ${stateEvents.length} call.member '
              'event(s) for room=${widget.room.id}: '
              '${stateEvents.map((e) => '[sk=${e.stateKey} sender=${e.senderId}]').toList()}',
            );
          }
        }
        if (mounted) setState(() {});
      });
    }
    _loadRoomState();
  }

  Future<void> _loadRoomState() async {
    if (widget.room.partial) {
      if (kDebugMode && widget.isVoice) {
        final before = widget.room.states[kCallMemberEventType];
        debugPrint(
          '[voice-debug] POSTLOAD before room=${widget.room.id} '
          'rawStateKeys=${before?.keys.toList()}',
        );
      }
      await widget.room.postLoad();
      if (kDebugMode && widget.isVoice) {
        final after = widget.room.states[kCallMemberEventType];
        debugPrint(
          '[voice-debug] POSTLOAD after  room=${widget.room.id} '
          'rawStateKeys=${after?.keys.toList()}',
        );
      }
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    widget.roomController.removeListener(_onRoomControllerChanged);
    widget.voiceController.removeListener(_onVoiceControllerChanged);
    _syncSub?.cancel();
    super.dispose();
  }

  void _onRoomControllerChanged() {
    if (mounted) setState(() {});
  }

  // Gate voiceController rebuilds: a single mute toggle in a different room
  // fires notifyListeners for every tile in the sidebar. Skip the rebuild
  // unless something rendered by *this* tile actually changed.
  void _onVoiceControllerChanged() {
    final sig = _computeVoiceSig();
    if (sig == _lastVoiceSig) return;
    _lastVoiceSig = sig;
    if (mounted) setState(() {});
  }

  String _computeVoiceSig() {
    final vc = widget.voiceController;
    final here = vc.isConnectedToRoom(widget.room.id);
    if (!here) {
      // The only thing a non-active tile cares about: whether we're in some
      // voice room at all (affects nothing visually today, but cheap to keep
      // honest in case the tile starts to render a "switch room" affordance).
      return vc.isConnected ? 'other' : 'none';
    }
    final buf = StringBuffer('here:${vc.isSharingScreen}:${vc.remoteScreenShares.length}');
    for (final p in vc.participants) {
      final hasScreen = p.videoTrackPublications
          .any((pub) => pub.source == TrackSource.screenShareVideo);
      buf.write('|${p.identity}:${p.isMicrophoneEnabled()}:${p.isSpeaking}:$hasScreen');
    }
    return buf.toString();
  }

  Future<void> _handleVoiceJoin() async {
    if (widget.voiceController.isConnectedToRoom(widget.room.id)) return;
    final liveKit = MatrixService.instance.liveKit;
    if (liveKit == null) return;
    try {
      if (widget.voiceController.isConnected) {
        await widget.voiceController.leaveVoice();
      }
      final creds = await fetchVoiceCredentials(
        client: MatrixService.instance.client,
        liveKit: liveKit,
        roomId: widget.room.id,
      );
      await widget.voiceController.joinVoice(creds.url, creds.jwt, widget.room.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Voice error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final voiceParticipants = widget.isVoice
        ? getVoiceParticipants(widget.room)
        : <User>[];
    if (widget.isVoice && kDebugMode) {
      final raw = widget.room.states[kCallMemberEventType];
      final currentKeys = raw?.keys.toList() ?? const <String>[];
      final prev = _lastSeenStateKeys;
      if (prev != null) {
        final removed = prev.where((k) => !currentKeys.contains(k)).toList();
        final added = currentKeys.where((k) => !prev.contains(k)).toList();
        if (removed.isNotEmpty || added.isNotEmpty) {
          debugPrint(
            '[voice-debug] DELTA   tile room=${widget.room.id} '
            'added=$added removed=$removed',
          );
        }
      }
      _lastSeenStateKeys = currentKeys;
      debugPrint(
        '[voice-debug] RENDER tile room=${widget.room.id} partial=${widget.room.partial} '
        'rawStateKeys=$currentKeys voiceParticipants='
        '${voiceParticipants.map((u) => u.id).toList()}',
      );
    }

    final hasScreenShare = widget.isVoice &&
        widget.voiceController.isConnectedToRoom(widget.room.id) &&
        (widget.voiceController.remoteScreenShares.isNotEmpty ||
            widget.voiceController.isSharingScreen);

    Color bg = Colors.transparent;
    if (_isSelected) {
      bg = AppColors.inputField;
    } else if (_hovering) {
      bg = AppColors.hoverBackground;
    }

    return RoomContextMenu(
      room: widget.room,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Channel row
          MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovering = true),
            onExit: (_) => setState(() => _hovering = false),
            child: GestureDetector(
              onTap: () {
                if (widget.isVoice) {
                  // Voice channels: join voice on click, also select the room
                  widget.onTap();
                  _handleVoiceJoin();
                } else {
                  widget.onTap();
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Center(
                            child: Icon(
                              widget.isVoice ? Icons.volume_up_rounded : Icons.tag,
                              size: 18,
                              color: _isSelected || widget.room.isUnread
                                  ? Colors.white
                                  : Colors.grey.shade500,
                            ),
                          ),
                          if (widget.room.encrypted)
                            Positioned(
                              top: -2,
                              right: -3,
                              child: Icon(
                                Icons.lock,
                                size: 11,
                                color: _isSelected ? Colors.green.shade300 : Colors.green.shade600,
                              ),
                            ),
                          if (_isPublic)
                            Positioned(
                              bottom: -2,
                              right: -3,
                              child: Icon(
                                Icons.public,
                                size: 11,
                                color: _isSelected ? Colors.grey.shade300 : Colors.grey.shade500,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.room.getLocalizedDisplayname(),
                        style: TextStyle(
                          color: _isSelected
                              ? Colors.white
                              : _hovering
                              ? Colors.white70
                              : widget.room.isUnread
                              ? Colors.white
                              : Colors.grey.shade500,
                          fontWeight: _isSelected || widget.room.isUnread
                              ? FontWeight.w600
                              : FontWeight.normal,
                          fontSize: 15,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),

                    if (hasScreenShare)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.screen_share_rounded,
                          size: 14,
                          color: Colors.red.shade400,
                        ),
                      ),


                    if (widget.isVoice && _hovering)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: GestureDetector(
                          onTap: () {
                            widget.onTap();
                          },
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Tooltip(
                              message: 'Open chat',
                              child: Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 14,
                                color: Colors.grey.shade400,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Participant count badge when not expanded
                    if (widget.isVoice &&
                        voiceParticipants.isNotEmpty &&
                        !_isSelected)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.shade700,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${voiceParticipants.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),

                    if (widget.room.notificationCount > 0)
                      Container(
                        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          '${widget.room.notificationCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            height: 1,
                          ),
                        ),
                      ),

                    // '...' always visible on mobile, hidden on desktop
                    if (Responsive.isMobile(context))
                      GestureDetector(
                        onTap: () {},
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Icon(
                              Icons.more_vert,
                              size: 16,
                              color: Colors.grey.shade400,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ),
          ),
          ),

          // Nested voice participants — Discord style
          if (widget.isVoice && voiceParticipants.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 28, bottom: 4),
              child: Column(
                children: voiceParticipants
                    .map(
                      (user) => _VoiceParticipantRow(
                        key: ValueKey(user.id),
                        user: user,
                        room: widget.room,
                        voiceController: widget.voiceController,
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _VoiceParticipantRow extends StatefulWidget {
  final User user;
  final Room room;
  final VoiceController voiceController;

  const _VoiceParticipantRow({
    super.key,
    required this.user,
    required this.room,
    required this.voiceController,
  });

  @override
  State<_VoiceParticipantRow> createState() => _VoiceParticipantRowState();
}

class _VoiceParticipantRowState extends State<_VoiceParticipantRow> {
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _resolveAvatar();
  }

  @override
  void didUpdateWidget(_VoiceParticipantRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.avatarUrl != widget.user.avatarUrl) {
      _avatarImage = null;
      _resolveAvatar();
    } else if (_avatarImage == null && widget.user.avatarUrl != null) {
      // First sync after cold start may deliver the URL; retry resolution.
      _resolveAvatar();
    }
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
        widget.user.avatarUrl, MatrixService.instance.client, size: 40);
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  RemoteParticipant? get _remoteLk {
    final client = MatrixService.instance.client;
    if (widget.user.id == client.userID) return null;
    return findLkParticipantForUser(
      widget.room,
      widget.user.id,
      widget.voiceController.participants,
    );
  }

  bool get _isMuted {
    final client = MatrixService.instance.client;
    if (widget.user.id == client.userID) return widget.voiceController.isMuted;
    final remote = _remoteLk;
    if (remote == null) return false;
    return !remote.isMicrophoneEnabled();
  }

  bool get _isSharingScreen {
    final client = MatrixService.instance.client;
    if (widget.user.id == client.userID) {
      return widget.voiceController.isSharingScreen;
    }
    final remote = _remoteLk;
    if (remote == null) return false;
    return remote.videoTrackPublications
        .any((p) => p.source == TrackSource.screenShareVideo);
  }

  bool get _isDeafened {
    final client = MatrixService.instance.client;
    if (widget.user.id == client.userID) {
      return widget.voiceController.isDeafened;
    }
    return isUserDeafenedInRoom(widget.room, widget.user.id);
  }

  void _onSecondaryTap(TapDownDetails d) {
    showUserContextMenu(
      context: context,
      position: d.globalPosition,
      room: widget.room,
      user: widget.user,
      voiceController: widget.voiceController,
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayName =
        widget.user.displayName ?? mxidLocalpart(widget.user.id);

    final vc = widget.voiceController;
    final isMe = widget.user.id == MatrixService.instance.client.userID;
    final canShowMenu = !isMe;
    final mutedByMe = !isMe &&
        vc.isConnectedToRoom(widget.room.id) &&
        vc.isUserMutedByMe(widget.user.id);

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          // Small avatar
          Stack(
            children: [
              CircleAvatar(
                radius: 10,
                backgroundColor: Colors.blueGrey.shade700,
                backgroundImage: _avatarImage,
                child: _avatarImage == null
                    ? Text(
                        displayName[0].toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : null,
              ),
              // Green speaking dot
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.sidebar, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              displayName,
              style: TextStyle(color: Colors.grey.shade400, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Screen share indicator
          if (_isSharingScreen)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(Icons.screen_share_rounded, size: 15, color: Colors.red.shade400),
            ),
          if (_isMuted)
            Padding(
              padding: EdgeInsets.only(right: (_isDeafened || mutedByMe) ? 4 : 0),
              child: Icon(Icons.mic_off_rounded, size: 15, color: Colors.red.shade400),
            ),
          if (mutedByMe)
            Padding(
              padding: EdgeInsets.only(right: _isDeafened ? 4 : 0),
              child: Icon(Icons.volume_off_rounded, size: 15, color: Colors.grey.shade500),
            ),
          // Deafen indicator
          if (_isDeafened)
            Icon(Icons.headset_off_rounded, size: 15, color: Colors.red.shade400),
        ],
      ),
    );

    if (!canShowMenu) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: _onSecondaryTap,
      child: row,
    );
  }
}
