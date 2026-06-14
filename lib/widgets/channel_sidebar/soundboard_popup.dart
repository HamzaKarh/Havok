import 'dart:io';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../controllers/voice_controller.dart';
import '../../main.dart';
import '../../services/soundboard_service.dart';
import '../../utils/audio_trim.dart';
import 'sound_trim_dialog.dart';

class SoundboardPopup extends StatefulWidget {
  final VoiceController voiceController;

  const SoundboardPopup({
    super.key,
    required this.voiceController,
  });

  /// Show as a popup bubble anchored above [anchorContext]'s widget.
  /// Dismisses on tap-outside or Esc. Implemented as a [PopupRoute] (not a
  /// raw OverlayEntry) so dialogs pushed afterwards stack above the popup
  /// instead of behind it.
  static void show(
    BuildContext anchorContext,
    VoiceController voiceController,
  ) {
    final anchorBox = anchorContext.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(anchorContext).context.findRenderObject() as RenderBox?;
    if (anchorBox == null || overlay == null) return;

    final anchorTopLeft = anchorBox.localToGlobal(
      Offset.zero,
      ancestor: overlay,
    );
    final anchorRect = anchorTopLeft & anchorBox.size;
    final screen = overlay.size;

    const popupWidth = 460.0;
    const popupMaxHeight = 380.0;
    const gap = 8.0;

    double left = anchorRect.left;
    if (left + popupWidth > screen.width - 8) {
      left = screen.width - popupWidth - 8;
    }
    if (left < 8) left = 8;
    final bottom = screen.height - anchorRect.top + gap;

    Navigator.of(anchorContext, rootNavigator: true).push(
      _SoundboardPopupRoute(
        voiceController: voiceController,
        left: left,
        bottom: bottom,
        width: popupWidth,
        maxHeight: popupMaxHeight,
      ),
    );
  }

  @override
  State<SoundboardPopup> createState() => _SoundboardPopupState();
}

class _SoundboardPopupState extends State<SoundboardPopup> {
  bool _busy = false;
  bool? _ffmpegOk;

  @override
  void initState() {
    super.initState();
    SoundboardService.instance.load();
    SoundboardService.instance.addListener(_onChanged);
    widget.voiceController.addListener(_onChanged);
    AudioTrim.toolsAvailable().then((ok) {
      if (mounted) setState(() => _ffmpegOk = ok);
    });
  }

