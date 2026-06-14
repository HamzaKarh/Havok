import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../services/matrix_service.dart';
import '../../utils/avatar.dart';
import 'helpers.dart';

class MembersSection extends StatefulWidget {
  final Room space;
  final String entityLabel;

  const MembersSection({
    super.key,
    required this.space,
    this.entityLabel = 'Space',
  });

  @override
  State<MembersSection> createState() => _MembersSectionState();
}

class _MembersSectionState extends State<MembersSection> {
  List<User> _members = [];
  bool _loading = true;
  String _searchQuery = '';
  Map<String, dynamic> _powerLevels = {};

  @override
  void initState() {
    super.initState();
    _loadMembers();
  }

  Future<void> _loadMembers() async {
    setState(() => _loading = true);
    Map<String, dynamic> powerLevels = {};
    await Future.wait([
      widget.space.requestParticipants([Membership.join]),
      fetchPowerLevels(widget.space)
          .then((r) { powerLevels = Map<String, dynamic>.from(r); })
          .catchError((_) {}),
    ]);
    if (mounted) {
      setState(() {
        _members = widget.space.getParticipants([Membership.join]);
        _powerLevels = powerLevels;
        _loading = false;
      });
    }
  }

  List<User> get _filtered {
    if (_searchQuery.isEmpty) return _members;
    final q = _searchQuery.toLowerCase();
    return _members.where((u) {
      final name = (u.displayName ?? u.id).toLowerCase();
      return name.contains(q) || u.id.toLowerCase().contains(q);
    }).toList();
  }

  bool _canEditPower() => canEditRoomState(widget.space);

  int _getPowerLevel(String userId) {
    final users = _powerLevels['users'];
    if (users is Map && users.containsKey(userId)) {
      return (users[userId] as num?)?.toInt() ?? 0;
    }
    return (_powerLevels['users_default'] as num?)?.toInt() ?? 0;
  }

  List<String> _permissionTags(int power) {
    final tags = <String>[];
    if (power >= 100) tags.add('Admin');
    final ban = (_powerLevels['ban'] as num?)?.toInt() ?? 50;
    final kick = (_powerLevels['kick'] as num?)?.toInt() ?? 50;
    final invite = (_powerLevels['invite'] as num?)?.toInt() ?? 0;
    final redact = (_powerLevels['redact'] as num?)?.toInt() ?? 50;
    final stateDefault =
        (_powerLevels['state_default'] as num?)?.toInt() ?? 50;
    final eventsDefault =
        (_powerLevels['events_default'] as num?)?.toInt() ?? 0;

    if (power >= eventsDefault) tags.add('Send messages');
    if (power >= invite) tags.add('Invite');
    if (power >= redact) tags.add('Delete messages');
    if (power >= kick) tags.add('Kick');
    if (power >= ban) tags.add('Ban');
    if (power >= stateDefault) tags.add('Settings');
    final events = _powerLevels['events'];
    final spaceChild = events is Map && events.containsKey('m.space.child')
        ? (events['m.space.child'] as num?)?.toInt() ?? stateDefault
        : stateDefault;
    if (power >= spaceChild) tags.add('Create channels');
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    final myPower = _getPowerLevel(MatrixService.instance.client.userID!);
    final canEditPower = _canEditPower();
    final totalJoined =
        _members.where((u) => u.membership == Membership.join).length;
    final filtered = _filtered
      ..sort((a, b) {
        final pa = _getPowerLevel(a.id);
        final pb = _getPowerLevel(b.id);
        return pb.compareTo(pa);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Members',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 12),
            if (!_loading)
              Text(
                '$totalJoined total',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 14),
              ),
          ],
        ),
        const SizedBox(height: 16),

