import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import '../screens/space_settings.dart';
import 'server_sidebar/invite_search_dialog.dart';

class RoomContextMenu extends StatelessWidget {
  final Room room;
  final Widget child;

  const RoomContextMenu({
    super.key,
    required this.room,
    required this.child,
  });

  void _show(BuildContext context, Offset? position) {
    final items = _buildItems(context);
    if (position != null) {
      // Desktop: show at cursor position
      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
            position.dx, position.dy, position.dx, position.dy),
        items: items,
        color: AppColors.deepBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      );
    } else {
      // Mobile: bottom sheet
      showModalBottomSheet(
        context: context,
        backgroundColor: AppColors.surfaceDark,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (_) => _BottomSheetMenu(room: room),
      );
    }
  }

  List<PopupMenuEntry> _buildItems(BuildContext context) {
    final isMuted = room.pushRuleState == PushRuleState.dontNotify;
    return [
      _menuItem(
        context,
        icon: Icons.person_add_outlined,
        label: 'Invite User',
        onTap: () => showDialog(
          context: context,
          barrierColor: Colors.black54,
          builder: (_) => InviteSearchDialog(space: room),
        ),
      ),
      _menuItem(
        context,
        icon: isMuted
            ? Icons.notifications_active_outlined
            : Icons.notifications_off_outlined,
        label: isMuted ? 'Unmute Channel' : 'Mute Channel',
        onTap: () => _toggleMute(context, isMuted),
      ),
      _menuItem(
        context,
        icon: Icons.settings_outlined,
        label: 'Room Settings',
        onTap: () => _roomSettings(context),
      ),
      _menuItem(
        context,
        icon: Icons.link,
        label: 'Copy Room ID',
        onTap: () {
          Clipboard.setData(ClipboardData(text: room.id));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Room ID copied')),
          );
        },
      ),
      const PopupMenuDivider(),
      _menuItem(
        context,
        icon: Icons.exit_to_app,
        label: 'Leave Room',
        color: Colors.red.shade400,
        onTap: () => _leaveRoom(context),
      ),
    ];
  }

  PopupMenuItem _menuItem(BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    return PopupMenuItem(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color ?? Colors.white70),
          const SizedBox(width: 10),
          Text(label,
              style: TextStyle(
                  color: color ?? Colors.white,
                  fontSize: 13)),
        ],
      ),
    );
  }

  Future<void> _toggleMute(BuildContext context, bool currentlyMuted) async {
    try {
      await room.setPushRuleState(
        currentlyMuted ? PushRuleState.notify : PushRuleState.dontNotify,
      );
      if (context.mounted) {
        final label = currentlyMuted ? 'Unmuted' : 'Muted';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label ${room.getLocalizedDisplayname()}')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _roomSettings(BuildContext context) {
    SpaceSettingsPage.show(context, room, isSpace: false);
  }

  Future<void> _leaveRoom(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) =>
          AlertDialog(
            title: const Text('Leave Room'),
            content: Text(
                'Are you sure you want to leave ${room
                    .getLocalizedDisplayname()}?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style:
                ElevatedButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Leave'),
              ),
            ],
          ),
    );
    if (confirmed == true && context.mounted) {
      await room.leave();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Right-click on desktop
      onSecondaryTapUp: (details) =>
          _show(context, details.globalPosition),
      // Long press on mobile
      onLongPress: () => _show(context, null),
      child: child,
    );
  }
}

// Mobile bottom sheet version
class _BottomSheetMenu extends StatelessWidget {
  final Room room;

  const _BottomSheetMenu({required this.room});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 16),
            decoration: BoxDecoration(
              color: Colors.grey.shade600,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              room.getLocalizedDisplayname(),
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16),
            ),
          ),
          const SizedBox(height: 8),
          _SheetTile(
            icon: Icons.person_add_outlined,
            label: 'Invite User',
            onTap: () {
              Navigator.pop(context);
              showDialog(
                context: context,
                barrierColor: Colors.black54,
                builder: (_) => InviteSearchDialog(space: room),
              );
            },
          ),
          _SheetTile(
            icon: room.pushRuleState == PushRuleState.dontNotify
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
            label: room.pushRuleState == PushRuleState.dontNotify
                ? 'Unmute Channel'
                : 'Mute Channel',
            onTap: () async {
              final muted = room.pushRuleState == PushRuleState.dontNotify;
              Navigator.pop(context);
              try {
                await room.setPushRuleState(
                  muted ? PushRuleState.notify : PushRuleState.dontNotify,
                );
              } catch (e) {
                debugPrint('Failed to toggle mute: $e');
              }
            },
          ),
          _SheetTile(
            icon: Icons.settings_outlined,
            label: 'Room Settings',
            onTap: () {
              Navigator.pop(context);
              SpaceSettingsPage.show(context, room, isSpace: false);
            },
          ),
          _SheetTile(
            icon: Icons.link,
            label: 'Copy Room ID',
            onTap: () {
              Clipboard.setData(ClipboardData(text: room.id));
              Navigator.pop(context);
            },
          ),
          _SheetTile(
            icon: Icons.exit_to_app,
            label: 'Leave Room',
            color: Colors.red.shade400,
            onTap: () async {
              Navigator.pop(context);
              try {
                await room.leave();
              } catch (e) {
                debugPrint('Failed to leave room: $e');
              }
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _SheetTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _SheetTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: color ?? Colors.white70, size: 20),
      title: Text(label,
          style: TextStyle(color: color ?? Colors.white, fontSize: 14)),
      onTap: onTap,
    );
  }
}