import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import '../controllers/room_controller.dart';
import '../controllers/voice_controller.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../utils/favorite_contacts.dart';
import '../utils/snackbar.dart';
import 'member_sidebar.dart' show confirmBlockUser;

const _kMenuItemPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 4);
const _kMenuTextStyle = TextStyle(color: Colors.white, fontSize: 13);
const _kMenuIconColor = Colors.white70;

/// Convenience wrapper around [showUserContextMenu] for member tiles whose
/// [user] / [room] fields are nullable. No-op when either is null.
void openMemberContextMenu({
  required BuildContext context,
  required TapDownDetails details,
  required User? user,
  required Room? room,
  VoiceController? voiceController,
}) {
  if (user == null || room == null) return;
  showUserContextMenu(
    context: context,
    position: details.globalPosition,
    room: room,
    user: user,
    voiceController: voiceController,
  );
}

/// Right-click / long-press context menu for a Matrix [user] inside [room].
///
/// When [voiceController] is provided AND the local user is connected to the
/// same voice room, a "Voice" section is prepended with a per-user mute toggle
/// and a volume slider. Everything below stays identical to the standard user
/// menu (Send Message, Add Contact, Copy ID, Kick, Ban, Block).
Future<void> showUserContextMenu({
  required BuildContext context,
  required Offset position,
  required Room room,
  required User user,
  RoomController? roomController,
  VoidCallback? onHomeSelected,
  VoiceController? voiceController,
}) async {
  final client = MatrixService.instance.client;
  final isMe = user.id == client.userID;
  if (isMe) return;

  final myPower = room.ownPowerLevel;
  final targetPower = room.getPowerLevelByUserId(user.id);
  final plEvent = room.getState(EventTypes.RoomPowerLevels);
  final kickLevel = (plEvent?.content['kick'] as num?)?.toInt() ?? 50;
  final banLevel = (plEvent?.content['ban'] as num?)?.toInt() ?? 50;
  final canKick = myPower >= kickLevel && myPower > targetPower;
  final canBan = myPower >= banLevel && myPower > targetPower;
  final isFav = isFavoriteContact(client, user.id);

  final showVoiceSection = voiceController != null &&
      voiceController.isConnectedToRoom(room.id);

  final items = <PopupMenuEntry>[
    if (showVoiceSection) ...[
      _sectionHeaderItem('Voice'),
      _muteToggleItem(voiceController, user.id),
      _volumeSliderItem(voiceController, user.id, context),
      const PopupMenuDivider(),
    ],
    _ContextMenuItem(
      icon: Icons.message_outlined,
      label: 'Send Message',
      onTap: () => _openOrCreateDM(
        context,
        user,
        roomController,
        onHomeSelected,
      ),
    ),
    _ContextMenuItem(
      icon: isFav
          ? Icons.person_remove_alt_1_outlined
          : Icons.person_add_alt_1_outlined,
      label: isFav ? 'Remove from Contacts' : 'Add to Contacts',
      onTap: () => toggleFavoriteContact(client, user.id),
    ),
    _ContextMenuItem(
      icon: Icons.copy,
      label: 'Copy User ID',
      onTap: () {
        Clipboard.setData(ClipboardData(text: user.id));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('User ID copied')),
        );
      },
    ),
    if (canKick || canBan) const PopupMenuDivider(),
    if (canKick)
      _ContextMenuItem(
        icon: Icons.person_remove_outlined,
        label: 'Kick',
        color: Colors.orange.shade400,
        onTap: () => _confirmKick(context, room, user),
      ),
    if (canBan)
      _ContextMenuItem(
        icon: Icons.block,
        label: 'Ban',
        color: Colors.red.shade400,
        onTap: () => _confirmBan(context, room, user),
      ),
    const PopupMenuDivider(),
    _ContextMenuItem(
      icon: Icons.do_not_disturb_on_outlined,
      label: 'Block',
      color: Colors.red.shade300,
      onTap: () =>
          confirmBlockUser(context, user.id, user.displayName ?? user.id),
    ),
  ];

  await showMenu(
    context: context,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx,
      position.dy,
    ),
    items: items,
    color: AppColors.deepBackground,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );
}

