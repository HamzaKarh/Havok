import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import '../controllers/notification_controller.dart';
import '../controllers/room_controller.dart';
import '../controllers/voice_controller.dart';
import '../screens/space_settings.dart';
import '../services/matrix_service.dart';
import '../widgets/search_dialog.dart';
import 'channel_sidebar/channel_tile.dart';
import 'channel_sidebar/user_panel.dart';
import 'common/clickable.dart';
import 'create_room_dialog.dart';

class ChannelSidebar extends StatefulWidget {
  final List<Room> rooms;
  final RoomController roomController;
  final VoiceController voiceController;
  final NotificationController notificationController;
  final VoidCallback? onRoomSelected;
  final String? spaceId;
  final void Function(Room) onSpaceSelected;
  final void Function() onHomeSelected;
  final VoidCallback? onNavigated;

  const ChannelSidebar({
    super.key,
    required this.rooms,
    required this.roomController,
    required this.voiceController,
    required this.notificationController,
    this.onRoomSelected,
    this.spaceId,
    required this.onSpaceSelected,
    required this.onHomeSelected,
    this.onNavigated,
  });

  @override
  State<ChannelSidebar> createState() => _ChannelSidebarState();
}

class _ChannelSidebarState extends State<ChannelSidebar> {
  bool _canCreate = false;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  @override
  void didUpdateWidget(ChannelSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spaceId != widget.spaceId) {
      _canCreate = false;
      _checkPermission();
    }
  }

  Future<void> _checkPermission() async {
    if (widget.spaceId == null) {
      if (mounted) setState(() => _canCreate = true);
      return;
    }
    final client = MatrixService.instance.client;
    final myId = client.userID;
    if (myId == null) return;

    try {
      final content = await client.getRoomStateWithKey(
        widget.spaceId!,
        EventTypes.RoomPowerLevels,
        '',
      );
      if (!mounted) return;

      final events = content['events'];
      final users = content['users'];
      final usersDefault = (content['users_default'] as num?)?.toInt() ?? 0;
      final myPower = (users is Map && users.containsKey(myId))
          ? (users[myId] as num?)?.toInt() ?? 0
          : usersDefault;
      int required;
      if (events is Map && events.containsKey('m.space.child')) {
        required = (events['m.space.child'] as num?)?.toInt() ?? 50;
      } else {
        required = (content['state_default'] as num?)?.toInt() ?? 50;
      }
      setState(() => _canCreate = myPower >= required);
    } catch (_) {
      if (mounted) setState(() => _canCreate = false);
    }
  }

  bool _isVoiceRoom(Room room) {
    final createEvent = room.getState('m.room.create');
    final type = createEvent?.content['type'] as String?;
    return type == 'io.element.video';
  }


  void _createRoom(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => CreateRoomDialog(
        client: MatrixService.instance.client,
        spaceId: widget.spaceId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      color: AppColors.sidebar,
      child: Column(
        children: [
          // Header with search bar
          DecoratedBox(
            decoration: const BoxDecoration(
              boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Search bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                  child: GestureDetector(
                    onTap: () {
                      SearchDialog.show(
                        context,
                        client: MatrixService.instance.client,
                        roomController: widget.roomController,
                        onSpaceSelected: widget.onSpaceSelected,
                        onHomeSelected: widget.onHomeSelected,
                        onNavigated: widget.onNavigated,
                      );
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Container(
                        height: 28,
                        decoration: BoxDecoration(
                          color: AppColors.inputField,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 8),
                            Icon(Icons.search, size: 16, color: Colors.grey.shade500),
                            const SizedBox(width: 6),
                            Text(
                              'Search',
                              style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Title row
                SizedBox(
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.spaceId != null
                                ? (MatrixService.instance.client
                                          .getRoomById(widget.spaceId!)
                                          ?.getLocalizedDisplayname() ??
                                      'Channels')
                                : 'Home',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              fontSize: 15,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        // Space settings — only inside a space
                        if (widget.spaceId != null)
                          Clickable(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () {
                              final space = MatrixService.instance.client
                                  .getRoomById(widget.spaceId!);
                              if (space != null) {
                                SpaceSettingsPage.show(context, space);
                              }
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Tooltip(
                                message: 'Space Settings',
                                child: Icon(
                                  Icons.settings_outlined,
                                  color: Colors.white70,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                        // Create channel
                        if (_canCreate)
                          Clickable(
                            onTap: () => _createRoom(context),
                            borderRadius: BorderRadius.circular(4),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Tooltip(
                                message: 'Create Channel',
                                child: Icon(
                                  Icons.add,
                                  color: Colors.white70,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Channel list
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: widget.rooms.length,
              itemBuilder: (context, index) {
                final room = widget.rooms[index];
                final isVoice = _isVoiceRoom(room);
                return ChannelTile(
                  room: room,
                  isVoice: isVoice,
                  roomController: widget.roomController,
                  voiceController: widget.voiceController,
                  onTap: () {
                    widget.roomController.selectRoom(room);
                    widget.onRoomSelected?.call();
                  },
                );
              },
            ),
          ),

          // User panel at bottom
          UserPanel(
            voiceController: widget.voiceController,
            notificationController: widget.notificationController,
          ),
        ],
      ),
    );
  }
}
