import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';
import '../controllers/room_controller.dart';
import '../main.dart';
import '../utils/avatar.dart';
import '../utils/banner.dart';
import '../utils/favorite_contacts.dart';
import '../utils/member_label.dart';
import 'common/clickable.dart';
import '../services/matrix_service.dart';
import 'user_context_menu.dart';

Color presenceColor(CachedPresence? presence) {
  switch (presence?.presence) {
    case PresenceType.online:
      return Colors.green;
    case PresenceType.unavailable:
      return Colors.orange;
    default:
      return Colors.grey.shade600;
  }
}

String presenceLabel(CachedPresence? presence) {
  switch (presence?.presence) {
    case PresenceType.online:
      return 'Online';
    case PresenceType.unavailable:
      return 'Away';
    default:
      return 'Offline';
  }
}

Future<void> confirmBlockUser(
    BuildContext context, String userId, String displayName) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Block User'),
      content: Text(
          'Are you sure you want to block $displayName? You will no longer see their messages.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Block'),
        ),
      ],
    ),
  );
  if (confirmed == true && context.mounted) {
    try {
      await MatrixService.instance.client.ignoreUser(userId);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Blocked $displayName')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to block: $e')),
        );
      }
    }
  }
}

class MemberSidebar extends StatefulWidget {
  final Room? room;
  final RoomController? roomController;
  final VoidCallback? onHomeSelected;

  const MemberSidebar({
    super.key,
    required this.room,
    this.roomController,
    this.onHomeSelected,
  });

  @override
  State<MemberSidebar> createState() => _MemberSidebarState();
}