PopupMenuItem _muteToggleItem(VoiceController vc, String mxid) {
  return PopupMenuItem(
    onTap: () => vc.setUserMutedByMe(mxid, !vc.isUserMutedByMe(mxid)),
    padding: _kMenuItemPadding,
    child: AnimatedBuilder(
      animation: vc,
      builder: (_, _) {
        final muted = vc.isUserMutedByMe(mxid);
        return Row(
          children: [
            Icon(
              muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              size: 16,
              color: _kMenuIconColor,
            ),
            const SizedBox(width: 10),
            Text(
              muted ? 'Unmute for me' : 'Mute for me',
              style: _kMenuTextStyle,
            ),
          ],
        );
      },
    ),
  );
}

PopupMenuItem _volumeSliderItem(
    VoiceController vc, String mxid, BuildContext outerContext) {
  return PopupMenuItem(
    enabled: false,
    padding: _kMenuItemPadding,
    child: AnimatedBuilder(
      animation: vc,
      builder: (context, _) {
        final vol = vc.userVolume(mxid);
        return Row(
          children: [
            const Icon(
              Icons.volume_down_rounded,
              size: 16,
              color: _kMenuIconColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                ),
                child: Slider(
                  value: vol,
                  min: 0.0,
                  max: 1.0,
                  activeColor: const Color(0xFFC62828),
                  inactiveColor: Colors.white24,
                  onChanged: (v) => vc.setUserVolume(mxid, v),
                  onChangeEnd: (_) async {
                    final ok = await vc.commitUserVolumes();
                    if (!ok && outerContext.mounted) {
                      notify(outerContext, 'Could not save volume');
                    }
                  },
                ),
              ),
            ),
            SizedBox(
              width: 36,
              child: Text(
                '${(vol * 100).round()}%',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        );
      },
    ),
  );
}

PopupMenuItem _sectionHeaderItem(String label) {
  return PopupMenuItem(
    enabled: false,
    height: 24,
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
    child: Text(
      label.toUpperCase(),
      style: TextStyle(
        color: Colors.grey.shade500,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
      ),
    ),
  );
}

class _ContextMenuItem extends PopupMenuItem {
  _ContextMenuItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) : super(
          onTap: onTap,
          padding: _kMenuItemPadding,
          child: Row(
            children: [
              Icon(icon, size: 16, color: color ?? _kMenuIconColor),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(color: color ?? Colors.white, fontSize: 13),
              ),
            ],
          ),
        );
}

Future<void> _openOrCreateDM(
  BuildContext context,
  User user,
  RoomController? roomController,
  VoidCallback? onHomeSelected,
) async {
  final client = MatrixService.instance.client;
  final displayName = user.displayName ?? user.id;

  final existingRoomId = client.getDirectChatFromUserId(user.id);
  if (existingRoomId != null) {
    final room = client.getRoomById(existingRoomId);
    if (room != null) {
      onHomeSelected?.call();
      roomController?.selectRoom(room);
      return;
    }
  }

  if (!context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Start Direct Message'),
      content: Text('Create a DM with $displayName?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Create'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  try {
    final roomId = await client.startDirectChat(user.id);
    final room = client.getRoomById(roomId);
    if (room != null) {
      onHomeSelected?.call();
      roomController?.selectRoom(room);
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to create DM: $e')),
      );
    }
  }
}

Future<void> _confirmKick(BuildContext context, Room room, User user) async {
  final name = user.displayName ?? user.id;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Kick User'),
      content: Text('Are you sure you want to kick $name?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Kick'),
        ),
      ],
    ),
  );
  if (confirmed == true && context.mounted) {
    try {
      await room.kick(user.id);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to kick: $e')),
        );
      }
    }
  }
}

Future<void> _confirmBan(BuildContext context, Room room, User user) async {
  final name = user.displayName ?? user.id;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Ban User'),
      content: Text(
          'Are you sure you want to ban $name? They will not be able to rejoin unless unbanned.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Ban'),
        ),
      ],
    ),
  );
  if (confirmed == true && context.mounted) {
    try {
      await room.ban(user.id);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to ban: $e')),
        );
      }
    }
  }
}
