import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import 'dart:io';
import '../main.dart';
import '../services/giphy_service.dart';
import 'gif_picker.dart';

class MessageInput extends StatefulWidget {
  final Room room;
  final String? threadRootEventId;
  final String? threadLastEventId;

  const MessageInput({
    super.key,
    required this.room,
    this.threadRootEventId,
    this.threadLastEventId,
  });

  @override
  State<MessageInput> createState() => MessageInputState();
}

class MessageInputState extends State<MessageInput> {
  final controller = TextEditingController();
  final _focusNode = FocusNode();
  String? _editingEventId;

  bool get isEditing => _editingEventId != null;

  void startEditing(String eventId, String body) {
    setState(() {
      _editingEventId = eventId;
      controller.text = body;
    });
    _focusNode.requestFocus();
  }

  void cancelEditing() {
    setState(() {
      _editingEventId = null;
      controller.clear();
    });
  }

  @override
  void dispose() {
    controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Future<void> send() async {
    final text = controller.text.trim();
    if (text.isEmpty) return;

    if (_editingEventId != null) {
      await widget.room.sendTextEvent(
        text,
        editEventId: _editingEventId,
      );
      setState(() => _editingEventId = null);
    } else {
      await widget.room.sendTextEvent(
        text,
        threadRootEventId: widget.threadRootEventId,
        threadLastEventId: widget.threadLastEventId,
      );
    }
    controller.clear();
  }

  Future<void> _sendImageBytes(Uint8List bytes, String name) async {
    final matrixFile = MatrixImageFile(bytes: bytes, name: name);
    await widget.room.sendFileEvent(
      matrixFile,
      threadRootEventId: widget.threadRootEventId,
      threadLastEventId: widget.threadLastEventId,
    );
  }

  Future<void> _handlePaste() async {
    try {
      final imageBytes = await Pasteboard.image;
      if (imageBytes == null) return;
      await _sendImageBytes(imageBytes, 'pasted_image.png');
    } catch (e) {
      _showError('Failed to paste image: $e');
    }
  }

  Future<void> _pickAndSendImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.path == null) return;

      final bytes = await File(file.path!).readAsBytes();
      await _sendImageBytes(bytes, file.name);
    } catch (e) {
      _showError('Failed to send image: $e');
    }
  }

  void _openGifPicker() {
    showDialog(
      context: context,
      builder: (context) => GifPicker(
        onGifSelected: (gif) {
          Navigator.of(context).pop();
          _sendGif(gif);
        },
      ),
    );
  }

  Future<void> _sendGif(GiphyGif gif) async {
    try {
      await widget.room.sendEvent(
        {
          'msgtype': MessageTypes.Image,
          'body': gif.title.isNotEmpty ? gif.title : 'GIF',
          'url': gif.fullUrl,
          'info': {
            'mimetype': 'image/gif',
            'w': gif.width,
            'h': gif.height,
          },
        },
        threadRootEventId: widget.threadRootEventId,
        threadLastEventId: widget.threadLastEventId,
      );
    } catch (e) {
      _showError('Failed to send GIF: $e');
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.keyV &&
          HardwareKeyboard.instance.isControlPressed) {
        _handlePaste();
      } else if (event.logicalKey == LogicalKeyboardKey.escape &&
          _editingEventId != null) {
        cancelEditing();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final hintText = widget.threadRootEventId != null
        ? 'Reply in thread...'
        : 'Message ${widget.room.getLocalizedDisplayname()}';

    return Container(
      padding: const EdgeInsets.all(12),
      color: AppColors.inputBackground,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_editingEventId != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: AppColors.inputField,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.edit, size: 14, color: Colors.white54),
                  const SizedBox(width: 8),
                  const Text(
                    'Editing message',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  const Spacer(),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: cancelEditing,
                      child: Text(
                        'Esc to cancel',
                        style: TextStyle(
                          color: Colors.grey.shade500,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
        children: [
          IconButton(
            mouseCursor: SystemMouseCursors.click,
            icon: const Icon(Icons.image, color: AppColors.textSecondary),
            onPressed: _pickAndSendImage,
            tooltip: 'Upload image',
            splashRadius: 20,
          ),
          IconButton(
            mouseCursor: SystemMouseCursors.click,
            icon: const Icon(Icons.gif_box, color: AppColors.textSecondary),
            onPressed: _openGifPicker,
            tooltip: 'Send GIF',
            splashRadius: 20,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Focus(
              onKeyEvent: _onKey,
              child: TextField(
                controller: controller,
                focusNode: _focusNode,
                onSubmitted: (_) => send(),
                decoration: InputDecoration(
                  hintText: hintText,
                  filled: true,
                  fillColor: AppColors.inputField,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          ],
          ),
        ],
      ),
    );
  }
}
