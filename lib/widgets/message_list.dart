import 'dart:async';
import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../controllers/thread_controller.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../utils/avatar.dart';
import '../utils/message_helpers.dart';
import 'common/clickable.dart';
import 'image_lightbox.dart';
import 'markdown_body.dart';

/// Callback to enter edit mode for a message.
typedef EditMessageCallback = void Function(String eventId, String body);

class MessageList extends StatefulWidget {
  final Room room;
  final ThreadController? threadController;
  final String? searchQuery;
  final EditMessageCallback? onEditMessage;

  const MessageList({
    super.key,
    required this.room,
    this.threadController,
    this.searchQuery,
    this.onEditMessage,
  });

  @override
  State<MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<MessageList> {
  Timeline? _timeline;
  StreamSubscription? _syncSub;
  final _scrollController = ScrollController();
  final _separatorKey = GlobalKey();
  final _avatarCache = <Uri, NetworkImage>{};
  int _frozenUnreadCount = 0;
  bool _hasScrolledToUnread = false;

  /// Resolve avatar once per unique mxc URI, caching results.
  /// Resolves in the background and triggers a rebuild when done.
  final _pendingAvatars = <Uri>{};

  NetworkImage? _getAvatar(Uri? mxcUrl) {
    if (mxcUrl == null) return null;
    final cached = _avatarCache[mxcUrl];
    if (cached != null) return cached;
    if (_pendingAvatars.contains(mxcUrl)) return null;
    _pendingAvatars.add(mxcUrl);
    resolveAvatarImage(mxcUrl, MatrixService.instance.client).then((image) {
      if (image != null && mounted) {
        _avatarCache[mxcUrl] = image;
        setState(() {});
      }
      _pendingAvatars.remove(mxcUrl);
    });
    return null;
  }

  @override
  void initState() {
    super.initState();
    // Freeze the unread count at open time so the separator stays put.
    _frozenUnreadCount = widget.room.notificationCount;
    _initTimeline();
  }

  Future<void> _initTimeline() async {
    _timeline = await widget.room.getTimeline();

    _syncSub = widget.room.client.onSync.stream.listen((_) {
      if (mounted) {
        setState(() {});
      }
    });

    if (mounted) setState(() {});

    // Mark room as read once timeline is loaded.
    _markAsRead();
  }

  Future<void> _markAsRead() async {
    if (_timeline == null || _timeline!.events.isEmpty) return;
    final latestEvent = _timeline!.events.first;
    try {
      await widget.room.setReadMarker(
        latestEvent.eventId,
        mRead: latestEvent.eventId,
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _syncSub?.cancel();
    super.dispose();
  }

  /// Whether to show the header (avatar, name, timestamp) for a message.
  /// Groups consecutive messages from the same sender within 5 minutes.
  bool _shouldShowHeader(
    Event event,
    int eventIndex,
    int itemIndex,
    List<Event> events,
    Set<String> stateEventIds,
    int? separatorIndex,
  ) {
    final nextIndex = eventIndex + 1;
    if (nextIndex >= events.length) {
      return true;
    }
    // Don't group across the unread separator.
    if (separatorIndex != null && (itemIndex + 1) == separatorIndex) {
      return true;
    }
    final prev = events[nextIndex];
    if (stateEventIds.contains(event.eventId) ||
        stateEventIds.contains(prev.eventId)) {
      return true;
    }
    if (prev.senderId != event.senderId) {
      return true;
    }
    return event.originServerTs
            .difference(prev.originServerTs)
            .inMinutes
            .abs() >=
        5;
  }

  @override
  Widget build(BuildContext context) {
    if (_timeline == null) {
      return const Center(child: CircularProgressIndicator());
    }

    // Partition into messages and state events in one pass
    final messages = <Event>[];
    final stateEvents = <Event>[];
    for (final e in _timeline!.events) {
      if (isStateEvent(e)) {
        stateEvents.add(e);
      } else if (isDisplayableMessage(e)) {
        messages.add(e);
      }
    }

    // Count thread replies per root event
    final threadReplyCounts = <String, int>{};
    for (final e in messages) {
      if (e.relationshipType == RelationshipTypes.thread) {
        final relEventId = e.relationshipEventId;
        if (relEventId != null) {
          threadReplyCounts[relEventId] =
              (threadReplyCounts[relEventId] ?? 0) + 1;
        }
      }
    }

    // Filter out thread replies from the main timeline, merge with state events
    final query = widget.searchQuery?.trim().toLowerCase() ?? '';
    var combined = [
      ...messages.where((e) =>
          e.relationshipType != RelationshipTypes.thread &&
          e.relationshipType != RelationshipTypes.edit),
      ...stateEvents,
    ];

    // Apply search filter before sorting to avoid sorting irrelevant events
    if (query.isNotEmpty) {
      combined = combined.where((e) {
        final body = (e.content['body'] as String? ?? '').toLowerCase();
        final sender = (e.senderFromMemoryOrFallback.displayName ??
                e.senderId)
            .toLowerCase();
        return body.contains(query) || sender.contains(query);
      }).toList();
    }

    final events = combined..sort((a, b) => b.originServerTs.compareTo(a.originServerTs));

    if (events.isEmpty) {
      return Center(
        child: Text(
          query.isNotEmpty ? 'No matching messages' : 'No messages yet.',
          style: TextStyle(color: Colors.grey.shade500),
        ),
      );
    }

    final isEncrypted = widget.room.encrypted;
    final stateEventIds = {for (final e in stateEvents) e.eventId};

    // Unread separator: place it after the Nth newest event where N =
    // the frozen unread count captured when the room was opened.
    // events is sorted newest-first, so index N is right after the unread batch.
    final int? separatorIndex =
        (_frozenUnreadCount > 0 && _frozenUnreadCount < events.length)
            ? _frozenUnreadCount
            : null;

    // Total item count includes the separator widget if present.
    final totalCount = events.length + (separatorIndex != null ? 1 : 0);

    // Scroll to unread separator on first build.
    if (separatorIndex != null && !_hasScrolledToUnread) {
      _hasScrolledToUnread = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _separatorKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx,
              alignment: 0.5, duration: Duration.zero);
        }
      });
    }