class _MemberSidebarState extends State<MemberSidebar> {
  List<User> _members = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadMembers();
  }

  @override
  void didUpdateWidget(MemberSidebar old) {
    super.didUpdateWidget(old);
    if (old.room?.id != widget.room?.id) _loadMembers();
  }

  Future<void> _loadMembers() async {
    if (widget.room == null) {
      setState(() {
        _members = [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    await widget.room!.requestParticipants([Membership.join]);
    if (mounted) {
      setState(() {
        _members = widget.room!.getParticipants([Membership.join]);
        _loading = false;
      });
    }
  }

  Map<String, List<User>> _groupMembers() {
    final admins = <User>[];
    final mods = <User>[];
    final members = <User>[];

    for (final user in _members) {
      final power = widget.room!.getPowerLevelByUserId(user.id);
      if (power >= 100) {
        admins.add(user);
      } else if (power >= 50) {
        mods.add(user);
      } else {
        members.add(user);
      }
    }

    return {
      if (admins.isNotEmpty) 'Admin — ${admins.length}': admins,
      if (mods.isNotEmpty) 'Moderator — ${mods.length}': mods,
      if (members.isNotEmpty) 'Members — ${members.length}': members,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (widget.room == null) {
      return Container(width: 240, color: AppColors.sidebar);
    }

    return Container(
      width: 240,
      color: AppColors.sidebar,
      child: Column(
        children: [
          // Header
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: const BoxDecoration(
              boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
            ),
            child: Row(
              children: [
                const Text(
                  'Members',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontSize: 15,
                  ),
                ),
                const Spacer(),
                Clickable(
                  borderRadius: BorderRadius.circular(4),
                  onTap: _loadMembers,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Tooltip(
                      message: 'Refresh',
                      child: Icon(
                        Icons.refresh_rounded,
                        color: Colors.white54,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Member list
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _members.isEmpty
                ? Center(
                    child: Text(
                      'No members',
                      style: TextStyle(color: Colors.grey.shade500),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(top: 8, bottom: 8),
                    children: [
                      for (final entry in _groupMembers().entries) ...[
                        _SectionHeader(title: entry.key),
                        for (final user in entry.value)
                          _MemberTile(
                            user: user,
                            room: widget.room!,
                            roomController: widget.roomController,
                            onHomeSelected: widget.onHomeSelected,
                          ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: Colors.grey.shade500,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _MemberTile extends StatefulWidget {
  final User user;
  final Room room;
  final RoomController? roomController;
  final VoidCallback? onHomeSelected;

  const _MemberTile({
    required this.user,
    required this.room,
    this.roomController,
    this.onHomeSelected,
  });

  @override
  State<_MemberTile> createState() => _MemberTileState();
}

class _MemberTileState extends State<_MemberTile> {
  bool _hovering = false;
  CachedPresence? _presence;
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _loadPresence();
    _resolveAvatar();
  }

  Future<void> _loadPresence() async {
    try {
      final presence = await widget.user.fetchCurrentPresence();
      if (mounted) setState(() => _presence = presence as CachedPresence?);
    } catch (_) {
      // presence disabled on server, ignore
    }
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
        widget.user.avatarUrl, MatrixService.instance.client);
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  void _showContextMenu(BuildContext context, Offset position) {
    showUserContextMenu(
      context: context,
      position: position,
      room: widget.room,
      user: widget.user,
      roomController: widget.roomController,
      onHomeSelected: widget.onHomeSelected,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMe = widget.user.id == MatrixService.instance.client.userID;
    final displayName = widget.user.displayName ?? widget.user.id;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: () => _showUserPopup(context),
        onSecondaryTapUp: (details) =>
            _showContextMenu(context, details.globalPosition),
        onLongPress: () => _showUserPopup(context),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: _hovering ? AppColors.hoverBackground : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: const Color(0xFF7F1D1D),
                    backgroundImage: _avatarImage,
                    child: _avatarImage == null
                        ? Text(
                            displayName[0].toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : null,
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: presenceColor(_presence),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.sidebar, width: 2),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(width: 10),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatMemberLabel(displayName, isLocal: isMe),
                      style: TextStyle(
                        color: _hovering ? Colors.white : Colors.grey.shade300,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (_presence?.statusMsg != null)
                      Text(
                        _presence!.statusMsg!,
                        style: TextStyle(
                          color: Colors.grey.shade500,
                          fontSize: 11,
                        ),
                        overflow: TextOverflow.ellipsis,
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

  void _showUserPopup(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => _UserPopup(
        user: widget.user,
        room: widget.room,
        roomController: widget.roomController,
        onHomeSelected: widget.onHomeSelected,
      ),
    );
  }
}

class _UserPopup extends StatefulWidget {
  final User user;
  final Room room;
  final RoomController? roomController;
  final VoidCallback? onHomeSelected;

  const _UserPopup({
    required this.user,
    required this.room,
    this.roomController,
    this.onHomeSelected,
  });

  @override
  State<_UserPopup> createState() => _UserPopupState();
}

class _UserPopupState extends State<_UserPopup> {
  NetworkImage? _avatarImage;
  NetworkImage? _bannerImage;
  CachedPresence? _presence;

  @override
  void initState() {
    super.initState();
    _resolveAvatar();
    _loadPresence();
    _loadBanner();
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
        widget.user.avatarUrl, MatrixService.instance.client, size: 128);
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  Future<void> _loadBanner() async {
    final client = MatrixService.instance.client;
    // Only the current user's banner is available via account data
    if (widget.user.id == client.userID) {
      final mxc = readOwnBannerMxc(client);
      if (mxc != null) {
        final img = await resolveBannerImage(mxc, client);
        if (mounted && img != null) {
          setState(() => _bannerImage = img);
        }
      }
    }
  }

  Future<void> _loadPresence() async {
    try {
      final presence = await widget.user.fetchCurrentPresence();
      if (mounted) setState(() => _presence = presence as CachedPresence?);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final room = widget.room;
    final displayName = (user.displayName?.isNotEmpty == true)
        ? user.displayName!
        : user.id;
    final initial =
        displayName.isNotEmpty ? displayName[0].toUpperCase() : '?';
    final client = MatrixService.instance.client;
    final isMe = user.id == client.userID;
    final isFav = !isMe && isFavoriteContact(client, user.id);
    final power = room.getPowerLevelByUserId(user.id);
    final role = power >= 100
        ? 'Admin'
        : power >= 50
            ? 'Moderator'
            : 'Member';

    final myPower = room.ownPowerLevel;
    final plEvent = room.getState(EventTypes.RoomPowerLevels);
    final kickLevel = (plEvent?.content['kick'] as num?)?.toInt() ?? 50;
    final banLevel = (plEvent?.content['ban'] as num?)?.toInt() ?? 50;
    final canKick = !isMe && myPower >= kickLevel && myPower > power;
    final canBan = !isMe && myPower >= banLevel && myPower > power;

    final roleColor = power >= 100
        ? Colors.amber
        : power >= 50
            ? Colors.blue.shade300
            : Colors.grey.shade400;

    return Dialog(
      backgroundColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 340,
        decoration: BoxDecoration(
          color: AppColors.surfaceDark,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 80,
                  decoration: BoxDecoration(
                    gradient: _bannerImage == null
                        ? LinearGradient(
                            colors: bannerColorsForUser(user.id),
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    image: _bannerImage != null
                        ? DecorationImage(
                            image: _bannerImage!,
                            fit: BoxFit.cover,
                          )
                        : null,
                    borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(16)),
                  ),
                ),
                Positioned(
                  left: 20,
                  top: 40,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: AppColors.surfaceDark, width: 5),
                    ),
                    child: Stack(
                      children: [
                        CircleAvatar(
                          radius: 38,
                          backgroundColor: const Color(0xFF7F1D1D),
                          backgroundImage: _avatarImage,
                          child: _avatarImage == null
                              ? Text(
                                  initial,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 28,
                                  ),
                                )
                              : null,
                        ),
                        // Presence dot
                        Positioned(
                          right: 2,
                          bottom: 2,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: presenceColor(_presence),
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: AppColors.surfaceDark, width: 3),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 44),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    user.id,
                    style: TextStyle(
                      color: Colors.grey.shade400,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: roleColor.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: roleColor.withAlpha(60)),
                        ),
                        child: Text(
                          role,
                          style: TextStyle(
                            color: roleColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: presenceColor(_presence),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        presenceLabel(_presence),
                        style: TextStyle(
                          color: Colors.grey.shade500,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  if (_presence?.statusMsg != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _presence!.statusMsg!,
                        style: TextStyle(
                          color: Colors.grey.shade300,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 12),

            const Divider(color: Colors.white10, height: 1),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(
                children: [
                  if (!isMe) ...[
                    _popupAction(
                      icon: Icons.message_outlined,
                      label: 'Send Message',
                      onTap: () {
                        Navigator.pop(context);
                        _openOrCreateDM(context);
                      },
                    ),
                    _popupAction(
                      icon: isFav ? Icons.person_remove_alt_1_outlined : Icons.person_add_alt_1_outlined,
                      label:
                          isFav ? 'Remove from Contacts' : 'Add to Contacts',
                      onTap: () {
                        Navigator.pop(context);
                        toggleFavoriteContact(client, user.id);
                      },
                    ),
                  ],
                  _popupAction(
                    icon: Icons.copy,
                    label: 'Copy User ID',
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: user.id));
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('User ID copied')),
                      );
                    },
                  ),
                  if (canKick || canBan) ...[
                    const Divider(color: Colors.white10, height: 1),
                    if (canKick)
                      _popupAction(
                        icon: Icons.person_remove_outlined,
                        label: 'Kick',
                        color: Colors.orange.shade400,
                        onTap: () {
                          Navigator.pop(context);
                          _confirmKick(context);
                        },
                      ),
                    if (canBan)
                      _popupAction(
                        icon: Icons.block,
                        label: 'Ban',
                        color: Colors.red.shade400,
                        onTap: () {
                          Navigator.pop(context);
                          _confirmBan(context);
                        },
                      ),
                  ],
                  if (!isMe) ...[
                    const Divider(color: Colors.white10, height: 1),
                    _popupAction(
                      icon: Icons.do_not_disturb_on_outlined,
                      label: 'Block',
                      color: Colors.red.shade300,
                      onTap: () {
                        Navigator.pop(context);
                        confirmBlockUser(
                            context, user.id, user.displayName ?? user.id);
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _popupAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        hoverColor: AppColors.hoverBackground,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color ?? Colors.white70),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                    color: color ?? Colors.white, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openOrCreateDM(BuildContext context) async {
    final client = MatrixService.instance.client;
    final userId = widget.user.id;
    final displayName = widget.user.displayName ?? userId;

    final existingRoomId = client.getDirectChatFromUserId(userId);
    if (existingRoomId != null) {
      final dmRoom = client.getRoomById(existingRoomId);
      if (dmRoom != null) {
        widget.onHomeSelected?.call();
        widget.roomController?.selectRoom(dmRoom);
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
      final roomId = await client.startDirectChat(userId);
      final dmRoom = client.getRoomById(roomId);
      if (dmRoom != null) {
        widget.onHomeSelected?.call();
        widget.roomController?.selectRoom(dmRoom);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create DM: $e')),
        );
      }
    }
  }

  Future<void> _confirmKick(BuildContext context) async {
    final name = widget.user.displayName ?? widget.user.id;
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
        await widget.room.kick(widget.user.id);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to kick: $e')),
          );
        }
      }
    }
  }

  Future<void> _confirmBan(BuildContext context) async {
    final name = widget.user.displayName ?? widget.user.id;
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
        await widget.room.ban(widget.user.id);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to ban: $e')),
          );
        }
      }
    }
  }
}
