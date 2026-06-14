import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart' as matrix show Visibility;
import 'package:matrix/matrix.dart' hide Visibility;

enum RoomType { chat, voiceHopIn }

class CreateRoomDialog extends StatefulWidget {
  final Client client;
  final String? spaceId; // if set, room is created inside this space

  const CreateRoomDialog({super.key, required this.client, this.spaceId});

  @override
  State<CreateRoomDialog> createState() => _CreateRoomDialogState();
}

class _CreateRoomDialogState extends State<CreateRoomDialog> {
  final _nameController = TextEditingController();
  RoomType _type = RoomType.chat;
  bool _enableEncryption = false;
  bool _isPublic = false;
  bool _creating = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    setState(() => _creating = true);

    try {
      final initialState = <StateEvent>[
        StateEvent(
          content: {'history_visibility': 'shared'},
          type: EventTypes.HistoryVisibility,
        ),
        if (_enableEncryption)
          StateEvent(
            type: EventTypes.Encryption,
            stateKey: '',
            content: {
              'algorithm': AlgorithmTypes.megolmV1AesSha2,
            },
          ),
      ];

      final roomId = await widget.client.createRoom(
        name: name,
        roomVersion: '11',
        creationContent: _type == RoomType.voiceHopIn
            ? {'type': 'io.element.video'}
            : {},
        preset: _isPublic
            ? CreateRoomPreset.publicChat
            : CreateRoomPreset.privateChat,
        visibility: _isPublic
            ? matrix.Visibility.public
            : matrix.Visibility.private,
        initialState: initialState,
      );

      if (widget.spaceId != null) {
        final space = widget.client.getRoomById(widget.spaceId!);
        if (space != null) {
          // Add room as child of space
          await space.setSpaceChild(roomId);

          // Set parent on the new room — sendState is the correct async method
          final newRoom = widget.client.getRoomById(roomId);
          if (newRoom != null) {
            await newRoom.client.setRoomStateWithKey(
              roomId,
              EventTypes.SpaceParent,
              widget.spaceId!,
              {
                'room_id': widget.spaceId,
                'via': [widget.client.userID!.split(':').last],
                'canonical': true,
              },
            );
          }
        }
      }

      if (mounted) Navigator.of(context).pop();
    } on MatrixException catch (e) {
      if (mounted) {
        final message = e.error == MatrixError.M_FORBIDDEN
            ? 'Insufficient power level to create this room'
            : 'Failed to create room: ${e.errorMessage}';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to create room: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.spaceId != null ? 'Create Channel' : 'Create Room'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Name',
              prefixText: '# ',
            ),
          ),
          const SizedBox(height: 16),
          const Text('Type', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.chat_bubble_outline,
            label: 'Chat Room',
            description: 'Text messages only',
            selected: _type == RoomType.chat,
            onTap: () => setState(() => _type = RoomType.chat),
          ),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.headset_mic,
            label: 'Hop-in Voice',
            description: 'Discord-style persistent voice channel',
            selected: _type == RoomType.voiceHopIn,
            onTap: () => setState(() => _type = RoomType.voiceHopIn),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable Encryption'),
            subtitle: Text(
              'Messages can only be read by participants',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
            ),
            secondary: Icon(
              _enableEncryption ? Icons.lock : Icons.lock_open,
              color: _enableEncryption ? Colors.green : Colors.grey,
            ),
            value: _enableEncryption,
            onChanged: (v) => setState(() => _enableEncryption = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Public Room'),
            subtitle: Text(
              _isPublic
                  ? 'Anyone can find and join this room'
                  : 'Only invited users can join',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
            ),
            secondary: Icon(
              _isPublic ? Icons.public : Icons.lock_outline,
              color: _isPublic ? Colors.blue : Colors.grey,
            ),
            value: _isPublic,
            onChanged: (v) => setState(() => _isPublic = v),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _creating ? null : _create,
          child: _creating
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create'),
        ),
      ],
    );
  }
}

class _TypeOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  const _TypeOption({
    required this.icon,
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.15)
              : Colors.grey.shade800,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.grey,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                          : Colors.white,
                    ),
                  ),
                  Text(
                    description,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(
                Icons.check_circle,
                color: Theme.of(context).colorScheme.primary,
                size: 18,
              ),
          ],
        ),
      ),
    );
  }
}
