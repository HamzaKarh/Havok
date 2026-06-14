import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../main.dart';

/// Shows a dialog that lets the user pan/zoom an image inside a circular crop
/// area, then returns the cropped image as PNG bytes.
///
/// Returns `null` if the user cancels.
Future<Uint8List?> showAvatarCropDialog(
  BuildContext context, {
  required String filePath,
}) {
  return showDialog<Uint8List>(
    context: context,
    barrierColor: Colors.black87,
    builder: (_) => _AvatarCropDialog(filePath: filePath),
  );
}

class _AvatarCropDialog extends StatefulWidget {
  final String filePath;

  const _AvatarCropDialog({required this.filePath});

  @override
  State<_AvatarCropDialog> createState() => _AvatarCropDialogState();
}

class _AvatarCropDialogState extends State<_AvatarCropDialog> {
  ui.Image? _image;
  bool _saving = false;

  static const double _cropSize = 300;
  static const int _outputSize = 512;
  static const double _minScale = 0.05;
  static const double _maxScale = 10.0;

  // The image is drawn at: screen = imageCoord * _scale + _offset
  double _scale = 1.0;
  Offset _offset = Offset.zero;

  // Gesture tracking
  Offset _panStart = Offset.zero;
  Offset _offsetAtPanStart = Offset.zero;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    final bytes = await File(widget.filePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    if (!mounted) return;
    final img = frame.image;
    final iw = img.width.toDouble();
    final ih = img.height.toDouble();

    // Fill crop area with the smaller dimension, center the larger one
    final scale = _cropSize / math.min(iw, ih);
    final offset = Offset(
      (_cropSize - iw * scale) / 2,
      (_cropSize - ih * scale) / 2,
    );

    setState(() {
      _image = img;
      _scale = scale;
      _offset = offset;
    });
  }

  void _onPanStart(DragStartDetails details) {
    _panStart = details.localPosition;
    _offsetAtPanStart = _offset;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() {
      _offset = _offsetAtPanStart + (details.localPosition - _panStart);
    });
  }

  void _zoom(double factor, Offset focalPoint) {
    setState(() {
      final newScale = (_scale * factor).clamp(_minScale, _maxScale);
      // Keep the point under the cursor fixed
      _offset = focalPoint - (focalPoint - _offset) * (newScale / _scale);
      _scale = newScale;
    });
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      // Scroll up = zoom in, scroll down = zoom out
      final factor = event.scrollDelta.dy < 0 ? 1.1 : 0.9;
      _zoom(factor, event.localPosition);
    }
  }

  Future<void> _crop() async {
    final image = _image;
    if (image == null) return;

    setState(() => _saving = true);

    try {
      // Convert viewport rect to image coordinates
      // screen = imageCoord * _scale + _offset
      // imageCoord = (screen - _offset) / _scale
      final srcLeft = -_offset.dx / _scale;
      final srcTop = -_offset.dy / _scale;
      final srcSize = _cropSize / _scale;
      final srcRect = Rect.fromLTWH(srcLeft, srcTop, srcSize, srcSize);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final outSize = _outputSize.toDouble();

      canvas.drawImageRect(
        image,
        srcRect,
        Rect.fromLTWH(0, 0, outSize, outSize),
        Paint()..filterQuality = FilterQuality.high,
      );

      final picture = recorder.endRecording();
      final rendered = await picture.toImage(_outputSize, _outputSize);
      final byteData =
          await rendered.toByteData(format: ui.ImageByteFormat.png);
      rendered.dispose();
      picture.dispose();

      if (byteData != null && mounted) {
        Navigator.pop(context, byteData.buffer.asUint8List());
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Crop failed: $e'), backgroundColor: Colors.red),
        );
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;

    return Dialog(
      backgroundColor: AppColors.deepBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: _cropSize + 48,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Crop Avatar',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              if (image == null)
                const SizedBox(
                  height: _cropSize,
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Listener(
                    onPointerSignal: _onPointerSignal,
                    child: GestureDetector(
                      onPanStart: _onPanStart,
                      onPanUpdate: _onPanUpdate,
                      child: ClipOval(
                        child: Container(
                          width: _cropSize,
                          height: _cropSize,
                          color: Colors.black,
                          child: CustomPaint(
                            size: const Size(_cropSize, _cropSize),
                            painter: _ImagePainter(
                              image: image,
                              offset: _offset,
                              scale: _scale,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Drag to reposition, scroll to zoom',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _saving ? null : _crop,
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Apply'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImagePainter extends CustomPainter {
  final ui.Image image;
  final Offset offset;
  final double scale;

  _ImagePainter({
    required this.image,
    required this.offset,
    required this.scale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, iw, ih),
      Rect.fromLTWH(offset.dx, offset.dy, iw * scale, ih * scale),
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(_ImagePainter old) =>
      old.offset != offset || old.scale != scale || old.image != image;
}
