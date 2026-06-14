import 'dart:async';
import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../screens/space_settings.dart';
import '../../services/matrix_service.dart';
import '../../utils/avatar.dart';
import 'invite_search_dialog.dart';

class SpaceButton extends StatefulWidget {
  final bool isSelected;
  final VoidCallback onTap;
  final Widget child;
  final String tooltip;
  final Color? accentColor;
  final int badgeCount;
  final Room? space;
  final VoidCallback? onLeave;
  /// Overrides the resting-state circle colour. Used by the Home tile to
  /// show the app icon on a white background instead of the default card
  /// colour.
  final Color? backgroundColor;

  const SpaceButton({
    super.key,
    required this.isSelected,
    required this.onTap,
    required this.child,
    required this.tooltip,
    this.accentColor,
    this.badgeCount = 0,
    this.space,
    this.onLeave,
    this.backgroundColor,
  });

  @override
  State<SpaceButton> createState() => _SpaceButtonState();
}

class _SpaceButtonState extends State<SpaceButton> {
  bool _hovering = false;
  static Timer? _unmuteTimer;
  final _menuController = MenuController();
  NetworkImage? _avatarImage;

  static const _muteDurations = [
    ('15 Minutes', Duration(minutes: 15)),
    ('1 Hour', Duration(hours: 1)),
    ('3 Hours', Duration(hours: 3)),
    ('8 Hours', Duration(hours: 8)),
    ('24 Hours', Duration(hours: 24)),
    ('Until I turn it back on', Duration(days: 36500)),
  ];

