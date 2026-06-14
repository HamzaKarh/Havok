import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import '../screens/homeserver_selection.dart';
import '../services/matrix_service.dart';
import '../services/session_service.dart';
import 'server_sidebar/create_space_dialog.dart';
import 'server_sidebar/space_button.dart';

class ServerSidebar extends StatelessWidget {
  final String? selectedSpaceId;
  final VoidCallback onHomeSelected;
  final Function(Room) onSpaceSelected;
  final VoidCallback? onPeopleSearch;

  const ServerSidebar({
    super.key,
    required this.selectedSpaceId,
    required this.onHomeSelected,
    required this.onSpaceSelected,
    this.onPeopleSearch,
  });

  Future<void> _logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Log out'),
        content: const Text('Are you sure you want to log out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await MatrixService.instance.logout();
    } catch (e) {
      debugPrint('Logout error: $e');
    }
    await SessionService.instance.clear();
    if (context.mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const HomeserverSelectionPage()),
        (_) => false,
      );
    }
  }

  void _createSpace(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => CreateSpaceDialog(client: MatrixService.instance.client),
    );
  }

  @override
  Widget build(BuildContext context) {
    final client = MatrixService.instance.client;
    final allRooms = client.rooms;
    final spaces = allRooms
        .where((r) => r.isSpace && r.membership != Membership.invite)
        .toList();

    // Build room→parent-space lookup from both directions: m.space.child
    // on spaces and m.space.parent on rooms.
    final roomToSpaces = <String, Set<String>>{};
    for (final space in allRooms) {
      if (!space.isSpace) continue;
      final childStates = space.states[EventTypes.SpaceChild];
      if (childStates == null) continue;
      for (final childId in childStates.keys) {
        (roomToSpaces[childId] ??= {}).add(space.id);
      }
    }
    for (final r in allRooms) {
      if (r.isSpace) continue;
      final parentStates = r.states[EventTypes.SpaceParent];
      if (parentStates == null) continue;
      for (final pid in parentStates.keys) {
        (roomToSpaces[r.id] ??= {}).add(pid);
      }
    }

    // Compute unread counts per space and for home.
    int homeUnread = 0;
    final spaceUnread = <String, int>{};
    for (final r in allRooms) {
      if (r.isSpace || r.membership == Membership.invite) continue;
      final count = r.notificationCount;
      if (count <= 0) continue;
      final parents = roomToSpaces[r.id];
      if (parents == null || parents.isEmpty) {
        homeUnread += count;
      } else {
        for (final pid in parents) {
          spaceUnread[pid] = (spaceUnread[pid] ?? 0) + count;
        }
      }
    }

    return Container(
      width: 72,
      color: AppColors.background,
      child: Column(
        children: [
          const SizedBox(height: 8),

          // Home button — uses the app icon on a white background so the
          // logo is recognisable in the server rail.
          SpaceButton(
            isSelected: selectedSpaceId == null,
            onTap: onHomeSelected,
            tooltip: 'Home',
            badgeCount: homeUnread,
            backgroundColor: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Image.asset(
                'assets/icon.png',
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),

          const SizedBox(height: 4),
          _Divider(),

          // Spaces
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: spaces.length,
              itemBuilder: (context, index) {
                final space = spaces[index];
                final name = space.getLocalizedDisplayname();
                return SpaceButton(
                  isSelected: selectedSpaceId == space.id,
                  onTap: () => onSpaceSelected(space),
                  tooltip: name,
                  badgeCount: spaceUnread[space.id] ?? 0,
                  space: space,
                  onLeave: onHomeSelected,
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: Colors.white,
                    ),
                  ),
                );
              },
            ),
          ),

          _Divider(),

          // Create space
          SpaceButton(
            isSelected: false,
            onTap: () => _createSpace(context),
            tooltip: 'Create Space',
            accentColor: Colors.green.shade400,
            child: Icon(
              Icons.add_rounded,
              color: Colors.green.shade400,
              size: 22,
            ),
          ),

          // People search
          SpaceButton(
            isSelected: false,
            onTap: () => onPeopleSearch?.call(),
            tooltip: 'Find People',
            accentColor: Colors.blue.shade400,
            child: Icon(
              Icons.person_search_rounded,
              color: Colors.blue.shade400,
              size: 20,
            ),
          ),

          // Logout
          SpaceButton(
            isSelected: false,
            onTap: () => _logout(context),
            tooltip: 'Log out',
            accentColor: Colors.red.shade400,
            child: Icon(
              Icons.logout_rounded,
              color: Colors.red.shade400,
              size: 20,
            ),
          ),

          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 2,
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }
}
