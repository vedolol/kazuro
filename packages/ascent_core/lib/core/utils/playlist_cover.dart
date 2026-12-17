import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as img;

/// Picks an image and returns a small square JPEG data URI.
///
/// The image is kept as a data URI so it travels with the playlist when the
/// library syncs to another device, without depending on a local file path.
Future<String?> pickPlaylistCover() async {
  final file = await FilePicker.pickFile(type: FileType.image);
  if (file == null) return null;
  final bytes = await file.readAsBytes();

  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final side = decoded.width < decoded.height ? decoded.width : decoded.height;
  final square = img.copyCrop(
    decoded,
    x: (decoded.width - side) ~/ 2,
    y: (decoded.height - side) ~/ 2,
    width: side,
    height: side,
  );
  final resized = img.copyResize(
    square,
    width: 512,
    height: 512,
    interpolation: img.Interpolation.average,
  );
  final jpeg = img.encodeJpg(resized, quality: 82);
  return 'data:image/jpeg;base64,${base64Encode(jpeg)}';
}