    return Container(
      color: AppColors.chatBackground,
      child: SelectionArea(
        child: ListView.builder(
          controller: _scrollController,
          reverse: true,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          itemCount: totalCount,
          itemBuilder: (context, index) {
            // If we have a separator, check if this index is it.
            if (separatorIndex != null && index == separatorIndex) {
              return _UnreadSeparator(
                  key: _separatorKey, count: _frozenUnreadCount);
            }

            // Adjust event index: items after the separator shift by 1.
            final eventIndex = separatorIndex != null && index > separatorIndex
                ? index - 1
                : index;

            final event = events[eventIndex];
            final showHeader = _shouldShowHeader(
              event, eventIndex, index, events, stateEventIds, separatorIndex);

            final uiMessage = UiMessage.fromEvent(
              event: event,
              client: widget.room.client,
              timeline: _timeline!,
              encrypted: isEncrypted,
              threadReplyCount:
                  threadReplyCounts[event.eventId] ?? 0,
              isStateEvent: stateEventIds.contains(event.eventId),
            );

            return MessageTile(
              message: uiMessage,
              room: widget.room,
              threadController: widget.threadController,
              onEditMessage: widget.onEditMessage,
              showHeader: showHeader,
              avatarImage: showHeader
                  ? _getAvatar(uiMessage.avatarUrl)
                  : null,
            );
          },
        ),
      ),
    );
  }
}

class UiMessage {
  final String eventId;
  final String senderId;
  final String username;
  final String message;
  final DateTime timestamp;
  final String msgtype;
  final String? imageUrl;
  final Uri? avatarUrl;
  final bool encrypted;
  final int threadReplyCount;
  final bool isThreadReply;
  final bool isStateEvent;
  final bool isEdited;
  final bool canRedact;

