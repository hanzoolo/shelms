import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/services/storage_service.dart';
import 'package:shelms/services/subject_image.dart';

/// A real PNG of [w]×[h] pixels, drawn with dart:ui.
Future<Uint8List> makePng(int w, int h) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3366FF),
  );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<Size> sizeOf(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final size = Size(image.width.toDouble(), image.height.toDouble());
  image.dispose();
  codec.dispose();
  return size;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late StorageService storage;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('shelms_images');
    storage = StorageService(() async => Directory('${tmp.path}/support'));
  });
  tearDown(() => tmp.delete(recursive: true));

  group('shrinkToPng', () {
    test('shrinks so the short side is 256 px, keeping the shape', () async {
      final src = await File(
        '${tmp.path}/big.png',
      ).writeAsBytes(await makePng(1024, 768));
      final out = await shrinkToPng(src.path);
      expect(await sizeOf(out), const Size(341, 256));
    });

    test('small pictures are not enlarged', () async {
      final src = await File(
        '${tmp.path}/small.png',
      ).writeAsBytes(await makePng(100, 80));
      expect(await sizeOf(await shrinkToPng(src.path)), const Size(100, 80));
    });

    test('camera photos with an EXIF rotation come out upright', () async {
      // Stored landscape 400×200 (left red, right blue) with orientation 6
      // ("rotate 90° clockwise"), as phone cameras write: it must come out
      // portrait, red on top — not sideways and not squashed.
      final png = await shrinkToPng(
        'test/fixtures/exif_rotated.jpg',
        size: 100,
      );
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      final rgba = (await image.toByteData())!;
      int red(int x, int y) => rgba.getUint8((y * image.width + x) * 4);
      expect((image.width, image.height), (100, 200));
      expect(red(50, 5), greaterThan(200)); // top: red
      expect(red(50, 195), lessThan(50)); // bottom: blue
      image.dispose();
      codec.dispose();
    });

    test('a file that is not a picture is rejected', () async {
      final src = await File('${tmp.path}/notes.png').writeAsString('hello');
      expect(() => shrinkToPng(src.path), throwsA(isA<NotAnImage>()));
    });
  });

  group('SubjectImageService', () {
    late int cacheClears;
    SubjectImageService service(Future<Uint8List> Function(String) shrink) =>
        SubjectImageService(
          storage: storage,
          clearPickerCache: () async => cacheClears++,
          shrink: shrink,
        );
    setUp(() => cacheClears = 0);

    test(
      'stores the shrunk PNG under a new name; clears picker cache',
      () async {
        final name = await service(
          (_) async => Uint8List.fromList([1, 2, 3]),
        ).importPhoto('/picked/photo.jpg');
        expect(name, endsWith('.png'));
        final file = await storage.subjectImageFile(name);
        expect(await file.readAsBytes(), [1, 2, 3]);
        expect(cacheClears, 1);
      },
    );

    test('not a picture: nothing stored, cache still cleared', () async {
      await expectLater(
        service((_) async => throw NotAnImage()).importPhoto('/x'),
        throwsA(isA<NotAnImage>()),
      );
      expect(await storage.subjectImagesDir().then((d) => d.exists()), false);
      expect(cacheClears, 1);
    });

    test('delete removes files, ignores nulls and missing ones', () async {
      final a = await storage.writeSubjectImage([1]);
      await service((_) async => Uint8List(0)).delete([a, null, 'gone.png']);
      expect(await (await storage.subjectImageFile(a)).exists(), isFalse);
    });
  });

  test('startup cleanup also removes .tmp files in subject_images', () async {
    final dir = await storage.subjectImagesDir();
    await dir.create(recursive: true);
    await File('${dir.path}/half.png.tmp').writeAsString('x');
    final kept = await storage.writeSubjectImage([1]);
    expect(await storage.cleanupTmpFiles(), 1);
    expect(await (await storage.subjectImageFile(kept)).exists(), isTrue);
  });

  test('subject image names cannot leave the folder', () {
    expect(
      () => storage.subjectImageFile('../shelms.sqlite'),
      throwsArgumentError,
    );
  });
}
