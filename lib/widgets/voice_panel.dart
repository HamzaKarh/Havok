import 'dart:async';
import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:matrix/matrix.dart' as matrix;
import '../controllers/voice_controller.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../utils/voice_participants.dart';
import 'voice_panel/helpers.dart';
import 'voice_panel/member_tiles.dart';
import 'voice_panel/stream_widgets.dart';

class VoicePanel extends StatefulWidget {
  final VoiceController voiceController;
  final matrix.Room room;

  const VoicePanel({super.key, required this.voiceController, required this.room});

  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<VoicePanel> {
  RemoteScreenShare? _focusedShare;
  StreamSubscription? _syncSub;

  @override
  void initState() {
    super.initState();
    widget.voiceController.addListener(_onVoiceChanged);
    // Rebuild on matrix sync so late-arriving MSC3401 state events and
    // member profile data refresh the participant list.
    _syncSub = MatrixService.instance.client.onSync.stream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.voiceController.removeListener(_onVoiceChanged);
    _syncSub?.cancel();
    super.dispose();
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    setState(() {
      if (_focusedShare != null) {
        final still = widget.voiceController.subscribedScreenShares.any(
          (s) => s.publication.sid == _focusedShare!.publication.sid,
        );
        if (!still) _focusedShare = null;
      }
      if (_focusedShare == null &&
          widget.voiceController.subscribedScreenShares.isNotEmpty) {
        _focusedShare = widget.voiceController.subscribedScreenShares.first;
      }
    });
  }

  void _setFocus(RemoteScreenShare share) =>
      setState(() => _focusedShare = share);

  String _shareLabel(RemoteScreenShare share, List<VoiceMember> members) {
    for (final m in members) {
      if (m.lkParticipant?.identity == share.participant.identity) {
        return "${m.displayName}'s screen";
      }
    }
    // Member list hasn't picked up this user yet — invert the LK identity hash
    // back to an mxid via MSC3401 state and resolve their Matrix display name.
    final mxid =
        findUserIdForLkParticipant(widget.room, share.participant.identity);
    if (mxid != null) {
      final user = widget.room.unsafeGetUserFromMemoryOrFallback(mxid);
      return "${user.displayName ?? mxidLocalpart(mxid)}'s screen";
    }
    final lkName = share.participant.name;
    if (lkName.isNotEmpty) return "$lkName's screen";
    return share.label;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.voiceController,
      builder: (context, _) {
        final vc = widget.voiceController;
        final subscribed = vc.subscribedScreenShares;
        final hasSubscribed = subscribed.isNotEmpty;
        final hasLocalShare = vc.isSharingScreen && vc.localScreenTrack != null;
        final localUserId = MatrixService.instance.client.userID ?? '';
        final members = buildVoiceMembers(
          widget.room,
          vc.participants,
          localUserId: localUserId,
        );

        return Container(
          color: AppColors.background,
          child: hasSubscribed
              ? _buildStreamLayout(subscribed, hasLocalShare, vc, members, context)
              : _buildGridOnly(vc, members),
        );
      },
    );
  }