        TextField(
          style: const TextStyle(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Search members...',
            hintStyle: TextStyle(color: Colors.grey.shade600),
            prefixIcon: Icon(
              Icons.search,
              color: Colors.grey.shade600,
              size: 20,
            ),
            filled: true,
            fillColor: AppColors.inputField,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
          ),
          onChanged: (v) => setState(() => _searchQuery = v),
        ),
        const SizedBox(height: 16),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              const Expanded(
                flex: 3,
                child: Text(
                  'NAME',
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(
                width: 80,
                child: Text(
                  'POWER',
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 4,
                child: Text(
                  'PERMISSIONS',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(color: Colors.white12, height: 1),

        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : filtered.isEmpty
                  ? Center(
                      child: Text(
                        _searchQuery.isNotEmpty
                            ? 'No members matching "$_searchQuery"'
                            : 'No members',
                        style: TextStyle(color: Colors.grey.shade500),
                      ),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final member = filtered[i];
                        final power = _getPowerLevel(member.id);
                        final users = _powerLevels['users'];
                        final isDefault =
                            !(users is Map && users.containsKey(member.id));
                        return _MemberTableRow(
                          user: member,
                          power: power,
                          myPower: myPower,
                          canEditPower: canEditPower,
                          isDefaultPower: isDefault,
                          permissionTags: _permissionTags(power),
                          onKick: () => _kickMember(filtered[i]),
                          onBan: () => _banMember(filtered[i]),
                          onChangePower: () =>
                              _changePowerLevel(filtered[i]),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Future<void> _changePowerLevel(User user) async {
    final currentPower = _getPowerLevel(user.id);
    final controller = TextEditingController(text: '$currentPower');
    final newLevel = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Change Power Level'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(user.displayName ?? user.id),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Power level'),
              onSubmitted: (v) {
                final val = int.tryParse(v);
                if (val != null) Navigator.pop(context, val);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final val = int.tryParse(controller.text.trim());
              if (val != null) Navigator.pop(context, val);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newLevel == null || newLevel == currentPower || !mounted) return;
    try {
      final content = Map<String, Object?>.from(_powerLevels);
      final users = content['users'] is Map
          ? Map<String, Object?>.from(content['users'] as Map)
          : <String, Object?>{};
      users[user.id] = newLevel;
      content['users'] = users;
      await widget.space.client.setRoomStateWithKey(
        widget.space.id,
        EventTypes.RoomPowerLevels,
        '',
        content,
      );
      if (mounted) {
        setState(() {
          _powerLevels = Map<String, dynamic>.from(content);
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _kickMember(User user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Remove Member'),
        content:
            Text('Remove ${user.displayName ?? user.id} from this ${widget.entityLabel.toLowerCase()}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.space.kick(user.id);
      setState(() {
        _members.removeWhere((u) => u.id == user.id);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _banMember(User user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Ban Member'),
        content: Text(
          'Ban ${user.displayName ?? user.id} from this ${widget.entityLabel.toLowerCase()}? They will not be able to rejoin.',
        ),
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
    if (confirmed != true || !mounted) return;
    try {
      await widget.space.ban(user.id);
      _loadMembers();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Member table row
// ---------------------------------------------------------------------------

class _MemberTableRow extends StatefulWidget {
  final User user;
  final int power;
  final int myPower;
  final bool canEditPower;
  final bool isDefaultPower;
  final List<String> permissionTags;
  final VoidCallback onKick;
  final VoidCallback onBan;
  final VoidCallback onChangePower;

  const _MemberTableRow({
    required this.user,
    required this.power,
    required this.myPower,
    required this.canEditPower,
    this.isDefaultPower = false,
    required this.permissionTags,
    required this.onKick,
    required this.onBan,
    required this.onChangePower,
  });

  @override
  State<_MemberTableRow> createState() => _MemberTableRowState();
}

class _MemberTableRowState extends State<_MemberTableRow> {
  bool _hovering = false;
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _resolveAvatar();
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
      widget.user.avatarUrl,
      MatrixService.instance.client,
    );
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayName = widget.user.displayName ?? widget.user.id;
    final letter = displayName.isNotEmpty ? displayName[0].toUpperCase() : '?';
    final power = widget.power;
    final powerLabel = widget.isDefaultPower ? 'Default($power)' : '$power';
    final isMe = widget.user.id == MatrixService.instance.client.userID;
    final myPower = widget.myPower;
    final canManage = widget.canEditPower && myPower > power && !isMe;

    final powerColor = power >= 100
        ? Colors.amber.shade400
        : power >= 50
            ? Colors.blue.shade300
            : Colors.grey.shade400;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _hovering ? AppColors.hoverBackground : Colors.transparent,
          border: Border(
            bottom: BorderSide(color: Colors.white.withValues(alpha: 0.04)),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.accent,
                    backgroundImage: _avatarImage,
                    child: _avatarImage == null
                        ? Text(
                            letter,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName + (isMe ? ' (you)' : ''),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          widget.user.id,
                          style: TextStyle(
                            color: Colors.grey.shade600,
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

            SizedBox(
              width: 80,
              child: canManage
                  ? Tooltip(
                      message: 'Change power level',
                      child: InkWell(
                        onTap: widget.onChangePower,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            powerLabel,
                            style: TextStyle(
                              color: powerColor,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              decorationStyle: TextDecorationStyle.dotted,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    )
                  : Text(
                      powerLabel,
                      style: TextStyle(
                        color: powerColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.center,
                    ),
            ),
            const SizedBox(width: 16),

            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: widget.permissionTags.map((tag) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  if (_hovering && canManage) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Remove',
                      child: InkWell(
                        onTap: widget.onKick,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.person_remove_outlined,
                            size: 14,
                            color: Colors.orange.shade300,
                          ),
                        ),
                      ),
                    ),
                    Tooltip(
                      message: 'Ban',
                      child: InkWell(
                        onTap: widget.onBan,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.block,
                            size: 14,
                            color: Colors.red.shade300,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
