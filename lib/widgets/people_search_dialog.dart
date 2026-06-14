import 'dart:async';

import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import '../controllers/room_controller.dart';
import '../utils/avatar.dart';
import '../utils/favorite_contacts.dart';

class PeopleSearchDialog extends StatefulWidget {
  final Client client;
  final RoomController roomController;
  final VoidCallback? onNavigated;

  const PeopleSearchDialog({
    super.key,
    required this.client,
    required this.roomController,
    this.onNavigated,
  });

  static void show(
    BuildContext context, {
    required Client client,
    required RoomController roomController,
    VoidCallback? onNavigated,
  }) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => PeopleSearchDialog(
        client: client,
        roomController: roomController,
        onNavigated: onNavigated,
      ),
    );
  }

  @override
  State<PeopleSearchDialog> createState() => _PeopleSearchDialogState();
}

class _PeopleSearchDialogState extends State<PeopleSearchDialog> {
  final _textController = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  String? _error;
  List<Profile> _results = [];
  List<Profile>? _cachedLocalProfiles;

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
      final lowerQuery = query.toLowerCase();
      final seenIds = <String>{};
      final allResults = <Profile>[];
      final errors = <String>[];

      // If query looks like a Matrix user ID, do a direct profile lookup
      if (query.startsWith('@') && query.contains(':')) {
        try {
          final profile = await widget.client.getUserProfile(query);
          if (!mounted) return;
          seenIds.add(query);
          allResults.add(Profile(
            userId: query,
            displayName: profile.displayname,
            avatarUrl: profile.avatarUrl,
          ));
        } catch (e) {
          errors.add('Profile lookup: $e');
        }
      }

      if (!mounted) return;

      // Build local profile cache once per dialog session
      _cachedLocalProfiles ??= () {
        final seen = <String>{};
        final profiles = <Profile>[];
        for (final room in widget.client.rooms) {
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

      // Also search the server user directory
      try {
        final response = await widget.client.searchUserDirectory(query, limit: 20);
        if (!mounted) return;
        for (final p in response.results) {
          if (!seenIds.contains(p.userId)) {
            seenIds.add(p.userId);
            allResults.add(p);
          }
        }
      } catch (e) {
        errors.add('Directory: $e');
      }

      if (!mounted) return;
      setState(() {
        _results = allResults;
        _loading = false;
        // Show errors only if we got zero results
        if (allResults.isEmpty && errors.isNotEmpty) {
          _error = errors.join('\n');
        }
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

  void _close() => Navigator.of(context).pop();

  Future<void> _startDM(String userId) async {
    try {
      final roomId = await widget.client.startDirectChat(userId);
      final room = widget.client.getRoomById(roomId);
      if (room != null && mounted) {
        widget.roomController.selectRoom(room);
        _close();
        widget.onNavigated?.call();
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to start chat: $e');
    }
  }

  void _showProfile(BuildContext context, Profile person) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => _ProfileDialog(
        person: person,
        client: widget.client,
        onSendMessage: () {
          Navigator.of(context).pop(); // close profile dialog
          _startDM(person.userId);
        },
      ),
    );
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
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search for people...',
                    hintStyle: TextStyle(color: Colors.grey.shade500),
                    prefixIcon: Icon(Icons.person_search, color: Colors.grey.shade400),
                    suffixIcon: _textController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.clear, color: Colors.grey.shade400, size: 18),
                            onPressed: () => _textController.clear(),
                          )
                        : null,
                    filled: true,
                    fillColor: AppColors.inputField,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              Divider(color: AppColors.background, height: 1),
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
        child: Text(_error!, style: TextStyle(color: Colors.red.shade300, fontSize: 13)),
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
          'Start typing to search for people...',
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

        return _PersonTile(
          displayName: displayName,
          userId: person.userId,
          avatarUrl: person.avatarUrl,
          client: widget.client,
          onTap: () => _showProfile(context, person),
          onMessage: () => _startDM(person.userId),
        );
      },
    );
  }
}

