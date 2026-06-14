import 'dart:async';

import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import 'package:window_manager/window_manager.dart';
import '../controllers/notification_controller.dart';
import '../controllers/room_controller.dart';
import '../controllers/thread_controller.dart';
import '../controllers/voice_controller.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../services/notification_service.dart';
import '../utils/platform.dart';
import '../utils/responsive.dart';
import '../widgets/channel_sidebar.dart';
import '../widgets/chat_area.dart';
import '../widgets/member_sidebar.dart';
import '../widgets/people_search_dialog.dart';
import '../widgets/server_sidebar.dart';
import '../widgets/thread_panel.dart';

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

// main_layout.dart — replace all late fields with nullable + proper init
class _MainLayoutState extends State<MainLayout>
    with WidgetsBindingObserver, WindowListener {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  Client? _client;
  RoomController? _roomController;
  VoiceController? _voiceController;
  ThreadController? _threadController;
  NotificationController? _notificationController;
  LiveKitBackend? _liveKit;
  String? _selectedSpaceId;
  List<Room> _rooms = [];
  StreamSubscription? _syncSub;

  // Named callbacks so they can be removed in dispose
  void _onRoomChanged() {
    if (mounted) setState(() {});
  }

  void _onRoomChangedCloseThread() {
    _threadController?.closeThread();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (isDesktopPlatform) {
      windowManager.addListener(this);
    }
    _initAll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.detached ||
        state == AppLifecycleState.paused) {
      await _voiceController?.leaveVoice();
    }
  }

  @override
  void onWindowClose() async {
    try {
      await _voiceController?.leaveVoice();
    } catch (_) {
      // Don't block exit on cleanup failure.
    }
    await windowManager.destroy();
  }

  Future<void> _initAll() async {
    final client = MatrixService.instance.client;

    final roomController = RoomController();
    final voiceController = VoiceController();
    await voiceController.initNoiseCancellationSettings();
    final threadController = ThreadController();
    final notificationController = NotificationController(client);
    final liveKit = MatrixService.instance.liveKit;

    roomController.addListener(_onRoomChanged);
    roomController.addListener(_onRoomChangedCloseThread);
    notificationController.addListener(_loadRooms);
    await NotificationService.instance.init(client, roomController);
    if (!mounted) {
      return;
    }
    setState(() {
      _client = client;
      _roomController = roomController;
      _voiceController = voiceController;
      _threadController = threadController;
      _notificationController = notificationController;
      _liveKit = liveKit;
    });

    await _syncSub?.cancel();
    _syncSub = client.onSync.stream.listen((_) {
      if (mounted) _loadRooms();
    });

    _loadRooms();
  }

  void _loadRooms() {
    final client = _client;
    if (client == null) return;

    // Build a reverse lookup: room ID → set of parent space IDs.
    // Checks both directions: m.space.parent on the room (child→parent)
    // and m.space.child on the space (parent→child). Some servers only
    // set one direction.
    final roomToSpaces = <String, Set<String>>{};
    final spacesNeedingState = <Room>[];
    for (final space in client.rooms) {
      if (!space.isSpace) continue;
      final childStates = space.states[EventTypes.SpaceChild];
      // If the space is joined but has no child states, its state may not
      // have been loaded yet (partial room, or sync didn't deliver
      // pre-existing events). Queue it for a server fetch.
      if (space.membership == Membership.join &&
          (childStates == null || childStates.isEmpty) &&
          space.partial) {
        spacesNeedingState.add(space);
      }
      if (childStates == null) continue;
      for (final childId in childStates.keys) {
        (roomToSpaces[childId] ??= {}).add(space.id);
      }
    }
    // Also include m.space.parent from the room side.
    for (final r in client.rooms) {
      if (r.isSpace) continue;
      final parentStates = r.states[EventTypes.SpaceParent];
      if (parentStates == null) continue;
      for (final parentId in parentStates.keys) {
        (roomToSpaces[r.id] ??= {}).add(parentId);
      }
    }

    // Fetch full state from the server for partial spaces missing children.
    // This handles the restart case where the DB didn't have the events.
    if (spacesNeedingState.isNotEmpty) {
      _ensureSpaceState(spacesNeedingState);
    }

    final List<Room> next;
    if (_selectedSpaceId == null) {
      // Home — show rooms that belong to NO space.
      next = client.rooms.where((r) {
        if (r.isSpace) return false;
        if (r.membership == Membership.invite) return false;
        return !roomToSpaces.containsKey(r.id);
      }).toList();
    } else {
      // Inside a space — show rooms that belong to this space.
      final spaceId = _selectedSpaceId;
      next = client.rooms.where((r) {
        if (r.isSpace) return false;
        if (r.membership == Membership.invite) return false;
        final parents = roomToSpaces[r.id];
        return parents != null && parents.contains(spaceId);
      }).toList();
    }

    if (_sameRoomList(_rooms, next)) return;
    setState(() => _rooms = next);
  }

  static bool _sameRoomList(List<Room> a, List<Room> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  /// Fetch full state from the server for spaces that are partial and have
  /// no m.space.child events loaded. Persists to DB and re-runs _loadRooms.
  Future<void> _ensureSpaceState(List<Room> spaces) async {
    final client = _client;
    if (client == null) return;
    bool changed = false;
    for (final space in spaces) {
      try {
        final events = await client.getRoomState(space.id);
        final db = client.database;
        for (final event in events) {
          space.setState(event);
          await db.storeEventUpdate(
            space.id,
            event,
            EventUpdateType.state,
            client,
          );
        }
        space.partial = false;
        changed = true;
      } catch (e) {
        debugPrint('[space] Failed to load state for ${space.id}: $e');
      }
    }
    if (changed && mounted) _loadRooms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (isDesktopPlatform) {
      windowManager.removeListener(this);
    }
    _syncSub?.cancel();
    NotificationService.instance.dispose();
    _roomController?.removeListener(_onRoomChanged);
    _roomController?.removeListener(_onRoomChangedCloseThread);
    _notificationController?.removeListener(_loadRooms);
    _roomController?.dispose();
    _voiceController?.dispose();
    _threadController?.dispose();
    _notificationController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Show loader while initializing
    if (_client == null ||
        _roomController == null ||
        _voiceController == null ||
        _threadController == null ||
        _notificationController == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    // Wayland's first surface configure can hand us a degenerate height
    // (~1 px) before the compositor negotiates the real window size. The
    // sidebar Columns can't fit their fixed-height children in that, so
    // they assert overflow. Defer painting the real tree until we have a
    // sane viewport; the next frame (with the real size) will rebuild.
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxHeight < 50 || constraints.maxWidth < 50) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return _buildLayout(context);
    });
  }

  Widget _buildLayout(BuildContext context) {
    final isMobile = Responsive.isMobile(context);
    final isTablet = Responsive.isTablet(context);

    if (isMobile) {
      return Scaffold(
        key: _scaffoldKey,
        backgroundColor: AppColors.chatBackground,
        drawer: Drawer(
          width: 300,
          backgroundColor: Colors.transparent,
          child: Row(
            children: [
              ServerSidebar(
                selectedSpaceId: _selectedSpaceId,
                onHomeSelected: () {
                  _onHomeSelected();
                  Navigator.pop(context);
                },
                onSpaceSelected: (space) {
                  _onSpaceSelected(space);
                  Navigator.pop(context);
                },
                onPeopleSearch: () {
                  Navigator.pop(context);
                  PeopleSearchDialog.show(
                    context,
                    client: _client!,
                    roomController: _roomController!,
                  );
                },
              ),
              Expanded(
                child: ChannelSidebar(
                  rooms: _rooms,
                  roomController: _roomController!,
                  spaceId: _selectedSpaceId,
                  onRoomSelected: () => Navigator.pop(context),
                  voiceController: _voiceController!,
                  notificationController: _notificationController!,
                  onSpaceSelected: (space) {
                    _onSpaceSelected(space);
                    Navigator.pop(context);
                  },
                  onHomeSelected: () {
                    _onHomeSelected();
                    Navigator.pop(context);
                  },
                  onNavigated: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: ChatArea(
            roomController: _roomController!,
            voiceController: _voiceController!,
            threadController: _threadController!,
            client: _client!,
            liveKit: _liveKit,
            selectedSpaceId: _selectedSpaceId,
            onMenuPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
        ),
      );
    }

    return Scaffold(
      key: _scaffoldKey,
      body: SafeArea(
        child: Row(
          children: [
            ServerSidebar(
              selectedSpaceId: _selectedSpaceId,
              onHomeSelected: _onHomeSelected,
              onSpaceSelected: _onSpaceSelected,
              onPeopleSearch: () {
                PeopleSearchDialog.show(
                  context,
                  client: _client!,
                  roomController: _roomController!,
                );
              },
            ),
            ChannelSidebar(
              rooms: _rooms,
              roomController: _roomController!,
              spaceId: _selectedSpaceId,
              voiceController: _voiceController!,
              notificationController: _notificationController!,
              onSpaceSelected: _onSpaceSelected,
              onHomeSelected: _onHomeSelected,
            ),
            Expanded(
              child: ChatArea(
                roomController: _roomController!,
                voiceController: _voiceController!,
                threadController: _threadController!,
                client: _client!,
                liveKit: _liveKit,
                selectedSpaceId: _selectedSpaceId,
              ),
            ),
            AnimatedBuilder(
              animation: _threadController!,
              builder: (context, _) {
                if (_threadController!.isThreadOpen) {
                  return ThreadPanel(threadController: _threadController!);
                }
                if (!isTablet) {
                  final memberRoom = _roomController!.selectedRoom ??
                      (_selectedSpaceId != null
                          ? _client!.getRoomById(_selectedSpaceId!)
                          : null);
                  return MemberSidebar(
                    room: memberRoom,
                    roomController: _roomController,
                    onHomeSelected: _onHomeSelected,
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _onHomeSelected() {
    _roomController?.clearSelection();
    setState(() => _selectedSpaceId = null);
    _loadRooms();
  }

  void _onSpaceSelected(Room space) {
    _roomController?.clearSelection();
    setState(() => _selectedSpaceId = space.id);
    _loadRooms();
  }
}