  UiMessage({
    required this.eventId,
    required this.senderId,
    required this.username,
    required this.message,
    required this.timestamp,
    this.msgtype = MessageTypes.Text,
    this.imageUrl,
    this.avatarUrl,
    this.encrypted = false,
    this.threadReplyCount = 0,
    this.isThreadReply = false,
    this.isStateEvent = false,
    this.isEdited = false,
    this.canRedact = false,
  });

  factory UiMessage.fromEvent({
    required Event event,
    required Client client,
    required Timeline timeline,
    bool encrypted = false,
    int threadReplyCount = 0,
    bool isStateEvent = false,
  }) {
    final displayEvent = event.getDisplayEvent(timeline);
    final edited = event.hasAggregatedEvents(timeline, RelationshipTypes.edit);
    final msgtype = displayEvent.messageType;
    return UiMessage(
      eventId: event.eventId,
      senderId: event.senderId,
      username: event.senderFromMemoryOrFallback.displayName ??
          event.senderFromMemoryOrFallback.id,
      avatarUrl: event.senderFromMemoryOrFallback.avatarUrl,
      message: isStateEvent
          ? event.calcLocalizedBodyFallback(MatrixDefaultLocalizations())
          : displayEvent.body,
      timestamp: event.originServerTs,
      msgtype: msgtype,
      imageUrl: msgtype == MessageTypes.Image
          ? resolveImageUrl(displayEvent, client)
          : null,
      encrypted: encrypted,
      threadReplyCount: threadReplyCount,
      isThreadReply:
          event.relationshipType == RelationshipTypes.thread,
      isStateEvent: isStateEvent,
      isEdited: edited,
      canRedact: event.canRedact,
    );
  }
}

class MessageTile extends StatefulWidget {
  final UiMessage message;
  final Room? room;
  final ThreadController? threadController;
  final bool compact;
  final EditMessageCallback? onEditMessage;
  final bool showHeader;
  final NetworkImage? avatarImage;

  const MessageTile({
    super.key,
    required this.message,
    this.room,
    this.threadController,
    this.compact = false,
    this.onEditMessage,
    this.showHeader = true,
    this.avatarImage,
  });

