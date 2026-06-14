import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../services/matrix_service.dart';
import '../../utils/avatar.dart';

class BansSection extends StatefulWidget {
  final Room space;
  final String entityLabel;

  const BansSection({
    super.key,
    required this.space,
    this.entityLabel = 'Space',
  });

  @override
  State<BansSection> createState() => _BansSectionState();
}

class _BansSectionState extends State<BansSection> {
  List<User> _banned = [];
  bool _loading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadBanned();
  }

  Future<void> _loadBanned() async {
    setState(() => _loading = true);
    await widget.space.requestParticipants([Membership.ban]);
    if (mounted) {
      setState(() {
        _banned = widget.space.getParticipants([Membership.ban]);
        _loading = false;
      });
    }
  }

  List<User> get _filtered {
    if (_searchQuery.isEmpty) return _banned;
    final q = _searchQuery.toLowerCase();
    return _banned.where((u) {
      final name = (u.displayName ?? u.id).toLowerCase();
      return name.contains(q) || u.id.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _unban(User user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Unban User'),
        content: Text(
          'Unban ${user.displayName ?? user.id}? They will be able to rejoin the ${widget.entityLabel.toLowerCase()}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unban'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.space.unban(user.id);
      _loadBanned();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unbanned ${user.displayName ?? user.id}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Bans',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 12),
            if (!_loading)
              Text(
                '${_banned.length} banned',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 14),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: 480,
          child: TextField(
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Search banned users...',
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
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _banned.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 48,
                            color: Colors.grey.shade600,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No banned users',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Text(
                            'No banned users matching "$_searchQuery"',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                        )
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) => _BannedUserRow(
                            user: filtered[i],
                            onUnban: () => _unban(filtered[i]),
                          ),
                        ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Banned user row
// ---------------------------------------------------------------------------

class _BannedUserRow extends StatefulWidget {
  final User user;
  final VoidCallback onUnban;

  const _BannedUserRow({
    required this.user,
    required this.onUnban,
  });

  @override
  State<_BannedUserRow> createState() => _BannedUserRowState();
}

class _BannedUserRowState extends State<_BannedUserRow> {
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

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: _hovering ? AppColors.hoverBackground : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.accent,
              backgroundImage: _avatarImage,
              child: _avatarImage == null
                  ? Text(
                      letter,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    widget.user.id,
                    style:
                        TextStyle(color: Colors.grey.shade500, fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Banned',
                style: TextStyle(
                  color: Colors.red.shade300,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Unban',
              child: InkWell(
                onTap: widget.onUnban,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.undo,
                    size: 16,
                    color: Colors.green.shade300,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
