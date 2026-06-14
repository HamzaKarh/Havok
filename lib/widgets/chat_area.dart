import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:havok/widgets/message_input.dart';
import 'package:havok/widgets/message_list.dart';
import 'package:havok/widgets/voice_panel.dart';
import 'package:matrix/matrix.dart';

import '../controllers/room_controller.dart';
import '../controllers/thread_controller.dart';
import '../controllers/voice_controller.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../services/voice_service.dart';
import '../utils/avatar.dart';
import '../utils/favorite_contacts.dart';
import '../utils/responsive.dart';
import '../utils/voice_participants.dart';

class ChatHeader extends StatefulWidget {
  final Room room;
  final VoiceController voiceController;
  final Client client;
  final LiveKitBackend? liveKit;
  final VoidCallback? onMenuPressed;
  final bool showVoicePanel;
  final VoidCallback? onToggleVoicePanel;
  final ValueChanged<String>? onSearchChanged;

  const ChatHeader({
    super.key,
    required this.room,
    required this.voiceController,
    required this.client,
    this.liveKit,
    this.onMenuPressed,
    required this.showVoicePanel,
    this.onToggleVoicePanel,
    this.onSearchChanged,
  });

  @override
  State<ChatHeader> createState() => _ChatHeaderState();
}

class _ChatHeaderState extends State<ChatHeader> {
  bool _searchOpen = false;
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  StreamSubscription? _syncSub;