  @override
  void dispose() {
    SoundboardService.instance.removeListener(_onChanged);
    widget.voiceController.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _pickAndAdd() async {
    if (_busy || _ffmpegOk == false) return;
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    final path = picked.files.single.path;
    if (path == null) return;

    if (!mounted) return;
    final trim = await showDialog<SoundTrimResult>(
      context: context,
      useRootNavigator: true,
      builder: (_) => SoundTrimDialog(sourcePath: path),
    );
    if (trim == null) return;

    if (!mounted) return;
    final meta = await _showSoundMetadataDialog(
      initialTitle: p.basenameWithoutExtension(path),
      initialEmoji: null,
    );
    if (meta == null) return;

    // Do NOT gate the actual import on `mounted` — the popup overlay may
    // already be torn down (the showDialog/overlay interaction can dispose
    // this State). The SoundboardService is a singleton; adding the sound
    // succeeds regardless. We only guard the popup-local UI work (setState).
    if (mounted) setState(() => _busy = true);
    try {
      await SoundboardService.instance.addSound(
        File(path),
        displayName: meta.title,
        emoji: meta.emoji,
        startSec: trim.startSec,
        endSec: trim.endSec,
        sourceDurationSec: trim.sourceDurationSec,
      );
    } on AudioTrimException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not import sound: ${e.message}'),
          backgroundColor: Colors.red,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not import sound: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDelete(SoundboardEntry entry) async {
    // Use the root navigator so the dialog renders above the overlay popup
    // regardless of which overlay the popup lives in, and use the dialog
    // builder's own context for Navigator.pop so it can't go defunct if
    // the popup state happens to be torn down while the dialog is open.
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.sidebar,
        title: const Text(
          'Delete sound?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Remove "${entry.displayName}" from your soundboard?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            style: kClickCursorStyle,
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: kClickCursorStyle.copyWith(
              backgroundColor: const WidgetStatePropertyAll(Colors.red),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await SoundboardService.instance.removeSound(entry.id);
    }
  }

  Future<void> _edit(SoundboardEntry entry) async {
    final meta = await _showSoundMetadataDialog(
      initialTitle: entry.displayName,
      initialEmoji: entry.emoji,
    );
    if (meta == null) return;
    await SoundboardService.instance.editSound(
      entry.id,
      newName: meta.title,
      newEmoji: meta.emoji ?? '',
    );
  }

  Future<_SoundMeta?> _showSoundMetadataDialog({
    required String initialTitle,
    required String? initialEmoji,
  }) {
    return showDialog<_SoundMeta>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _SoundMetadataDialog(
        initialTitle: initialTitle,
        initialEmoji: initialEmoji,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sounds = SoundboardService.instance.sounds;
    final playingId = widget.voiceController.playingSound?.id;

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.sidebar,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.background, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.graphic_eq_rounded,
                    size: 16,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Soundboard',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: AppColors.background, height: 1),
            if (_ffmpegOk == false) const _FfmpegMissingBanner(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: GridView.count(
                  crossAxisCount: 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  // Wide, low tiles: emoji + title sit side-by-side.
                  childAspectRatio: 2.6,
                  children: [
                    _AddTile(
                      busy: _busy,
                      enabled: _ffmpegOk != false,
                      onTap: _pickAndAdd,
                    ),
                    for (final s in sounds)
                      _SoundTile(
                        entry: s,
                        playing: s.id == playingId,
                        enabled: _ffmpegOk != false,
                        onTap: () => widget.voiceController.playSound(s),
                        onEdit: () => _edit(s),
                        onDelete: () => _confirmDelete(s),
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
}

class _SoundMeta {
  final String title;
  final String? emoji;
  const _SoundMeta(this.title, this.emoji);
}

class _SoundMetadataDialog extends StatefulWidget {
  final String initialTitle;
  final String? initialEmoji;

  const _SoundMetadataDialog({
    required this.initialTitle,
    required this.initialEmoji,
  });

  @override
  State<_SoundMetadataDialog> createState() => _SoundMetadataDialogState();
}

class _SoundMetadataDialogState extends State<_SoundMetadataDialog> {
  late final TextEditingController _titleCtl;
  String? _emoji;
  bool _pickerOpen = false;

  @override
  void initState() {
    super.initState();
    _titleCtl = TextEditingController(text: widget.initialTitle);
    _emoji = widget.initialEmoji;
  }

  @override
  void dispose() {
    _titleCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.sidebar,
      title: const Text(
        'Sound details',
        style: TextStyle(color: Colors.white),
      ),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => setState(() => _pickerOpen = !_pickerOpen),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.inputField,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _pickerOpen
                              ? AppColors.accent
                              : Colors.transparent,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          _emoji ?? kDefaultSoundEmoji,
                          style: const TextStyle(fontSize: 24),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _titleCtl,
                    autofocus: true,
                    maxLength: 40,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: 'Title',
                      hintStyle: TextStyle(color: Colors.white38),
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
            if (_pickerOpen)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: SizedBox(
                  height: 260,
                  child: EmojiPicker(
                    onEmojiSelected: (_, emoji) {
                      setState(() {
                        _emoji = emoji.emoji;
                        _pickerOpen = false;
                      });
                    },
                    config: Config(
                      height: 260,
                      emojiViewConfig: const EmojiViewConfig(
                        columns: 8,
                        emojiSizeMax: 22,
                        backgroundColor: AppColors.cardBackground,
                      ),
                      categoryViewConfig: const CategoryViewConfig(
                        backgroundColor: AppColors.cardBackground,
                        indicatorColor: AppColors.accent,
                        iconColorSelected: AppColors.accent,
                      ),
                      bottomActionBarConfig: const BottomActionBarConfig(
                        backgroundColor: AppColors.cardBackground,
                        buttonColor: AppColors.cardBackground,
                        buttonIconColor: Colors.white,
                      ),
                      searchViewConfig: const SearchViewConfig(
                        backgroundColor: AppColors.cardBackground,
                        buttonIconColor: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: kClickCursorStyle,
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: kClickCursorStyle,
          onPressed: () {
            final title = _titleCtl.text.trim();
            if (title.isEmpty) return;
            Navigator.pop(context, _SoundMeta(title, _emoji));
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _AddTile extends StatelessWidget {
  final bool busy;
  final bool enabled;
  final VoidCallback onTap;

  const _AddTile({
    required this.busy,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dim = !enabled;
    return _TileBase(
      onTap: (busy || !enabled) ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: busy
            ? const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add,
                    color: dim ? Colors.grey.shade600 : Colors.grey.shade300,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Upload',
                    style: TextStyle(
                      color: dim ? Colors.grey.shade600 : Colors.grey.shade300,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _SoundTile extends StatefulWidget {
  final SoundboardEntry entry;
  final bool playing;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _SoundTile({
    required this.entry,
    required this.playing,
    required this.enabled,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_SoundTile> createState() => _SoundTileState();
}

class _SoundTileState extends State<_SoundTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: _TileBase(
        onTap: widget.enabled ? widget.onTap : null,
        highlight: widget.playing,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
          child: Row(
            children: [
              Text(
                widget.entry.displayEmoji,
                style: const TextStyle(fontSize: 18),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.entry.displayName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_hover) ...[
                _TileActionButton(
                  icon: Icons.edit_rounded,
                  tooltip: 'Edit',
                  onTap: widget.onEdit,
                ),
                _TileActionButton(
                  icon: Icons.delete_rounded,
                  tooltip: 'Delete',
                  danger: true,
                  onTap: widget.onDelete,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TileActionButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool danger;

  const _TileActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.danger = false,
  });

  @override
  State<_TileActionButton> createState() => _TileActionButtonState();
}

class _TileActionButtonState extends State<_TileActionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final base = widget.danger ? Colors.red.shade400 : Colors.grey.shade300;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: _hover
                  ? base.withValues(alpha: 0.15)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(widget.icon, size: 13, color: base),
          ),
        ),
      ),
    );
  }
}

class _FfmpegMissingBanner extends StatelessWidget {
  const _FfmpegMissingBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      color: Colors.red.withValues(alpha: 0.15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Colors.redAccent,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'ffmpeg not found. Soundboard import and playback are '
              'disabled. Reinstall Havok or install ffmpeg from your '
              'system package manager.',
              style: TextStyle(
                color: Colors.red.shade100,
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TileBase extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool highlight;

  const _TileBase({
    required this.child,
    required this.onTap,
    this.highlight = false,
  });

  @override
  State<_TileBase> createState() => _TileBaseState();
}

class _TileBaseState extends State<_TileBase> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: widget.highlight
                ? AppColors.accent.withValues(alpha: 0.18)
                : _hover
                    ? AppColors.hoverBackground
                    : AppColors.cardBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: widget.highlight
                  ? AppColors.accent
                  : Colors.transparent,
              width: 1,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Modal-route wrapper around the soundboard popup. Pushing this as a route
/// (instead of inserting an OverlayEntry directly) means dialogs pushed
/// afterwards land above the popup in the navigator stack — solving the
/// "delete confirmation appears behind the popup" z-order bug.
class _SoundboardPopupRoute extends PopupRoute<void> {
  final VoiceController voiceController;
  final double left;
  final double bottom;
  final double width;
  final double maxHeight;

  _SoundboardPopupRoute({
    required this.voiceController,
    required this.left,
    required this.bottom,
    required this.width,
    required this.maxHeight,
  });

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss soundboard';

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Stack(
      children: [
        Positioned(
          left: left,
          bottom: bottom,
          width: width,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SoundboardPopup(voiceController: voiceController),
          ),
        ),
      ],
    );
  }
}