  Widget _buildStreamLayout(
    List<RemoteScreenShare> subscribed,
    bool hasLocalShare,
    VoiceController vc,
    List<VoiceMember> members,
    BuildContext context,
  ) {
    final focused =
        (_focusedShare != null &&
            subscribed.any(
              (s) => s.publication.sid == _focusedShare!.publication.sid,
            ))
        ? _focusedShare!
        : subscribed.first;

    return Column(
      children: [
        Expanded(
          flex: 3,
          child: FocusedStream(
            share: focused,
            label: _shareLabel(focused, members),
            onClose: () async {
              await vc.unsubscribeFromScreen(focused);
              setState(() => _focusedShare = null);
            },
            onFullscreen: () => _openFullscreen(context, focused, members),
            onContextMenu: (pos) => _showShareMenu(context, pos, focused),
          ),
        ),
        SizedBox(
          height: 120,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              ...subscribed.map(
                (share) => SubscribedThumbnail(
                  share: share,
                  label: _shareLabel(share, members),
                  isFocused: share.publication.sid == focused.publication.sid,
                  onTap: () => _setFocus(share),
                  onUnsubscribe: () async {
                    await vc.unsubscribeFromScreen(share);
                    setState(() {
                      if (_focusedShare?.publication.sid ==
                          share.publication.sid) {
                        _focusedShare = null;
                      }
                    });
                  },
                  onContextMenu: (pos) => _showShareMenu(context, pos, share),
                ),
              ),
              if (hasLocalShare)
                LocalScreenThumbnail(track: vc.localScreenTrack!),
              const ThumbnailDivider(),
              ..._buildMemberTiles(vc, members),
              ..._buildAvailableShares(vc, members),
            ],
          ),
        ),
      ],
    );
  }

  /// Get the camera VideoTrack for a remote participant, if they have one published, subscribed, and not muted.
  VideoTrack? _remoteCameraTrack(RemoteParticipant participant) {
    for (final pub in participant.videoTrackPublications) {
      if (pub.source == TrackSource.camera && pub.subscribed && !pub.muted) {
        final track = pub.track;
        if (track is VideoTrack) return track;
      }
    }
    return null;
  }

  Widget _buildGridOnly(VoiceController vc, List<VoiceMember> members) {
    final client = MatrixService.instance.client;
    final myId = client.userID ?? '';
    final myUser = widget.room.unsafeGetUserFromMemoryOrFallback(myId);
    final myName = myUser.displayName ?? mxidLocalpart(myId);

    final localTile = MemberTile(key: const ValueKey('local'), displayName: myName, isMuted: vc.isMuted, isLocal: true, isSpeaking: vc.noiseCancellationEnabled && vc.isGateOpen, avatarUrl: myUser.avatarUrl, videoTrack: vc.localCameraTrack);

    final items = <Widget>[
      localTile,
      ...members.map(
        (m) {
          final lk = m.lkParticipant;
          return MemberTile(
            key: ValueKey(m.memberId),
            displayName: m.displayName,
            isMuted: lk == null ? false : !lk.isMicrophoneEnabled(),
            isLocal: false,
            isSpeaking: lk?.isSpeaking ?? false,
            avatarUrl: m.user.avatarUrl,
            videoTrack: lk == null ? null : _remoteCameraTrack(lk),
            user: m.user,
            room: widget.room,
            voiceController: vc,
            isMutedByMe: vc.isUserMutedByMe(m.user.id),
          );
        },
      ),
      ..._buildAvailableShares(vc, members),
      if (vc.isSharingScreen && vc.localScreenTrack != null)
        LocalScreenGridTile(track: vc.localScreenTrack!),
    ];

    if (items.length == 1) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 180,
              height: 180,
              child: localTile,
            ),
            const SizedBox(height: 24),
            Text(
              'No one else is here',
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final count = items.length;
        final cols = count <= 2
            ? count
            : count <= 4
                ? 2
                : count <= 9
                    ? 3
                    : 4;
        final rows = (count / cols).ceil();
        final spacing = 12.0;
        final availW = constraints.maxWidth - 48 - (spacing * (cols - 1));
        final availH = constraints.maxHeight - 48 - (spacing * (rows - 1));
        final tileW = availW / cols;
        final tileH = availH / rows;
        final aspect = tileW / tileH;

        return GridView.builder(
          padding: const EdgeInsets.all(24),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            childAspectRatio: aspect.clamp(0.5, 2.5),
          ),
          itemCount: items.length,
          itemBuilder: (_, i) => items[i],
        );
      },
    );
  }

  List<Widget> _buildMemberTiles(
    VoiceController vc,
    List<VoiceMember> members,
  ) {
    final myId = MatrixService.instance.client.userID ?? '';
    final myUser = widget.room.unsafeGetUserFromMemoryOrFallback(myId);
    final myName = myUser.displayName ?? mxidLocalpart(myId);
    return [
      SmallMemberTile(key: const ValueKey('local'), displayName: myName, isMuted: vc.isMuted, isSpeaking: vc.noiseCancellationEnabled && vc.isGateOpen, avatarUrl: myUser.avatarUrl),
      ...members.map(
        (m) {
          final lk = m.lkParticipant;
          return SmallMemberTile(
            key: ValueKey(m.memberId),
            displayName: m.displayName,
            isMuted: lk == null ? false : !lk.isMicrophoneEnabled(),
            isSpeaking: lk?.isSpeaking ?? false,
            avatarUrl: m.user.avatarUrl,
            user: m.user,
            room: widget.room,
            voiceController: vc,
            isMutedByMe: vc.isUserMutedByMe(m.user.id),
          );
        },
      ),
    ];
  }

  List<Widget> _buildAvailableShares(
    VoiceController vc,
    List<VoiceMember> members,
  ) {
    return vc.remoteScreenShares
        .where((s) => !s.isSubscribed)
        .map(
          (share) => AvailableShareTile(
            share: share,
            label: _shareLabel(share, members),
            onSubscribe: () async {
              await vc.subscribeToScreen(share);
              setState(() => _focusedShare ??= share);
            },
          ),
        )
        .toList();
  }

  void _showShareMenu(
    BuildContext context,
    Offset position,
    RemoteScreenShare share,
  ) {
    final vc = widget.voiceController;
    showScreenShareContextMenu(
      context: context,
      position: position,
      vc: vc,
      share: share,
      onStopWatching: () async {
        await vc.unsubscribeFromScreen(share);
        if (mounted) {
          setState(() {
            if (_focusedShare?.publication.sid == share.publication.sid) {
              _focusedShare = null;
            }
          });
        }
      },
    );
  }

  void _openFullscreen(
    BuildContext context,
    RemoteScreenShare share,
    List<VoiceMember> members,
  ) {
    final track = share.track;
    if (track == null) return;
    openFullscreenStream(context, track, _shareLabel(share, members));
  }
}
