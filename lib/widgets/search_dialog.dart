import 'dart:async';

import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import '../controllers/room_controller.dart';

enum _Filter { private_, public_, room, space }

class SearchDialog extends StatefulWidget {
  final Client client;
  final RoomController roomController;
  final void Function(Room) onSpaceSelected;
  final void Function() onHomeSelected;
  final VoidCallback? onNavigated;

  const SearchDialog({
    super.key,
    required this.client,
    required this.roomController,
    required this.onSpaceSelected,
    required this.onHomeSelected,
    this.onNavigated,
  });

  static void show(
    BuildContext context, {
    required Client client,
    required RoomController roomController,
    required void Function(Room) onSpaceSelected,
    required void Function() onHomeSelected,
    VoidCallback? onNavigated,
  }) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => SearchDialog(
        client: client,
        roomController: roomController,
        onSpaceSelected: onSpaceSelected,
        onHomeSelected: onHomeSelected,
        onNavigated: onNavigated,
      ),
    );
  }

  @override
  State<SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<SearchDialog> {
  final _textController = TextEditingController();
  Timer? _debounce;
  final Set<_Filter> _activeFilters = {};
  bool _loading = false;
  String? _error;

  // Results
  List<Room> _localResults = [];
  List<PublishedRoomsChunk> _publicResults = [];

  bool get _showPrivate =>
      _activeFilters.isEmpty ||
      _activeFilters.contains(_Filter.private_) ||
      !_activeFilters.contains(_Filter.public_);

  bool get _showPublic =>
      _activeFilters.isEmpty ||
      _activeFilters.contains(_Filter.public_) ||
      !_activeFilters.contains(_Filter.private_);

  bool get _showRooms =>
      _activeFilters.isEmpty ||
      _activeFilters.contains(_Filter.room) ||
      !_activeFilters.contains(_Filter.space);

  bool get _showSpaces =>
      _activeFilters.isEmpty ||
      _activeFilters.contains(_Filter.space) ||
      !_activeFilters.contains(_Filter.room);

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

    _searchLocal(query);

    _debounce?.cancel();
    if (query.isEmpty) {
      setState(() {
        _publicResults = [];
        _loading = false;
        _error = null;
      });
      return;
    }

    if (_showPublic) {
      setState(() => _loading = true);
    }
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _searchPublic(query);
    });
  }

  void _searchLocal(String query) {
    if (query.isEmpty) {
      setState(() => _localResults = []);
      return;
    }
    final lowerQuery = query.toLowerCase();
    setState(() {
      _localResults = widget.client.rooms.where((r) {
        return r.getLocalizedDisplayname().toLowerCase().contains(lowerQuery);
      }).toList();
    });
  }

  Future<void> _searchPublic(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final response = await widget.client.queryPublicRooms(
        filter: PublicRoomQueryFilter(genericSearchTerm: query),
        limit: 50,
      );
      if (!mounted) return;
      setState(() {
        _publicResults = response.chunk;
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

  void _toggleFilter(_Filter filter) {
    setState(() {
      if (_activeFilters.contains(filter)) {
        _activeFilters.remove(filter);
      } else {
        _activeFilters.add(filter);
      }
      _error = null;
    });
    // Re-trigger public search if we now need public results
    final query = _textController.text.trim();
    if (query.isNotEmpty && _showPublic && _publicResults.isEmpty) {
      _searchPublic(query);
    }
  }

  void _selectAll() {
    setState(() {
      _activeFilters.clear();
      _error = null;
    });
    final query = _textController.text.trim();
    if (query.isNotEmpty && _publicResults.isEmpty) {
      _searchPublic(query);
    }
  }

  void _close() => Navigator.of(context).pop();

  void _navigateToRoom(Room room) {
    widget.roomController.selectRoom(room);
    _close();
    widget.onNavigated?.call();
  }

  void _navigateToSpace(Room space) {
    widget.onSpaceSelected(space);
    _close();
    widget.onNavigated?.call();
  }

  Future<void> _joinAndNavigate(String roomId) async {
    try {
      await widget.client.joinRoom(roomId);
      await widget.client.onSync.stream.first;
      final room = widget.client.getRoomById(roomId);
      if (room != null && mounted) {
        if (room.isSpace) {
          _navigateToSpace(room);
        } else {
          _navigateToRoom(room);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to join: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 600,
          height: 500,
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
                    hintText: 'Search rooms and spaces...',
                    hintStyle: TextStyle(color: Colors.grey.shade500),
                    prefixIcon: Icon(Icons.search, color: Colors.grey.shade400),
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

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('All', _activeFilters.isEmpty, _selectAll),
                      const SizedBox(width: 6),
                      _filterChip('Private', _activeFilters.contains(_Filter.private_),
                          () => _toggleFilter(_Filter.private_)),
                      const SizedBox(width: 6),
                      _filterChip('Public', _activeFilters.contains(_Filter.public_),
                          () => _toggleFilter(_Filter.public_)),
                      const SizedBox(width: 6),
                      _filterChip('Room', _activeFilters.contains(_Filter.room),
                          () => _toggleFilter(_Filter.room)),
                      const SizedBox(width: 6),
                      _filterChip('Space', _activeFilters.contains(_Filter.space),
                          () => _toggleFilter(_Filter.space)),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 8),
              Divider(color: AppColors.background, height: 1),

              Expanded(
                child: _buildResults(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterChip(String label, bool isActive, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: isActive ? AppColors.accent : AppColors.inputField,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isActive ? Colors.white : Colors.grey.shade300,
              fontSize: 12,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
            ),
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

    final query = _textController.text.trim();
    if (query.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Start typing to search...',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
          textAlign: TextAlign.center,
        ),
      );
    }

    // Build combined result list
    final items = <_SearchResult>[];

    // Add local (private) results
    if (_showPrivate) {
      for (final room in _localResults) {
        final isSpace = room.isSpace;
        if (_showRooms && !isSpace || _showSpaces && isSpace) {
          items.add(_SearchResult.local(room));
        }
      }
    }

    // Add public results
    if (_showPublic) {
      if (_loading && items.isEmpty) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      for (final chunk in _publicResults) {
        final isSpace = chunk.roomType == 'm.space';
        if (_showRooms && !isSpace || _showSpaces && isSpace) {
          // Skip if already in local results
          final alreadyLocal = _localResults.any((r) => r.id == chunk.roomId);
          if (!alreadyLocal) {
            items.add(_SearchResult.public_(chunk));
          }
        }
      }
    }

    if (items.isEmpty) {
      return _emptyState(_loading ? '' : 'No results found');
    }

    return Column(
      children: [
        if (_loading && _showPublic)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final item = items[i];
              if (item.room != null) {
                final room = item.room!;
                return _ResultTile(
                  icon: room.isSpace ? Icons.workspaces : Icons.tag,
                  title: room.getLocalizedDisplayname(),
                  subtitle: room.topic.isNotEmpty ? room.topic : null,
                  onTap: () {
                    if (room.isSpace) {
                      _navigateToSpace(room);
                    } else {
                      _navigateToRoom(room);
                    }
                  },
                );
              } else {
                final chunk = item.chunk!;
                final isSpace = chunk.roomType == 'm.space';
                return _ResultTile(
                  icon: isSpace ? Icons.workspaces : Icons.tag,
                  title: chunk.name ?? chunk.canonicalAlias ?? chunk.roomId,
                  subtitle: chunk.numJoinedMembers > 0
                      ? '${chunk.numJoinedMembers} members'
                      : null,
                  trailing: _publicBadge,
                  onTap: () => _joinAndNavigate(chunk.roomId),
                );
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _emptyState(String message) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        message,
        style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
        textAlign: TextAlign.center,
      ),
    );
  }

  late final Widget _publicBadge = Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.accent.withValues(alpha: 0.3),
      borderRadius: BorderRadius.circular(4),
    ),
    child: const Text(
      'Public',
      style: TextStyle(color: Colors.white70, fontSize: 10),
    ),
  );
}

class _SearchResult {
  final Room? room;
  final PublishedRoomsChunk? chunk;

  _SearchResult.local(Room this.room) : chunk = null;
  _SearchResult.public_(PublishedRoomsChunk this.chunk) : room = null;
}

class _ResultTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  const _ResultTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.onTap,
  });

  @override
  State<_ResultTile> createState() => _ResultTileState();
}

class _ResultTileState extends State<_ResultTile> {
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
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hovering ? AppColors.hoverBackground : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 18, color: Colors.grey.shade400),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    if (widget.subtitle != null)
                      Text(
                        widget.subtitle!,
                        style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                  ],
                ),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: 8),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
