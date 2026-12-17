import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

/// The album art, heavily blurred and darkened behind everything.
///
/// The blur is done once into a tiny image which is then stretched to fill
/// the screen, so drawing it costs almost nothing, even mid-animation.
class ArtworkBackdrop extends StatefulWidget {
  final String? artUrl;
  final Color tint;

  const ArtworkBackdrop({super.key, required this.artUrl, required this.tint});

  @override
  State<ArtworkBackdrop> createState() => _ArtworkBackdropState();
}

class _ArtworkBackdropState extends State<ArtworkBackdrop> {
  static const _size = 48;
  ui.Image? _blurred;
  String? _loadedUrl;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _load(widget.artUrl);
  }

  @override
  void didUpdateWidget(ArtworkBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.artUrl != oldWidget.artUrl) _load(widget.artUrl);
  }

  void _load(String? url) {
    _stopListening();
    if (url == null || url.isEmpty) return;
    final stream = ResizeImage(
      CachedNetworkImageProvider(url),
      width: 96,
    ).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) async {
      final blurred = await _blur(
        info.image,
        letterboxed: isLetterboxedThumbnail(url),
      );
      info.dispose();
      if (!mounted || widget.artUrl != url) {
        blurred.dispose();
        return;
      }
      setState(() {
        _blurred = blurred;
        _loadedUrl = url;
      });
    }, onError: (_, _) {});
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  Future<ui.Image> _blur(ui.Image src, {required bool letterboxed}) {
    final w = src.width.toDouble(), h = src.height.toDouble();
    // Square crop from the centre; also trims YouTube thumbnails' black bars
    final side = letterboxed ? h * 3 / 4 : math.min(w, h);
    final srcRect = Rect.fromCenter(
      center: Offset(w / 2, h / 2),
      width: side,
      height: side,
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      src,
      srcRect,
      Rect.fromLTWH(0, 0, _size.toDouble(), _size.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 5,
          sigmaY: 5,
          tileMode: TileMode.mirror,
        ),
    );
    return recorder.endRecording().toImage(_size, _size);
  }

  void _stopListening() {
    if (_stream != null && _listener != null)
      _stream!.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stopListening();
    // The image may still be on screen in the crossfade; let it be collected
    _blurred = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Color.alphaBlend(
              widget.tint.withOpacity(0.3),
              AppConstants.background,
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 900),
            child: _blurred == null
                ? const SizedBox.expand()
                : RawImage(
                    key: ValueKey(_loadedUrl),
                    image: _blurred,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    filterQuality: FilterQuality.medium,
                  ),
          ),
          // Scrim keeps text readable over bright covers
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withOpacity(0.45),
                  Colors.black.withOpacity(0.65),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
