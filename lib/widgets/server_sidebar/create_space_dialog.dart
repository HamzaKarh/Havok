import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart' as matrix show Visibility;
import 'package:matrix/matrix.dart' hide Visibility;

class CreateSpaceDialog extends StatefulWidget {
  final Client client;

  const CreateSpaceDialog({super.key, required this.client});

  @override
  State<CreateSpaceDialog> createState() => _CreateSpaceDialogState();
}

class _CreateSpaceDialogState extends State<CreateSpaceDialog> {
  final _nameController = TextEditingController();
  bool _creating = false;
  bool _isPublic = false;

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
      await widget.client.createRoom(
        name: name,
        roomVersion: '11',
        creationContent: {'type': 'm.space'},
        preset: _isPublic
            ? CreateRoomPreset.publicChat
            : CreateRoomPreset.privateChat,
        visibility: _isPublic
            ? matrix.Visibility.public
            : matrix.Visibility.private,
        initialState: [
          StateEvent(
            content: {'history_visibility': 'shared'},
            type: EventTypes.HistoryVisibility,
          ),
        ],
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Space'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Space name'),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Public Space'),
            subtitle: Text(
              _isPublic
                  ? 'Anyone can find and join this space'
                  : 'Only invited users can join',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
            ),
            secondary: Icon(
              _isPublic ? Icons.public : Icons.lock,
              color: _isPublic ? Colors.blue : Colors.grey,
            ),
            value: _isPublic,
            onChanged: (v) => setState(() => _isPublic = v),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.pop(context),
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
