import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// Tracks non-message notifications: room/space invites.
///
/// Space invites that are "attached" to room invites (i.e. the space was
/// invited as part of a room invite) are hidden from the visible list.
/// They are still tracked internally so we can accept/decline them
/// alongside the room invite.
class NotificationController extends ChangeNotifier {
  // First attempt immediate, then back off in case /sync hasn't populated
  // the state for a freshly-joined room.
  static const _fetchStateRetryDelaysMs = [0, 500, 1000, 2000];

  final Client _client;
  StreamSubscription? _syncSub;

  /// All pending invites (rooms + spaces).
  List<Room> _allInvites = [];

  /// Space IDs that have at least one pending room invite associated with them.
  /// These space invites are "attached" and hidden from the visible list.
  Set<String> _attachedSpaceIds = {};

  /// Maps invited room IDs → the attached invited space (if any).
  Map<String, Room> _roomToSpaceInvite = {};

  /// Cached visible invites — invalidated on every refresh/_removeFromList.
  List<Room>? _cachedInvites;

  /// The visible notifications — all invites minus attached space invites.
  List<Room> get invites {
    return _cachedInvites ??= _allInvites
        .where((r) => !r.isSpace || !_attachedSpaceIds.contains(r.id))
        .toList();
  }

  int get count => invites.length;

  NotificationController(this._client) {
    _syncSub = _client.onSync.stream.listen((_) => refresh());
    refresh();
  }

  void refresh() {
    final updated = _client.rooms
        .where((r) => r.membership == Membership.invite)
        .toList();

    final invitedSpaceIds = <String>{};
    for (final r in updated) {
      if (r.isSpace) invitedSpaceIds.add(r.id);
    }

    final attachedIds = <String>{};
    final roomToSpace = <String, Room>{};

    // Build a lookup for invited spaces to avoid repeated firstWhere calls.
    final invitedSpaceById = <String, Room>{};
    for (final r in updated) {
      if (r.isSpace) invitedSpaceById[r.id] = r;
    }

    for (final room in updated) {
      if (room.isSpace) continue;

      // Method 1: Check the room's states map directly for m.space.parent.
      // We bypass room.spaceParents because it filters by via.isNotEmpty,
      // which fails for stripped state (invited rooms often have empty via).
      final parentStates = room.states[EventTypes.SpaceParent];
      if (parentStates != null) {
        for (final spaceId in parentStates.keys) {
          final space = invitedSpaceById[spaceId];
          if (space != null) {
            attachedIds.add(spaceId);
            roomToSpace[room.id] = space;
            break;
          }
        }
        if (roomToSpace.containsKey(room.id)) continue;
      }

      // Method 2 (fallback): Check joined spaces that list this room as a
      // child via their states map (avoids spaceChildren's sort+allocation).
      for (final space in _client.rooms) {
        if (!space.isSpace || space.membership != Membership.join) continue;
        if (!invitedSpaceIds.contains(space.id)) continue;
        final childStates = space.states[EventTypes.SpaceChild];
        if (childStates != null && childStates.containsKey(room.id)) {
          attachedIds.add(space.id);
          roomToSpace[room.id] = invitedSpaceById[space.id]!;
          break;
        }
      }

      // Method 3 (last resort): Match by invite sender. If the same user
      // invited us to both a room and a space, they are likely linked.
      if (!roomToSpace.containsKey(room.id) && invitedSpaceIds.isNotEmpty) {
        final myId = _client.userID;
        if (myId != null) {
          final roomMember = room.getState(EventTypes.RoomMember, myId);
          final roomInviter = roomMember?.senderId;
          if (roomInviter != null) {
            for (final entry in invitedSpaceById.entries) {
              final spaceMember =
                  entry.value.getState(EventTypes.RoomMember, myId);
              if (spaceMember?.senderId == roomInviter) {
                attachedIds.add(entry.key);
                roomToSpace[room.id] = entry.value;
                break;
              }
            }
          }
        }
      }
    }

    if (_hasChanged(updated, attachedIds, roomToSpace)) {
      _allInvites = updated;
      _attachedSpaceIds = attachedIds;
      _roomToSpaceInvite = roomToSpace;
      _cachedInvites = null;
      notifyListeners();
    }
  }

  /// Returns the pending space invite associated with this room invite.
  Room? pendingSpaceInviteFor(Room room) {
    return _roomToSpaceInvite[room.id];
  }