  static const _menuStyle = MenuStyle(
    backgroundColor: WidgetStatePropertyAll(AppColors.deepBackground),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
    ),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
  );

  static final _itemStyle = ButtonStyle(
    foregroundColor: const WidgetStatePropertyAll(Colors.white),
    overlayColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.1)),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    ),
  );

  List<Widget> _buildMenuChildren(BuildContext context, Room space) {
    final isMuted = _isSpaceMuted(space);
    return [
      MenuItemButton(
        style: _itemStyle,
        onPressed: () => _invitePeople(context, space),
        leadingIcon:
            const Icon(Icons.person_add_outlined, size: 16, color: Colors.white70),
        child: const Text('Invite People', style: TextStyle(fontSize: 13)),
      ),
      if (isMuted)
        MenuItemButton(
          style: _itemStyle,
          onPressed: () => _setSpaceMute(context, space, null),
          leadingIcon: const Icon(Icons.notifications_active_outlined,
              size: 16, color: Colors.white70),
          child: const Text('Unmute Space', style: TextStyle(fontSize: 13)),
        )
      else
        SubmenuButton(
          style: _itemStyle,
          menuStyle: _menuStyle,
          leadingIcon: const Icon(Icons.notifications_off_outlined,
              size: 16, color: Colors.white70),
          menuChildren: _muteDurations
              .map((opt) => MenuItemButton(
                    style: _itemStyle,
                    leadingIcon:
                        const Icon(Icons.schedule, size: 16, color: Colors.white70),
                    onPressed: () => _setSpaceMute(context, space, opt.$2),
                    child: Text(opt.$1, style: const TextStyle(fontSize: 13)),
                  ))
              .toList(),
          child: const Text('Mute Space', style: TextStyle(fontSize: 13)),
        ),
      MenuItemButton(
        style: _itemStyle,
        onPressed: () => _spaceSettings(context, space),
        leadingIcon:
            const Icon(Icons.settings_outlined, size: 16, color: Colors.white70),
        child: const Text('Space Settings', style: TextStyle(fontSize: 13)),
      ),
      const Divider(color: Colors.white12, height: 8),
      MenuItemButton(
        style: _itemStyle.copyWith(
          foregroundColor: WidgetStatePropertyAll(Colors.red.shade300),
        ),
        onPressed: () => _leaveSpace(context, space),
        leadingIcon:
            Icon(Icons.logout, size: 16, color: Colors.red.shade300),
        child: const Text('Leave Space', style: TextStyle(fontSize: 13)),
      ),
    ];
  }

  bool _isSpaceMuted(Room space) {
    final client = space.client;
    for (final child in space.spaceChildren) {
      final roomId = child.roomId;
      if (roomId == null) continue;
      final room = client.getRoomById(roomId);
      if (room == null) continue;
      if (room.pushRuleState == PushRuleState.dontNotify) return true;
    }
    return false;
  }

  Future<void> _setSpaceMute(
      BuildContext ctx, Room space, Duration? duration) async {
    final mute = duration != null;
    final newState =
        mute ? PushRuleState.dontNotify : PushRuleState.notify;
    try {
      for (final child in space.spaceChildren) {
        final roomId = child.roomId;
        if (roomId == null) continue;
        final room = space.client.getRoomById(roomId);
        if (room == null) continue;
        await room.setPushRuleState(newState);
      }
      if (mute && duration != const Duration(days: 36500)) {
        _unmuteTimer?.cancel();
        _unmuteTimer = Timer(duration, () {
          _setSpaceMute(ctx, space, null);
        });
      }
      if (ctx.mounted) {
        final label = mute ? 'Muted' : 'Unmuted';
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(content: Text('$label ${space.getLocalizedDisplayname()}')),
        );
      }
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
              content: Text('Failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _invitePeople(BuildContext ctx, Room space) {
    showDialog(
      context: ctx,
      barrierColor: Colors.black54,
      builder: (_) => InviteSearchDialog(space: space),
    );
  }

  void _spaceSettings(BuildContext ctx, Room space) {
    SpaceSettingsPage.show(ctx, space);
  }

  Future<void> _leaveSpace(BuildContext ctx, Room space) async {
    final name = space.getLocalizedDisplayname();
    final confirmed = await showDialog<bool>(
      context: ctx,
      builder: (_) => AlertDialog(
        title: Text('Leave "$name"'),
        content: const Text(
          'Are you sure you want to leave this space? You will lose access to all channels within it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Leave Space'),
          ),
        ],
      ),
    );
    if (confirmed != true || !ctx.mounted) return;
    try {
      await space.leave();
      widget.onLeave?.call();
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
            content: Text('Failed to leave space: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _loadSpaceState();
    _resolveAvatar();
  }

  @override
  void didUpdateWidget(covariant SpaceButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.space?.avatar != widget.space?.avatar) {
      _resolveAvatar();
    }
  }

  Future<void> _loadSpaceState() async {
    final space = widget.space;
    if (space != null && space.partial) {
      await space.postLoad();
      if (mounted) setState(() {});
    }
  }

  Future<void> _resolveAvatar() async {
    final space = widget.space;
    if (space == null || space.avatar == null) {
      if (_avatarImage != null && mounted) {
        setState(() => _avatarImage = null);
      }
      return;
    }
    final image = await resolveAvatarImage(
      space.avatar,
      MatrixService.instance.client,
      size: 96,
    );
    if (mounted) setState(() => _avatarImage = image);
  }

  @override
  Widget build(BuildContext context) {
    final space = widget.space;
    final accent = widget.accentColor ?? AppColors.accent;
    final active = widget.isSelected || _hovering;

    Widget buttonContent = Tooltip(
      message: widget.tooltip,
      preferBelow: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: GestureDetector(
            onTap: widget.onTap,
            onSecondaryTapUp: space != null
                ? (_) => _menuController.open()
                : null,
            onLongPress: space != null
                ? () => _menuController.open()
                : null,
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                // Selected indicator pill
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  left: -4,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 4,
                    height: widget.isSelected
                        ? 40
                        : _hovering
                        ? 20
                        : 0,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(4),
                      ),
                    ),
                  ),
                ),

                // The button itself — perfectly circular
                Center(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        width: 48,
                        height: 48,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          // backgroundColor (set by the Home tile) wins in
                          // every state so the logo stays readable on hover
                          // and selection; the left-edge pill already
                          // indicates selected.
                          color: widget.backgroundColor ??
                              (active ? accent : AppColors.cardBackground),
                          // Perfectly round when inactive, squircle when active
                          borderRadius: BorderRadius.circular(active ? 16 : 24),
                          image: _avatarImage != null
                              ? DecorationImage(
                                  image: _avatarImage!,
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: _avatarImage == null
                            ? Center(child: widget.child)
                            : null,
                      ),
                      if (space != null && space.joinRules == JoinRules.public)
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            padding: const EdgeInsets.all(1),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.public,
                              size: 14,
                              color: Colors.grey.shade400,
                            ),
                          ),
                        ),
                      if (widget.badgeCount > 0)
                        Positioned(
                          right: -4,
                          bottom: -4,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.background, width: 2),
                            ),
                            child: Text(
                              '${widget.badgeCount}',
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
              ],
            ),
          ),
        ),
      ),
    );

    if (space != null) {
      buttonContent = MenuAnchor(
        controller: _menuController,
        alignmentOffset: const Offset(4, 0),
        style: _menuStyle,
        menuChildren: _buildMenuChildren(context, space),
        child: buttonContent,
      );
    }

    return buttonContent;
  }
}
