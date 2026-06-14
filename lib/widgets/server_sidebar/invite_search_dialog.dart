import 'dart:async';
import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../utils/avatar.dart';

class InviteSearchDialog extends StatefulWidget {
  final Room space;

  const InviteSearchDialog({super.key, required this.space});

  @override
  State<InviteSearchDialog> createState() => _InviteSearchDialogState();
}

class _InviteSearchDialogState extends State<InviteSearchDialog> {
  final _textController = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  String? _error;
  List<Profile> _results = [];
  List<Profile>? _cachedLocalProfiles;
  final _invitedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _textController.removeListener(_onQueryChanged);
    _textController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onQueryChanged() {
    final query = _textController.text.trim();
    _debounce?.cancel();

    if (query.isEmpty) {
      setState(() {
        _results = [];
        _loading = false;
        _error = null;
      });
      return;
    }

    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _search(query);
    });
  }

  Future<void> _search(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = widget.space.client;
      final lowerQuery = query.toLowerCase();
      final seenIds = <String>{};
      final allResults = <Profile>[];

      // Direct profile lookup for full Matrix IDs
      if (query.startsWith('@') && query.contains(':')) {
        try {
          final profile = await client.getUserProfile(query);
          if (!mounted) return;
          seenIds.add(query);
          allResults.add(Profile(
            userId: query,
            displayName: profile.displayname,
            avatarUrl: profile.avatarUrl,
          ));
        } catch (_) {}
      }

      if (!mounted) return;

      // Build local profile cache once
      _cachedLocalProfiles ??= () {
        final seen = <String>{};
        final profiles = <Profile>[];
        for (final room in client.rooms) {
          for (final user in room.getParticipants()) {
            if (seen.add(user.id)) {
              profiles.add(Profile(
                userId: user.id,
                displayName: user.displayName,
                avatarUrl: user.avatarUrl,
              ));
            }
          }
        }
        return profiles;
      }();

      // Filter cached local profiles
      for (final p in _cachedLocalProfiles!) {
        if (seenIds.contains(p.userId)) continue;
        final name = (p.displayName ?? '').toLowerCase();
        final id = p.userId.toLowerCase();
        if (name.contains(lowerQuery) || id.contains(lowerQuery)) {
          seenIds.add(p.userId);
          allResults.add(p);
        }
      }

      // Server user directory search
      try {
        final response =
            await client.searchUserDirectory(query, limit: 20);
        if (!mounted) return;
        for (final p in response.results) {
          if (!seenIds.contains(p.userId)) {
            seenIds.add(p.userId);
            allResults.add(p);
          }
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _results = allResults;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _invite(String userId) async {
    try {
      // If inviting to a room within a space, also invite to the parent space
      // first (server may reject the room invite otherwise). Skip if the user
      // is already a space member or has a pending invite.
      if (!widget.space.isSpace) {
        // Check raw states map for m.space.parent — the SDK's
        // spaceParents getter filters by via.isNotEmpty which drops
        // entries with an empty via list (common for invited rooms).
        final parentStates = widget.space.states[EventTypes.SpaceParent];
        if (parentStates != null) {
          for (final spaceId in parentStates.keys) {
            final space = widget.space.client.getRoomById(spaceId);
            if (space == null || !space.isSpace) continue;

            final members = space.getParticipants([
              Membership.join,
              Membership.invite,
            ]);
            final alreadyIn = members.any((m) => m.id == userId);
            if (!alreadyIn) {
              try {
                await space.invite(userId);
              } catch (_) {
                // Inviter may lack space invite permission — continue anyway.
              }
            }
            break; // Only invite to the first resolvable parent space.
          }
        }
      }

      await widget.space.invite(userId);
      if (mounted) {
        setState(() => _invitedIds.add(userId));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invited $userId')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to invite: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 500,
          height: 480,
          decoration: BoxDecoration(
            color: AppColors.sidebar,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: TextField(
                  controller: _textController,
                  autofocus: true,
                  style:
                      const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search by username or Matrix ID...',
                    hintStyle: TextStyle(color: Colors.grey.shade500),
                    prefixIcon: Icon(Icons.person_add,
                        color: Colors.grey.shade400),
                    suffixIcon: _textController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.clear,
                                color: Colors.grey.shade400, size: 18),
                            onPressed: () => _textController.clear(),
                          )
                        : null,
                    filled: true,
                    fillColor: AppColors.inputField,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding:
                        const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Invite to ${widget.space.getLocalizedDisplayname()}',
                  style: TextStyle(
                      color: Colors.grey.shade500, fontSize: 12),
                ),
              ),
              Divider(color: AppColors.background, height: 12),
              Expanded(child: _buildResults()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResults() {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(_error!,
            style: TextStyle(color: Colors.red.shade300, fontSize: 13)),
      );
    }

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_textController.text.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Start typing to search for people to invite...',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
          textAlign: TextAlign.center,
        ),
      );
    }

    if (_results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'No people found',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
          textAlign: TextAlign.center,
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: _results.length,
      itemBuilder: (_, i) {
        final person = _results[i];
        final displayName = person.displayName ?? person.userId;
        final invited = _invitedIds.contains(person.userId);

        return _InvitePersonTile(
          displayName: displayName,
          userId: person.userId,
          avatarUrl: person.avatarUrl,
          client: widget.space.client,
          invited: invited,
          onInvite: () => _invite(person.userId),
        );
      },
    );
  }
}

class _InvitePersonTile extends StatefulWidget {
  final String displayName;
  final String userId;
  final Uri? avatarUrl;
  final Client client;
  final bool invited;
  final VoidCallback onInvite;

  const _InvitePersonTile({
    required this.displayName,
    required this.userId,
    required this.avatarUrl,
    required this.client,
    required this.invited,
    required this.onInvite,
  });

  @override
  State<_InvitePersonTile> createState() => _InvitePersonTileState();
}

class _InvitePersonTileState extends State<_InvitePersonTile> {
  bool _hovering = false;
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _resolveAvatar();
  }

  Future<void> _resolveAvatar() async {
    final image =
        await resolveAvatarImage(widget.avatarUrl, widget.client);
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  @override
  Widget build(BuildContext context) {
    final letter = widget.displayName.isNotEmpty
        ? widget.displayName[0].toUpperCase()
        : '?';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        padding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: _hovering
              ? AppColors.hoverBackground
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: _avatarImage != null
                  ? AppColors.inputField
                  : AppColors.accent,
              backgroundImage: _avatarImage,
              child: _avatarImage == null
                  ? Text(letter,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13))
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.displayName,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  Text(
                    widget.userId,
                    style: TextStyle(
                        color: Colors.grey.shade500, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (widget.invited)
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('Invited',
                    style: TextStyle(
                        color: Colors.green, fontSize: 12)),
              )
            else
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: widget.onInvite,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text('Invite',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w500)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