  @override
  void initState() {
    super.initState();
    _syncSub = widget.client.onSync.stream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _syncSub?.cancel();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _searchDebounce?.cancel();
        _searchController.clear();
        widget.onSearchChanged?.call('');
      }
    });
  }

  void _onSearchTextChanged(String value) {
    setState(() {}); // update suffixIcon visibility
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      widget.onSearchChanged?.call(value);
    });
  }

  bool get _isVoice =>
      widget.room.getState('m.room.create')?.content['type'] == 'io.element.video';

  bool get _isConnectedToThisRoom =>
      widget.voiceController.isConnectedToRoom(widget.room.id);

  @override
  Widget build(BuildContext context) {
    final isMobile = Responsive.isMobile(context);
    final voiceParticipants = _isVoice ? getVoiceParticipants(widget.room) : <User>[];

    return AnimatedBuilder(
      animation: widget.voiceController,
      builder: (context, _) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: const BoxDecoration(
                color: AppColors.chatBackground,
                border: Border(bottom: BorderSide(color: Colors.black26)),
              ),
              child: Row(
                children: [
                  if (isMobile)
                    IconButton(
                      mouseCursor: SystemMouseCursors.click,
                      icon: const Icon(Icons.menu, color: Colors.white),
                      onPressed: widget.onMenuPressed,
                    ),
                  Icon(
                    _isVoice ? Icons.volume_up_rounded : Icons.tag,
                    size: 18,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.room.getLocalizedDisplayname(),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_isVoice &&
                      widget.voiceController.isConnected &&
                      (widget.voiceController.remoteScreenShares.isNotEmpty ||
                          widget.voiceController.isSharingScreen))
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: 'Screen being shared',
                        child: Icon(
                          Icons.screen_share_rounded,
                          size: 16,
                          color: Colors.red.shade400,
                        ),
                      ),
                    ),
                  if (widget.room.joinRules == JoinRules.public)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: 'Public',
                        child: Icon(
                          Icons.public,
                          size: 16,
                          color: Colors.grey.shade400,
                        ),
                      ),
                    ),
                  if (widget.room.encrypted)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: 'Encrypted',
                        child: Icon(
                          Icons.lock,
                          size: 14,
                          color: Colors.green.shade400,
                        ),
                      ),
                    ),
                  // Message search toggle
                  IconButton(
                    mouseCursor: SystemMouseCursors.click,
                    icon: Icon(
                      _searchOpen ? Icons.close : Icons.search,
                      color: _searchOpen ? Colors.white : Colors.white70,
                      size: 20,
                    ),
                    tooltip: _searchOpen ? 'Close search' : 'Search messages',
                    onPressed: _toggleSearch,
                  ),
                  if (_isVoice) ...[
                    if (_isConnectedToThisRoom)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Theme(
                          data: Theme.of(context).copyWith(
                            segmentedButtonTheme: SegmentedButtonThemeData(
                              style: ButtonStyle(
                                visualDensity: VisualDensity.compact,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding: WidgetStateProperty.all(
                                  EdgeInsets.symmetric(
                                    horizontal: isMobile ? 8 : 12,
                                    vertical: 4,
                                  ),
                                ),
                                textStyle: WidgetStateProperty.all(
                                  const TextStyle(fontSize: 12),
                                ),
                                foregroundColor:
                                    WidgetStateProperty.resolveWith((states) {
                                  if (states.contains(WidgetState.selected)) {
                                    return Colors.white;
                                  }
                                  return Colors.white70;
                                }),
                                backgroundColor:
                                    WidgetStateProperty.resolveWith((states) {
                                  if (states.contains(WidgetState.selected)) {
                                    return const Color(0xFFC62828);
                                  }
                                  return Colors.transparent;
                                }),
                                side: WidgetStateProperty.all(
                                  BorderSide(color: Colors.white24),
                                ),
                                mouseCursor: WidgetStateProperty.all(
                                  SystemMouseCursors.click,
                                ),
                              ),
                            ),
                          ),
                          child: SegmentedButton<bool>(
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment<bool>(
                                value: false,
                                icon: const Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 16,
                                ),
                                label: isMobile ? null : const Text('Chat'),
                                tooltip: 'Show chat',
                              ),
                              ButtonSegment<bool>(
                                value: true,
                                icon: const Icon(
                                  Icons.groups_rounded,
                                  size: 18,
                                ),
                                label: isMobile ? null : const Text('Voice'),
                                tooltip: 'Show voice panel',
                              ),
                            ],
                            selected: {widget.showVoicePanel},
                            onSelectionChanged: (set) {
                              if (set.first != widget.showVoicePanel) {
                                widget.onToggleVoicePanel?.call();
                              }
                            },
                          ),
                        ),
                      ),
                    if (_isConnectedToThisRoom)
                      IconButton(
                        mouseCursor: SystemMouseCursors.click,
                        icon: Icon(
                          widget.voiceController.isMuted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          color: widget.voiceController.isMuted
                              ? Colors.red
                              : Colors.white,
                          size: 20,
                        ),
                        onPressed: widget.voiceController.toggleMute,
                      ),
                    isMobile
                        ? IconButton(
                            mouseCursor: SystemMouseCursors.click,
                            icon: Icon(
                              _isConnectedToThisRoom
                                  ? Icons.call_end
                                  : Icons.headset_mic,
                              color: _isConnectedToThisRoom
                                  ? Colors.red
                                  : Colors.green,
                            ),
                            onPressed: () => _handleVoiceToggle(context),
                          )
                        : ElevatedButton.icon(
                            style: ButtonStyle(
                              mouseCursor: WidgetStatePropertyAll(SystemMouseCursors.click),
                              backgroundColor: WidgetStatePropertyAll(
                                _isConnectedToThisRoom
                                    ? Colors.red.shade700
                                    : Colors.green.shade700,
                              ),
                              padding: const WidgetStatePropertyAll(
                                EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                            ),
                            icon: Icon(
                              _isConnectedToThisRoom
                                  ? Icons.call_end
                                  : Icons.headset_mic,
                              size: 16,
                            ),
                            label: Text(
                              _isConnectedToThisRoom
                                  ? 'Disconnect'
                                  : 'Join Voice',
                            ),
                            onPressed: () => _handleVoiceToggle(context),
                          ),
                  ],
                ],
              ),
            ),

            // Search bar
            if (_searchOpen)
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: const BoxDecoration(
                  color: AppColors.chatBackground,
                  border: Border(bottom: BorderSide(color: Colors.black26)),
                ),
                child: TextField(
                  controller: _searchController,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  onChanged: _onSearchTextChanged,
                  decoration: InputDecoration(
                    hintText: 'Search in this conversation...',
                    hintStyle: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                    prefixIcon: Icon(Icons.search, color: Colors.grey.shade500, size: 18),
                    prefixIconConstraints: const BoxConstraints(minWidth: 32),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? GestureDetector(
                            onTap: () {
                              _searchController.clear();
                              _onSearchTextChanged('');
                            },
                            child: Icon(Icons.clear, color: Colors.grey.shade500, size: 16),
                          )
                        : null,
                    suffixIconConstraints: const BoxConstraints(minWidth: 32),
                    filled: true,
                    fillColor: AppColors.inputField,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    isDense: true,
                  ),
                ),
              ),

            if (_isVoice && voiceParticipants.isNotEmpty)
              _VoiceParticipantsBar(
                participants: voiceParticipants,
                room: widget.room,
                voiceController: widget.voiceController,
              ),
          ],
        );
      },
    );
  }

  Future<void> _handleVoiceToggle(BuildContext context) async {
    try {
      if (_isConnectedToThisRoom) {
        await widget.voiceController.leaveVoice();
      } else {
        if (widget.voiceController.isConnected) {
          await widget.voiceController.leaveVoice();
        }
        final creds = await fetchVoiceCredentials(
          client: widget.client,
          liveKit: widget.liveKit!,
          roomId: widget.room.id,
        );
        await widget.voiceController.joinVoice(creds.url, creds.jwt, widget.room.id);
      }
    } catch (e) {
      debugPrint('Voice error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Voice error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}

class _VoiceParticipantsBar extends StatelessWidget {
  final List<User> participants;
  final Room room;
  final VoiceController voiceController;

  const _VoiceParticipantsBar({
    required this.participants,
    required this.room,
    required this.voiceController,
  });

  bool _isMuted(User user) {
    final client = MatrixService.instance.client;
    if (user.id == client.userID) return voiceController.isMuted;
    final remote = voiceController.participants
        .where((p) => p.identity.contains(user.id.split(':').first))
        .firstOrNull;
    return !(remote?.isMicrophoneEnabled() ?? true);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.sidebar,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Icon(Icons.volume_up_rounded, size: 14, color: Colors.green.shade400),
          const SizedBox(width: 6),
          Text(
            'Voice',
            style: TextStyle(
              color: Colors.green.shade400,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: participants.map((user) {
                  final displayName =
                      user.displayName ??
                      user.id.split(':').first.replaceFirst('@', '');
                  final muted = _isMuted(user);

                  return Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          children: [
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: const Color(0xFF7F1D1D),
                              child: Text(
                                displayName[0].toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (muted)
                              Positioned(
                                right: -1,
                                bottom: -1,
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: Colors.red.shade700,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.sidebar,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.mic_off_rounded,
                                    size: 7,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 5),
                        Text(
                          displayName,
                          style: TextStyle(
                            color: muted
                                ? Colors.grey.shade500
                                : Colors.grey.shade300,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ChatArea extends StatefulWidget {
  final RoomController roomController;
  final VoiceController voiceController;
  final ThreadController threadController;
  final Client client;
  final LiveKitBackend? liveKit;
  final VoidCallback? onMenuPressed;
  final String? selectedSpaceId;
  final VoidCallback? onHomeSelected;

  const ChatArea({
    super.key,
    required this.roomController,
    required this.voiceController,
    required this.threadController,
    required this.client,
    required this.liveKit,
    this.onMenuPressed,
    this.selectedSpaceId,
    this.onHomeSelected,
  });

  @override
  State<ChatArea> createState() => _ChatAreaState();
}

class _ChatAreaState extends State<ChatArea> {
  bool _showVoicePanel = false;
  String _messageSearchQuery = '';
  final _messageInputKey = GlobalKey<MessageInputState>();

  @override
  void initState() {
    super.initState();
    widget.roomController.addListener(_onRoomChanged);
    widget.voiceController.addListener(_onVoiceChanged);
  }

  @override
  void dispose() {
    widget.roomController.removeListener(_onRoomChanged);
    widget.voiceController.removeListener(_onVoiceChanged);
    super.dispose();
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    setState(() {
      if (!widget.voiceController.isConnected) _showVoicePanel = false;
    });
  }

  void _onRoomChanged() => setState(() {
    _messageSearchQuery = '';
    _showVoicePanel = false;
  });

  @override
  Widget build(BuildContext context) {
    final room = widget.roomController.selectedRoom;
    final isMobile = Responsive.isMobile(context);

    if (room == null) {
      final space = widget.selectedSpaceId != null
          ? widget.client.getRoomById(widget.selectedSpaceId!)
          : null;

      return Column(
        children: [
          if (isMobile)
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: const BoxDecoration(
                color: AppColors.chatBackground,
                border: Border(bottom: BorderSide(color: Colors.black26)),
              ),
              child: Row(
                children: [
                  IconButton(
                    mouseCursor: SystemMouseCursors.click,
                    icon: const Icon(Icons.menu, color: Colors.white),
                    onPressed: widget.onMenuPressed,
                  ),
                  Text(
                    space?.getLocalizedDisplayname() ?? 'Havok',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: space != null
                ? _SpaceWelcome(
                    space: space,
                    client: widget.client,
                    roomController: widget.roomController,
                  )
                : _FavoriteContactsHome(
                    client: widget.client,
                    roomController: widget.roomController,
                  ),
          ),
        ],
      );
    }

    return Column(
      children: [
        ChatHeader(
          key: ValueKey('header-${room.id}'),
          room: room,
          voiceController: widget.voiceController,
          client: widget.client,
          liveKit: widget.liveKit,
          onMenuPressed: widget.onMenuPressed,
          showVoicePanel: _showVoicePanel,
          onToggleVoicePanel: widget.voiceController.isConnected
              ? () => setState(() => _showVoicePanel = !_showVoicePanel)
              : null,
          onSearchChanged: (q) => setState(() => _messageSearchQuery = q),
        ),
        Expanded(
          child: _showVoicePanel
              ? VoicePanel(voiceController: widget.voiceController, room: room)
              : Column(
                  children: [
                    Expanded(
                      child: MessageList(
                        key: ValueKey(room.id),
                        room: room,
                        threadController: widget.threadController,
                        searchQuery: _messageSearchQuery,
                        onEditMessage: (eventId, body) {
                          _messageInputKey.currentState?.startEditing(eventId, body);
                        },
                      ),
                    ),
                    MessageInput(key: _messageInputKey, room: room),
                  ],
                ),
        ),
      ],
    );
  }
}

class _SpaceWelcome extends StatefulWidget {
  final Room space;
  final Client client;
  final RoomController roomController;

  const _SpaceWelcome({
    required this.space,
    required this.client,
    required this.roomController,
  });

  @override
  State<_SpaceWelcome> createState() => _SpaceWelcomeState();
}

class _SpaceWelcomeState extends State<_SpaceWelcome> {
  List<Room> _joinedRooms = [];
  List<SpaceRoomsChunk$2> _publicRooms = [];
  bool _loadingPublic = false;
  bool _discoveredAll = false;
  final Set<String> _joiningRoomIds = {};
  NetworkImage? _avatarImage;

  @override
  void initState() {
    super.initState();
    _loadJoinedRooms();
    _resolveAvatar();
  }

  @override
  void didUpdateWidget(_SpaceWelcome old) {
    super.didUpdateWidget(old);
    if (old.space.id != widget.space.id) {
      _loadJoinedRooms();
      _publicRooms = [];
      _discoveredAll = false;
      _resolveAvatar();
    }
  }

  Future<void> _resolveAvatar() async {
    final image = await resolveAvatarImage(
      widget.space.avatar,
      widget.client,
      size: 128,
    );
    if (mounted) setState(() => _avatarImage = image);
  }

  void _loadJoinedRooms() {
    _joinedRooms = widget.client.rooms.where((r) {
      if (r.isSpace) return false;
      if (r.membership != Membership.join) return false;
      return r.spaceParents.any((p) => p.roomId == widget.space.id);
    }).toList();
  }

  Future<void> _discoverPublicRooms() async {
    if (_loadingPublic || _discoveredAll) return;
    setState(() => _loadingPublic = true);

    try {
      final joinedIds = _joinedRooms.map((r) => r.id).toSet();
      final discovered = <SpaceRoomsChunk$2>[];
      String? nextBatch;

      do {
        final response = await widget.client.getSpaceHierarchy(
          widget.space.id,
          from: nextBatch,
        );
        for (final room in response.rooms) {
          if (room.roomId == widget.space.id) continue;
          if (room.roomType == 'm.space') continue;
          if (joinedIds.contains(room.roomId)) continue;
          discovered.add(room);
        }
        nextBatch = response.nextBatch;
      } while (nextBatch != null);

      if (mounted) {
        setState(() {
          _publicRooms = discovered;
          _discoveredAll = true;
          _loadingPublic = false;
        });
      }
    } catch (e) {
      // Fallback: use m.space.child state events from the space
      if (mounted) {
        final joinedIds = _joinedRooms.map((r) => r.id).toSet();
        final childStates =
            widget.space.states[EventTypes.SpaceChild];
        final fallback = <SpaceRoomsChunk$2>[];
        if (childStates != null) {
          for (final entry in childStates.entries) {
            final roomId = entry.key;
            if (joinedIds.contains(roomId)) continue;
            if (roomId == widget.space.id) continue;
            fallback.add(SpaceRoomsChunk$2(
              roomId: roomId,
              name: entry.value.content['name'] as String?,
              topic: null,
              numJoinedMembers: 0,
              guestCanJoin: false,
              worldReadable: false,
              childrenState: [],
            ));
          }
        }
        setState(() {
          _publicRooms = fallback;
          _discoveredAll = true;
          _loadingPublic = false;
        });
        if (fallback.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to discover rooms: $e')),
          );
        }
      }
    }
  }

  Future<void> _joinRoom(SpaceRoomsChunk$2 room) async {
    setState(() => _joiningRoomIds.add(room.roomId));
    try {
      await widget.client.joinRoom(room.roomId);
      if (mounted) {
        setState(() {
          _joiningRoomIds.remove(room.roomId);
          _publicRooms.removeWhere((r) => r.roomId == room.roomId);
          _loadJoinedRooms();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _joiningRoomIds.remove(room.roomId));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to join: $e')),
        );
      }
    }
  }

  Future<void> _joinAllPublic() async {
    final toJoin = List<SpaceRoomsChunk$2>.from(_publicRooms);
    for (final room in toJoin) {
      await _joinRoom(room);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topic = widget.space.topic;

    return Container(
      color: AppColors.chatBackground,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_avatarImage != null) ...[
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    image: DecorationImage(
                      image: _avatarImage!,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
              ] else ...[
                Icon(Icons.workspaces_outlined, size: 56, color: Colors.grey.shade400),
                const SizedBox(width: 16),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome to ${widget.space.getLocalizedDisplayname()}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (topic.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          topic,
                          style: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),

          // Joined rooms
          _sectionHeader('YOUR ROOMS', _joinedRooms.length),
          const SizedBox(height: 8),
          if (_joinedRooms.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'You haven\'t joined any rooms in this space yet.',
                style: TextStyle(color: Colors.grey.shade500),
              ),
            )
          else
            ..._joinedRooms.map((room) => _JoinedRoomTile(
                  room: room,
                  onTap: () => widget.roomController.selectRoom(room),
                )),

          const SizedBox(height: 24),

          // Public rooms
          Row(
            children: [
              Expanded(
                child: _sectionHeader(
                  'PUBLIC ROOMS',
                  _discoveredAll ? _publicRooms.length : null,
                ),
              ),
              if (!_discoveredAll && !_loadingPublic)
                TextButton.icon(
                  onPressed: _discoverPublicRooms,
                  icon: const Icon(Icons.explore, size: 16),
                  label: const Text('Discover All'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accent,
                  ),
                ),
              if (_discoveredAll && _publicRooms.isNotEmpty)
                TextButton.icon(
                  onPressed: _joinAllPublic,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Join All'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.green.shade400,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loadingPublic)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_discoveredAll && _publicRooms.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No additional public rooms found.',
                style: TextStyle(color: Colors.grey.shade500),
              ),
            )
          else if (!_discoveredAll)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Click "Discover All" to find public rooms in this space.',
                style: TextStyle(color: Colors.grey.shade500),
              ),
            )
          else
            ..._publicRooms.map((room) => _PublicRoomTile(
                  room: room,
                  joining: _joiningRoomIds.contains(room.roomId),
                  onJoin: () => _joinRoom(room),
                )),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, int? count) {
    return Text(
      count != null ? '$title — $count' : title,
      style: TextStyle(
        color: Colors.grey.shade500,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
      ),
    );
  }
}

class _JoinedRoomTile extends StatefulWidget {
  final Room room;
  final VoidCallback onTap;

  const _JoinedRoomTile({required this.room, required this.onTap});

  @override
  State<_JoinedRoomTile> createState() => _JoinedRoomTileState();
}

class _JoinedRoomTileState extends State<_JoinedRoomTile> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final isVoice =
        widget.room.getState('m.room.create')?.content['type'] == 'io.element.video';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: _hovering ? AppColors.hoverBackground : AppColors.inputBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                isVoice ? Icons.volume_up_rounded : Icons.tag,
                size: 18,
                color: Colors.grey.shade400,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.room.getLocalizedDisplayname(),
                  style: TextStyle(
                    color: _hovering ? Colors.white : Colors.grey.shade300,
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PublicRoomTile extends StatefulWidget {
  final SpaceRoomsChunk$2 room;
  final bool joining;
  final VoidCallback onJoin;

  const _PublicRoomTile({
    required this.room,
    required this.joining,
    required this.onJoin,
  });

  @override
  State<_PublicRoomTile> createState() => _PublicRoomTileState();
}

class _PublicRoomTileState extends State<_PublicRoomTile> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final name =
        widget.room.name ?? widget.room.canonicalAlias ?? widget.room.roomId;
    final topic = widget.room.topic;
    final members = widget.room.numJoinedMembers;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _hovering ? AppColors.hoverBackground : AppColors.inputBackground,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(Icons.tag, size: 18, color: Colors.grey.shade400),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: _hovering ? Colors.white : Colors.grey.shade300,
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (topic != null && topic.isNotEmpty)
                    Text(
                      topic,
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$members',
              style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
            ),
            const SizedBox(width: 4),
            Icon(Icons.people_outline, size: 14, color: Colors.grey.shade500),
            const SizedBox(width: 12),
            widget.joining
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: widget.onJoin,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.green.shade400,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      minimumSize: Size.zero,
                    ),
                    child: const Text('Join'),
                  ),
          ],
        ),
      ),
    );
  }
}

class _FavoriteContactsHome extends StatefulWidget {
  final Client client;
  final RoomController roomController;

  const _FavoriteContactsHome({
    required this.client,
    required this.roomController,
  });

  @override
  State<_FavoriteContactsHome> createState() => _FavoriteContactsHomeState();
}

class _FavoriteContactsHomeState extends State<_FavoriteContactsHome> {
  List<_ContactInfo> _contacts = [];
  bool _loading = true;
  StreamSubscription? _syncSub;
  List<String> _lastFavoriteIds = [];
  bool _loadInFlight = false;
  bool _loadPending = false;

  @override
  void initState() {
    super.initState();
    _loadContacts();
    _syncSub = widget.client.onSync.stream.listen((_) {
      if (!mounted) return;
      final current = readFavoriteContacts(widget.client);
      if (listEquals(current, _lastFavoriteIds)) return;
      _loadContacts(current);
    });
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    super.dispose();
  }

  Future<void> _loadContacts([List<String>? ids]) async {
    if (_loadInFlight) {
      _loadPending = true;
      return;
    }
    _loadInFlight = true;

    try {
      final favoriteIds = ids ?? readFavoriteContacts(widget.client);
      _lastFavoriteIds = List<String>.from(favoriteIds);

      final contacts = await Future.wait(favoriteIds.map((userId) async {
        try {
          final profile = await widget.client.getProfileFromUserId(userId);
          final avatarImage =
              await resolveAvatarImage(profile.avatarUrl, widget.client);
          return _ContactInfo(
            userId: userId,
            displayName: profile.displayName ??
                userId.split(':').first.replaceFirst('@', ''),
            avatarImage: avatarImage,
            dmRoomId: widget.client.getDirectChatFromUserId(userId),
          );
        } catch (_) {
          return _ContactInfo(
            userId: userId,
            displayName: userId.split(':').first.replaceFirst('@', ''),
            dmRoomId: widget.client.getDirectChatFromUserId(userId),
          );
        }
      }));

      if (mounted) {
        setState(() {
          _contacts = contacts;
          _loading = false;
        });
      }
    } finally {
      _loadInFlight = false;
      if (_loadPending) {
        _loadPending = false;
        _loadContacts();
      }
    }
  }

  Future<void> _removeFavorite(String userId) async {
    await removeFavoriteContact(widget.client, userId);
    if (mounted) _loadContacts();
  }

  void _openDm(String userId, String displayName) async {
    final existingRoomId = widget.client.getDirectChatFromUserId(userId);
    if (existingRoomId != null) {
      final room = widget.client.getRoomById(existingRoomId);
      if (room != null) {
        widget.roomController.selectRoom(room);
        return;
      }
    }

    if (!mounted) return;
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
    if (confirmed != true || !mounted) return;

    try {
      final roomId = await widget.client.startDirectChat(userId);
      final room = widget.client.getRoomById(roomId);
      if (room != null) {
        widget.roomController.selectRoom(room);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create DM: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.chatBackground,
      child: _loading && _contacts.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 40, 32, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.people_outline,
                                color: Colors.white, size: 28),
                            const SizedBox(width: 12),
                            const Text(
                              'Contacts',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '${_contacts.length} contact${_contacts.length == 1 ? '' : 's'}',
                              style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Your contacts. Right-click any member to add them here.',
                          style: TextStyle(
                              color: Colors.grey.shade500, fontSize: 13),
                        ),
                        const SizedBox(height: 24),
                        const Divider(color: Colors.white10),
                      ],
                    ),
                  ),
                ),

                if (_contacts.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.person_add_outlined,
                              size: 56, color: Colors.grey.shade700),
                          const SizedBox(height: 16),
                          Text(
                            'No contacts yet',
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Right-click a member in any room to add them\nto your contacts.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 32, vertical: 16),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.85,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final contact = _contacts[index];
                          return _ContactCard(
                            contact: contact,
                            onTap: () => _openDm(
                                contact.userId, contact.displayName),
                            onRemove: () =>
                                _removeFavorite(contact.userId),
                          );
                        },
                        childCount: _contacts.length,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ContactInfo {
  final String userId;
  final String displayName;
  final NetworkImage? avatarImage;
  final String? dmRoomId;

  const _ContactInfo({
    required this.userId,
    required this.displayName,
    this.avatarImage,
    this.dmRoomId,
  });
}

class _ContactCard extends StatefulWidget {
  final _ContactInfo contact;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _ContactCard({
    required this.contact,
    required this.onTap,
    required this.onRemove,
  });

  @override
  State<_ContactCard> createState() => _ContactCardState();
}

class _ContactCardState extends State<_ContactCard> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.contact;
    final initial = c.displayName.isNotEmpty
        ? c.displayName[0].toUpperCase()
        : '?';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: _hovering
                ? AppColors.hoverBackground
                : AppColors.cardBackground,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hovering ? Colors.white12 : Colors.transparent,
            ),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 32,
                      backgroundColor: AppColors.accent,
                      backgroundImage: c.avatarImage,
                      child: c.avatarImage == null
                          ? Text(
                              initial,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      c.displayName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      c.userId,
                      style: TextStyle(
                        color: Colors.grey.shade500,
                        fontSize: 11,
                      ),
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.dmRoomId != null
                            ? Colors.green.withAlpha(30)
                            : Colors.grey.withAlpha(30),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        c.dmRoomId != null ? 'Message' : 'Start DM',
                        style: TextStyle(
                          color: c.dmRoomId != null
                              ? Colors.green.shade400
                              : Colors.grey.shade400,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (_hovering)
                Positioned(
                  top: 6,
                  right: 6,
                  child: GestureDetector(
                    onTap: widget.onRemove,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Icon(Icons.close,
                          size: 14, color: Colors.grey.shade400),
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
