import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum PhotoQuality { hemat, standar, hd }
enum PhotoFilter { normal, bw, hangat }

extension PhotoQualityX on PhotoQuality {
  String get label => switch (this) {
        PhotoQuality.hemat => 'Hemat',
        PhotoQuality.standar => 'Standar',
        PhotoQuality.hd => 'HD',
      };

  int get width => switch (this) {
        PhotoQuality.hemat => 1280,
        PhotoQuality.standar => 1920,
        PhotoQuality.hd => 3000,
      };

  int get jpegQuality => switch (this) {
        PhotoQuality.hemat => 70,
        PhotoQuality.standar => 85,
        PhotoQuality.hd => 92,
      };
}

extension PhotoFilterX on PhotoFilter {
  String get label => switch (this) {
        PhotoFilter.normal => 'Normal',
        PhotoFilter.bw => 'Hitam Putih',
        PhotoFilter.hangat => 'Hangat',
      };
}

/// Dijalankan di isolate terpisah supaya UI tidak macet.
Uint8List _processImage(Map<String, dynamic> a) {
  final src = a['bytes'] as Uint8List;
  var im = img.decodeJpg(src);
  if (im == null) return src;

  final filter = PhotoFilter.values[a['filter'] as int];
  if (filter == PhotoFilter.bw) {
    im = img.grayscale(im);
  } else if (filter == PhotoFilter.hangat) {
    for (final px in im) {
      px.r = (px.r * 1.1).clamp(0, 255);
      px.b = (px.b * 0.9).clamp(0, 255);
    }
  }

  if (a['watermark'] as bool) {
    final text = a['text'] as String;
    final x = im.width - text.length * 16 - 30;
    final y = im.height - 60;
    img.drawString(im, text,
        font: img.arial24, x: x + 2, y: y + 2, color: img.ColorRgb8(0, 0, 0));
    img.drawString(im, text,
        font: img.arial24, x: x, y: y, color: img.ColorRgb8(255, 255, 255));
  }

  return Uint8List.fromList(img.encodeJpg(im, quality: 92));
}

class PhotoStore {
  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'VexCam'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static String _newName(String ext) =>
      'VEX_${DateTime.now().millisecondsSinceEpoch}.$ext';

  static Future<void> _safeDelete(String path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Kompres sesuai kualitas, lalu beri filter dan watermark, lalu simpan.
  static Future<File> savePhoto(
    String rawPath, {
    required PhotoQuality quality,
    required PhotoFilter filter,
    required bool watermark,
    required String text,
  }) async {
    final dir = await _dir();
    final target = p.join(dir.path, _newName('jpg'));

    final compressed = await FlutterImageCompress.compressWithFile(
      rawPath,
      minWidth: quality.width,
      minHeight: (quality.width * 9 / 16).round(),
      quality: quality.jpegQuality,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    final bytes = compressed ?? await File(rawPath).readAsBytes();

    final processed = await compute(_processImage, <String, dynamic>{
      'bytes': bytes,
      'filter': filter.index,
      'watermark': watermark,
      'text': text,
    });

    final f = await File(target).writeAsBytes(processed);
    await _safeDelete(rawPath);
    return f;
  }

  static Future<File> saveVideo(String rawPath) async {
    final dir = await _dir();
    final target = p.join(dir.path, _newName('mp4'));
    final f = await File(rawPath).copy(target);
    await _safeDelete(rawPath);
    return f;
  }

  static Future<File> saveBytes(List<int> bytes) async {
    final dir = await _dir();
    final f = File(p.join(dir.path, _newName('jpg')));
    return f.writeAsBytes(bytes);
  }

  static Future<List<File>> list() async {
    final dir = await _dir();
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jpg') || f.path.endsWith('.mp4'))
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static Future<void> delete(File f) async {
    if (await f.exists()) await f.delete();
  }
}