Widget _buildUserAvatar({
  required String displayName,
  required double radius,
  NetworkImage? image,
}) {
  return CircleAvatar(
    radius: radius,
    backgroundColor: image != null ? AppColors.inputField : AppColors.accent,
    backgroundImage: image,
    child: image == null
        ? Text(
            displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: radius * 0.8,
            ),
          )
        : null,
  );
}

class _PersonTile extends StatefulWidget {
  final String displayName;
  final String userId;
  final Uri? avatarUrl;
  final Client client;
  final VoidCallback onTap;
  final VoidCallback onMessage;

  const _PersonTile({
    required this.displayName,
    required this.userId,
    required this.avatarUrl,
    required this.client,
    required this.onTap,
    required this.onMessage,
  });

  @override
  State<_PersonTile> createState() => _PersonTileState();
}

class _PersonTileState extends State<_PersonTile> {
  bool _hovering = false;
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _resolveAvatar();
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(widget.avatarUrl, widget.client);
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hovering ? AppColors.hoverBackground : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              _buildUserAvatar(
                displayName: widget.displayName,
                radius: 16,
                image: _avatarImage,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.displayName,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    Text(
                      widget.userId,
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _ContactToggleButton(
                userId: widget.userId,
                client: widget.client,
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: 'Send message',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: widget.onMessage,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.inputField,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(Icons.chat_bubble_outline, size: 16, color: Colors.grey.shade300),
                    ),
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

class _ProfileDialog extends StatefulWidget {
  final Profile person;
  final Client client;
  final VoidCallback onSendMessage;

  const _ProfileDialog({
    required this.person,
    required this.client,
    required this.onSendMessage,
  });

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _resolveAvatar();
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
        widget.person.avatarUrl, widget.client, size: 144);
    if (mounted && image != null) {
      setState(() => _avatarImage = image);
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayName = widget.person.displayName ?? widget.person.userId;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 340,
          decoration: BoxDecoration(
            color: AppColors.sidebar,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Banner area
              Container(
                height: 60,
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                ),
              ),

              // Avatar overlapping the banner
              Transform.translate(
                offset: const Offset(0, -30),
                child: _buildUserAvatar(
                  displayName: displayName,
                  radius: 36,
                  image: _avatarImage,
                ),
              ),

              // Info
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  children: [
                    Text(
                      displayName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.person.userId,
                      style: TextStyle(color: Colors.grey.shade400, fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),

                    // Actions
                    Row(
                      children: [
                        Expanded(
                          child: _ActionButton(
                            icon: Icons.chat_bubble_outline,
                            label: 'Message',
                            onTap: widget.onSendMessage,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ContactToggleButton(
                            userId: widget.person.userId,
                            client: widget.client,
                            compact: false,
                          ),
                        ),
                      ],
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

}

/// Toggle button for adding/removing a user from contacts.
/// [compact] renders a small icon button; otherwise a full action button.
class _ContactToggleButton extends StatefulWidget {
  final String userId;
  final Client client;
  final bool compact;

  const _ContactToggleButton({
    required this.userId,
    required this.client,
    this.compact = true,
  });

  @override
  State<_ContactToggleButton> createState() => _ContactToggleButtonState();
}

class _ContactToggleButtonState extends State<_ContactToggleButton> {
  late bool _isContact;

  @override
  void initState() {
    super.initState();
    _isContact = isFavoriteContact(widget.client, widget.userId);
  }

  Future<void> _toggle() async {
    await toggleFavoriteContact(widget.client, widget.userId);
    if (mounted) setState(() => _isContact = !_isContact);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.userId == widget.client.userID) return const SizedBox.shrink();

    final icon = _isContact
        ? Icons.person_remove_alt_1_outlined
        : Icons.person_add_alt_1_outlined;

    if (widget.compact) {
      return Tooltip(
        message: _isContact ? 'Remove from Contacts' : 'Add to Contacts',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: _toggle,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: _isContact ? AppColors.accent : AppColors.inputField,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(icon, size: 16, color: Colors.grey.shade300),
            ),
          ),
        ),
      );
    }

    return _ActionButton(
      icon: icon,
      label: _isContact ? 'Remove' : 'Add Contact',
      onTap: _toggle,
    );
  }
}

class _ActionButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: _hovering ? AppColors.accent : AppColors.inputField,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, size: 16, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                widget.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