  /// Accept a room invite. If [alsoAcceptSpace] is provided, accept that too.
  Future<void> acceptRoom(Room room, {Room? alsoAcceptSpace}) async {
    final idsToRemove = {room.id};
    if (alsoAcceptSpace != null) idsToRemove.add(alsoAcceptSpace.id);
    _removeFromList(idsToRemove);

    if (alsoAcceptSpace != null) {
      await alsoAcceptSpace.join();
      // Fetch the space's full state directly from the server. postLoad()
      // only reads from the local DB, which may be empty for a freshly
      // joined space. Without this, m.space.child events won't be available
      // and _loadRooms won't associate child rooms with this space.
      await _loadFullState(alsoAcceptSpace);
    }
    await room.join();
  }

  /// Accept a standalone space invite.
  Future<void> acceptSpace(Room space) async {
    _removeFromList({space.id});
    await space.join();
    await _loadFullState(space);
  }

  /// Fetch all state events for [room] directly from the server and inject
  /// them into the local state map. This bypasses the DB (which may be empty
  /// for a freshly joined room) and the SDK's partial-room gate (which drops
  /// non-important state events during sync).
  ///
  /// Retries with backoff because the server may return 403 if the join
  /// hasn't propagated yet. Calls notifyListeners() on success so that
  /// MainLayout (subscribed to this controller) can re-run _loadRooms with
  /// the now-populated states map.
  Future<void> _loadFullState(Room room) async {
    Object? lastError;
    for (final delayMs in _fetchStateRetryDelaysMs) {
      if (delayMs > 0) {
        await Future.delayed(Duration(milliseconds: delayMs));
      }
      try {
        final events = await _client.getRoomState(room.id);
        final db = _client.database;
        for (final event in events) {
          room.setState(event);
          // Persist to DB so state survives app restarts.
          await db.storeEventUpdate(
            room.id,
            event,
            EventUpdateType.state,
            _client,
          );
        }
        room.partial = false;
        // Signal listeners (e.g. MainLayout) to re-run _loadRooms now that
        // the space's m.space.child events are in the local states map.
        notifyListeners();
        return;
      } catch (e) {
        // 403 = join not yet propagated on the server; retry.
        lastError = e;
      }
    }
    debugPrint(
      '[notify] Failed to load full state for ${room.id} after retries: $lastError',
    );
  }

  /// Decline a room invite. If it was the last room invite referencing a
  /// parent space invite, also auto-decline the space invite.
  Future<void> declineRoom(Room room) async {
    final idsToRemove = {room.id};

    Room? spaceToDecline;
    final pendingSpace = pendingSpaceInviteFor(room);
    if (pendingSpace != null) {
      // Check if any other invited rooms reference the same space.
      final otherRoomInvites = _roomToSpaceInvite.entries.where(
        (e) => e.key != room.id && e.value.id == pendingSpace.id,
      );
      if (otherRoomInvites.isEmpty) {
        spaceToDecline = pendingSpace;
        idsToRemove.add(pendingSpace.id);
      }
    }

    _removeFromList(idsToRemove);

    await room.leave();
    if (spaceToDecline != null) {
      await spaceToDecline.leave();
    }
  }

  /// Decline a standalone space invite.
  Future<void> declineSpace(Room space) async {
    _removeFromList({space.id});
    await space.leave();
  }

  void _removeFromList(Set<String> roomIds) {
    _allInvites = _allInvites.where((r) => !roomIds.contains(r.id)).toList();
    _roomToSpaceInvite.removeWhere((k, _) => roomIds.contains(k));

    // Recompute attached IDs after removal.
    _attachedSpaceIds =
        _roomToSpaceInvite.values.map((r) => r.id).toSet();
    _cachedInvites = null;
    notifyListeners();
  }

  /// Quick change detection: compare room ID sets and attached mappings.
  bool _hasChanged(
    List<Room> updated,
    Set<String> attachedIds,
    Map<String, Room> roomToSpace,
  ) {
    if (updated.length != _allInvites.length) return true;
    if (!setEquals(attachedIds, _attachedSpaceIds)) return true;

    final oldIds = _allInvites.map((r) => r.id).toSet();
    final newIds = updated.map((r) => r.id).toSet();
    if (!setEquals(oldIds, newIds)) return true;

    if (roomToSpace.length != _roomToSpaceInvite.length) return true;
    for (final entry in roomToSpace.entries) {
      final old = _roomToSpaceInvite[entry.key];
      if (old == null || old.id != entry.value.id) return true;
    }
    return false;
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    super.dispose();
  }
}
