import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../main.dart';

void openImageLightbox(BuildContext context, String imageUrl) {
  Navigator.of(context).push(
    PageRouteBuilder(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black87,
      pageBuilder: (context, animation, secondaryAnimation) =>
          _ImageLightbox(imageUrl: imageUrl),
    ),
  );
}

class _ImageLightbox extends StatefulWidget {
  final String imageUrl;

  const _ImageLightbox({required this.imageUrl});

  @override
  State<_ImageLightbox> createState() => _ImageLightboxState();
}

class _ImageLightboxState extends State<_ImageLightbox> {
  double _scale = 1.0;
  Offset _offset = Offset.zero;
  Offset _panStart = Offset.zero;

  void _onScroll(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      setState(() {
        final delta = -event.scrollDelta.dy * 0.002;
        _scale = (_scale + delta * _scale).clamp(0.25, 10.0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onScroll,
      child: GestureDetector(
        onTap: () => Navigator.of(context).pop(),
        onPanStart: (details) => _panStart = details.globalPosition - _offset,
        onPanUpdate: (details) {
          setState(() {
            _offset = details.globalPosition - _panStart;
          });
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Center(
                child: Transform.translate(
                  offset: _offset,
                  child: Transform.scale(
                    scale: _scale,
                    child: CachedNetworkImage(
                      imageUrl: widget.imageUrl,
                      fit: BoxFit.contain,
                      placeholder: (context, url) => const Center(
                        child: CircularProgressIndicator(),
                      ),
                      errorWidget: (context, url, error) => const Icon(
                        Icons.broken_image,
                        color: AppColors.textSecondary,
                        size: 64,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 16,
                right: 16,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 28),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