  @override
  State<MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<MessageTile> {
  bool _hovering = false;

  bool get _canThread =>
      widget.room != null && widget.threadController != null;

  bool get _isOwnMessage =>
      widget.message.senderId == MatrixService.instance.client.userID;

  bool get _canEdit =>
      _isOwnMessage &&
      widget.message.msgtype == MessageTypes.Text &&
      widget.room != null;

  bool get _canDelete => widget.message.canRedact && widget.room != null;

  void _openThread() {
    if (!_canThread) return;
    widget.threadController!.openThread(widget.room!, widget.message.eventId);
  }

  void _editMessage() {
    widget.onEditMessage?.call(
      widget.message.eventId,
      widget.message.message,
    );
  }

  Future<void> _deleteMessage() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.sidebar,
        title: const Text('Delete Message',
            style: TextStyle(color: Colors.white)),
        content: const Text('Are you sure you want to delete this message?',
            style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && widget.room != null) {
      try {
        await widget.room!.redactEvent(widget.message.eventId);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to delete message: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;

    if (message.isStateEvent) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Text(
            message.message,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      );
    }

    final avatarRadius = widget.compact ? 14.0 : 18.0;
    final nameFontSize = widget.compact ? 13.0 : 14.0;
    final maxImageWidth = widget.compact ? 280.0 : 400.0;
    final maxImageHeight = widget.compact ? 200.0 : 300.0;

    // Width of the avatar + gap so grouped messages align with the text.
    final avatarGutter = avatarRadius * 2 + (widget.compact ? 8.0 : 12.0);

    final content = Padding(
      padding: EdgeInsets.symmetric(
        vertical: widget.showHeader ? (widget.compact ? 4 : 6) : 1,
        horizontal: 4,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showHeader)
            CircleAvatar(
              radius: avatarRadius,
              backgroundColor: widget.avatarImage != null
                  ? AppColors.inputField
                  : AppColors.accent,
              backgroundImage: widget.avatarImage,
              child: widget.avatarImage == null
                  ? Text(
                      message.username.isNotEmpty
                          ? message.username[0].toUpperCase()
                          : '?',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: avatarRadius * 0.8,
                      ),
                    )
                  : null,
            )
          else
            SizedBox(width: avatarGutter),
          if (widget.showHeader)
            SizedBox(width: widget.compact ? 8 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.showHeader) ...[
                  Row(
                    children: [
                      Text(
                        message.username,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: nameFontSize,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatMessageTime(message.timestamp),
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade400,
                        ),
                      ),
                      if (message.encrypted) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.lock,
                          size: 12,
                          color: Colors.green.shade400,
                        ),
                      ],
                      if (message.isThreadReply) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.forum_outlined,
                          size: 12,
                          color: Colors.grey.shade500,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          'thread reply',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade500,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                if (message.msgtype == MessageTypes.BadEncrypted)
                  Row(
                    children: [
                      Icon(Icons.lock_outline,
                          size: 14, color: Colors.orange.shade400),
                      const SizedBox(width: 6),
                      Text(
                        'Could not decrypt this message',
                        style: TextStyle(
                          color: Colors.orange.shade400,
                          fontStyle: FontStyle.italic,
                          height: 1.4,
                        ),
                      ),
                    ],
                  )
                else if (message.msgtype == MessageTypes.Image &&
                    message.imageUrl != null)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () =>
                          openImageLightbox(context, message.imageUrl!),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: maxImageWidth,
                          maxHeight: maxImageHeight,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedNetworkImage(
                            imageUrl: message.imageUrl!,
                            fit: BoxFit.contain,
                            placeholder: (context, url) =>
                                _imagePlaceholder(
                              child: const CircularProgressIndicator(
                                  strokeWidth: 2),
                            ),
                            errorWidget: (context, url, error) =>
                                _imagePlaceholder(
                              child: const Icon(
                                Icons.broken_image,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  MarkdownMessageBody(
                    message: message.message,
                    compact: widget.compact,
                    isNotice: message.msgtype == MessageTypes.Notice,
                  ),
                if (message.isEdited)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '(edited)',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade500,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                // Thread reply count badge
                if (message.threadReplyCount > 0 && !widget.compact)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Clickable(
                      onTap: _openThread,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.forum_outlined,
                              size: 14,
                              color: Color(0xFFC62828),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              pluralReplies(message.threadReplyCount),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFC62828),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right,
                              size: 16,
                              color: Color(0xFFC62828),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final hasActions = _canThread || _canEdit || _canDelete;
    if (!hasActions) {
      return content;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Container(
        decoration: BoxDecoration(
          color: _hovering ? AppColors.hoverBackground : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            content,
            if (_hovering)
              Positioned(
                top: -4,
                right: 4,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceDark,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_canEdit)
                        Tooltip(
                          message: 'Edit',
                          child: Clickable(
                            onTap: _editMessage,
                            borderRadius: BorderRadius.circular(4),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                        ),
                      if (_canDelete)
                        Tooltip(
                          message: 'Delete',
                          child: Clickable(
                            onTap: _deleteMessage,
                            borderRadius: BorderRadius.circular(4),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.delete_outlined,
                                size: 18,
                                color: Colors.red.shade300,
                              ),
                            ),
                          ),
                        ),
                      if (_canThread)
                        Tooltip(
                          message: 'Reply in Thread',
                          child: Clickable(
                            onTap: _openThread,
                            borderRadius: BorderRadius.circular(4),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(
                                Icons.forum_outlined,
                                size: 18,
                                color: Colors.white54,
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
    );
  }

  Widget _imagePlaceholder({required Widget child}) {
    return Container(
      width: widget.compact ? 140 : 200,
      height: widget.compact ? 100 : 150,
      decoration: BoxDecoration(
        color: AppColors.inputField,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(child: child),
    );
  }
}

class _UnreadSeparator extends StatelessWidget {
  final int count;

  const _UnreadSeparator({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Divider(color: Colors.red.shade400, thickness: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Unread messages ($count)',
              style: TextStyle(
                color: Colors.red.shade400,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Divider(color: Colors.red.shade400, thickness: 1)),
        ],
      ),
    );
  }
}
