import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';

class AuditLogSection extends StatefulWidget {
  final Room space;
  final String entityLabel;

  const AuditLogSection({
    super.key,
    required this.space,
    this.entityLabel = 'Space',
  });

  @override
  State<AuditLogSection> createState() => _AuditLogSectionState();
}

class _AuditLogSectionState extends State<AuditLogSection> {
  List<Event> _events = [];
  List<User> _participants = [];
  bool _loading = true;
  String _searchQuery = '';

  static const _auditEventTypes = {
    EventTypes.RoomPowerLevels,
    EventTypes.RoomMember,
    EventTypes.RoomName,
    EventTypes.RoomTopic,
    EventTypes.RoomAvatar,
    'm.space.child',
  };

  @override
  void initState() {
    super.initState();
    _loadEvents();
  }

  Future<void> _loadEvents() async {
    setState(() => _loading = true);
    try {
      final timeline = await widget.space.getTimeline();
      if (mounted) {
        final filtered = timeline.events
            .where((e) => _auditEventTypes.contains(e.type))
            .toList();
        setState(() {
          _events = filtered;
          _participants = widget.space.getParticipants();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Event> get _filtered {
    if (_searchQuery.isEmpty) return _events;
    final q = _searchQuery.toLowerCase();
    return _events.where((e) {
      final sender =
          (e.senderFromMemoryOrFallback.displayName ?? e.senderId)
              .toLowerCase();
      final desc = _describeEvent(e).toLowerCase();
      return sender.contains(q) || desc.contains(q);
    }).toList();
  }

  String _describeEvent(Event e) {
    final sender = e.senderFromMemoryOrFallback.displayName ?? e.senderId;
    switch (e.type) {
      case 'm.room.member':
        final membership = e.content['membership'] as String?;
        final target = e.stateKey ?? '';
        final targetName = target == e.senderId
            ? sender
            : (_participants.cast<User?>().firstWhere(
                          (u) => u?.id == target,
                          orElse: () => null,
                        )?.displayName ??
                    target);
        final isSelf = e.senderId == target;
        switch (membership) {
          case 'join':
            return isSelf ? '$sender joined' : '$sender approved $targetName';
          case 'invite':
            return '$sender invited $targetName';
          case 'leave':
            return isSelf ? '$sender left' : '$sender kicked $targetName';
          case 'ban':
            return '$sender banned $targetName';
          default:
            return '$sender changed membership of $targetName';
        }
      case 'm.room.power_levels':
        return '$sender changed power levels';
      case 'm.room.name':
        final name = e.content['name'] as String?;
        final label = widget.entityLabel.toLowerCase();
        return name != null
            ? '$sender changed the $label name to "$name"'
            : '$sender changed the $label name';
      case 'm.room.topic':
        return '$sender changed the description';
      case 'm.room.avatar':
        return '$sender changed the avatar';
      case 'm.space.child':
        final hasContent =
            e.content.isNotEmpty && e.content.containsKey('via');
        return hasContent
            ? '$sender added a channel'
            : '$sender removed a channel';
      default:
        return '$sender made a change';
    }
  }

  String _formatTime(DateTime ts) {
    final now = DateTime.now();
    final diff = now.difference(ts);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${ts.day}/${ts.month}/${ts.year}';
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Audit Log',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 12),
            if (!_loading)
              Text(
                '${_events.length} events',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 14),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          style: const TextStyle(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Search audit log...',
            hintStyle: TextStyle(color: Colors.grey.shade600),
            prefixIcon:
                Icon(Icons.search, color: Colors.grey.shade600, size: 20),
            filled: true,
            fillColor: AppColors.inputField,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
          ),
          onChanged: (v) => setState(() => _searchQuery = v),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _events.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history,
                              size: 48, color: Colors.grey.shade600),
                          const SizedBox(height: 12),
                          Text(
                            'No audit events',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Text(
                            'No events matching "$_searchQuery"',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                        )
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) => _AuditLogRow(
                            event: filtered[i],
                            description: _describeEvent(filtered[i]),
                            timeLabel:
                                _formatTime(filtered[i].originServerTs),
                          ),
                        ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Audit log row
// ---------------------------------------------------------------------------

class _AuditLogRow extends StatefulWidget {
  final Event event;
  final String description;
  final String timeLabel;

  const _AuditLogRow({
    required this.event,
    required this.description,
    required this.timeLabel,
  });

  @override
  State<_AuditLogRow> createState() => _AuditLogRowState();
}

class _AuditLogRowState extends State<_AuditLogRow> {
  bool _hovering = false;

  IconData _iconForEvent(String type) {
    switch (type) {
      case 'm.room.member':
        return Icons.person_outline;
      case 'm.room.power_levels':
        return Icons.shield_outlined;
      case 'm.room.name':
        return Icons.edit_outlined;
      case 'm.room.topic':
        return Icons.description_outlined;
      case 'm.room.avatar':
        return Icons.image_outlined;
      case 'm.space.child':
        return Icons.add_circle_outline;
      default:
        return Icons.info_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _hovering ? AppColors.hoverBackground : Colors.transparent,
          border: Border(
            bottom: BorderSide(color: Colors.white.withValues(alpha: 0.04)),
          ),
        ),
        child: Row(
          children: [
            Icon(
              _iconForEvent(widget.event.type),
              size: 18,
              color: Colors.grey.shade400,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.description,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              widget.timeLabel,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
