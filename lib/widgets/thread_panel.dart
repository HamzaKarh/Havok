import 'dart:async';
import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../controllers/thread_controller.dart';
import '../main.dart';
import '../utils/message_helpers.dart';
import 'message_input.dart';
import 'message_list.dart';

class ThreadPanel extends StatefulWidget {
  final ThreadController threadController;

  const ThreadPanel({super.key, required this.threadController});

  @override
  State<ThreadPanel> createState() => _ThreadPanelState();
}

class _ThreadPanelState extends State<ThreadPanel> {
  Timeline? _timeline;
  StreamSubscription? _syncSub;
  String? _currentRoomId;

  @override
  void initState() {
    super.initState();
    widget.threadController.addListener(_onThreadChanged);
    _initTimeline();
  }

  @override
  void dispose() {
    widget.threadController.removeListener(_onThreadChanged);
    _syncSub?.cancel();
    super.dispose();
  }

  void _onThreadChanged() {
    final room = widget.threadController.threadRoom;
    if (room?.id != _currentRoomId) {
      _initTimeline();
    } else {
      setState(() {});
    }
  }

  Future<void> _initTimeline() async {
    _syncSub?.cancel();
    final room = widget.threadController.threadRoom;
    if (room == null) {
      setState(() {
        _timeline = null;
        _currentRoomId = null;
      });
      return;
    }

    _currentRoomId = room.id;
    _timeline = await room.getTimeline();

    _syncSub = room.client.onSync.stream.listen((_) {
      if (mounted) setState(() {});
    });

    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.threadController.threadRoom;
    final rootEventId = widget.threadController.threadRootEventId;

    if (room == null || rootEventId == null) {
      return const SizedBox.shrink();
    }

    // Find root event and thread replies from timeline
    Event? rootEvent;
    final threadReplies = <Event>[];
    String? lastThreadEventId;

    if (_timeline != null) {
      for (final e in _timeline!.events) {
        if (!isDisplayableMessage(e)) continue;

        if (e.eventId == rootEventId) {
          rootEvent = e;
        }

        if (e.relationshipType == RelationshipTypes.thread &&
            e.relationshipEventId == rootEventId) {
          threadReplies.add(e);
        }
      }

      threadReplies.sort(
          (a, b) => a.originServerTs.compareTo(b.originServerTs));

      if (threadReplies.isNotEmpty) {
        lastThreadEventId = threadReplies.last.eventId;
      }
    }

    final isEncrypted = room.encrypted;

    // Build the scrollable items: root message + divider + replies
    final items = <Widget>[];
    if (rootEvent != null) {
      items.add(MessageTile(
        compact: true,
        message: UiMessage.fromEvent(
          event: rootEvent,
          client: room.client,
          timeline: _timeline!,
          encrypted: isEncrypted,
        ),
      ));
      items.add(const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Divider(color: Colors.white12, height: 1),
      ));
      items.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          pluralReplies(threadReplies.length),
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey.shade500,
            fontWeight: FontWeight.w600,
          ),
        ),
      ));
    }

    // Header offset for ListView.builder indexing
    final headerCount = items.length;

    return Container(
      width: 340,
      color: AppColors.sidebar,
      child: Column(
        children: [
          // Header
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
            ),
            child: Row(
              children: [
                const Text(
                  'Thread',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '#${room.getLocalizedDisplayname()}',
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 12,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54, size: 18),
                  onPressed: widget.threadController.closeThread,
                  splashRadius: 16,
                  tooltip: 'Close thread',
                ),
              ],
            ),
          ),

          // Content
          Expanded(
            child: _timeline == null
                ? const Center(child: CircularProgressIndicator())
                : rootEvent == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Thread not found',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: headerCount + threadReplies.length,
                        itemBuilder: (context, index) {
                          if (index < headerCount) {
                            return items[index];
                          }
                          final reply = threadReplies[index - headerCount];
                          return MessageTile(
                            compact: true,
                            message: UiMessage.fromEvent(
                              event: reply,
                              client: room.client,
                              timeline: _timeline!,
                              encrypted: isEncrypted,
                            ),
                          );
                        },
                      ),
          ),

          // Thread input
          MessageInput(
            key: ValueKey('thread-$rootEventId'),
            room: room,
            threadRootEventId: rootEventId,
            threadLastEventId: lastThreadEventId ?? rootEventId,
          ),
        ],
      ),
    );
  }
}
