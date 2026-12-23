import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'storage_service.dart';

/// Thrown when the picked file can't be read as a picture.
class NotAnImage implements Exception {}

/// Turns a photo the student picked into a subject's display image (D27):
/// decode → shrink so the short side is [size] px → save as PNG in app
/// storage. The student's original photo is only read, never changed.
///
/// Shrinking keeps storage small (a phone photo can be 5–10 MB; the badge
/// needs ~100 KB) and doubles as validation: a file that won't decode is
/// rejected with [NotAnImage].
class SubjectImageService {
  SubjectImageService({
    required this.storage,
    required this.clearPickerCache,
    this.shrink = shrinkToPng,
  });

  final StorageService storage;
  final Future<void> Function() clearPickerCache;

  /// `shrinkToPng` in the app; a fake in unit tests.
  final Future<Uint8List> Function(String path) shrink;

  /// Returns the new stored filename. Throws [NotAnImage] or a file error.
  Future<String> importPhoto(String sourcePath) async {
    try {
      final png = await shrink(sourcePath);
      return await storage.writeSubjectImage(png);
    } finally {
      try {
        await clearPickerCache(); // the picker's temporary copy only
      } catch (_) {}
    }
  }

  Future<void> delete(Iterable<String?> filenames) =>
      storage.deleteSubjectImages(filenames);
}

/// Decodes the image at [path] and re-encodes it as a PNG whose shorter
/// side is at most [size] pixels (aspect ratio kept; the badge crops it to
/// a square when shown). Uses Flutter's built-in decoder, no extra package.
Future<Uint8List> shrinkToPng(String path, {int size = 256}) async {
  final bytes = await File(path).readAsBytes();
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width, h = descriptor.height;
    final scale = size / (w < h ? w : h);
    codec = await descriptor.instantiateCodec(
      targetWidth: scale < 1 ? (w * scale).round() : w,
      targetHeight: scale < 1 ? (h * scale).round() : h,
    );
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw NotAnImage();
    return png.buffer.asUint8List();
  } on NotAnImage {
    rethrow;
  } catch (_) {
    throw NotAnImage();
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
