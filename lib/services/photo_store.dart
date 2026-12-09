import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class PhotoStore {
  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'VexCam'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static String _newName() =>
      'VEX_${DateTime.now().millisecondsSinceEpoch}.jpg';

  static Future<void> _safeDelete(String path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Kompres foto ke JPEG HD (minimal 1920x1080, kualitas 88) lalu simpan.
  static Future<File> saveCompressed(String rawPath) async {
    final dir = await _dir();
    final target = p.join(dir.path, _newName());

    final out = await FlutterImageCompress.compressAndGetFile(
      rawPath,
      target,
      quality: 88,
      minWidth: 1920,
      minHeight: 1080,
      format: CompressFormat.jpeg,
      keepExif: false,
    );

    if (out == null) {
      final copied = await File(rawPath).copy(target);
      await _safeDelete(rawPath);
      return copied;
    }
    await _safeDelete(rawPath);
    return File(out.path);
  }

  static Future<File> saveBytes(List<int> bytes) async {
    final dir = await _dir();
    final f = File(p.join(dir.path, _newName()));
    return f.writeAsBytes(bytes);
  }

  static Future<List<File>> list() async {
    final dir = await _dir();
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jpg'))
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static Future<void> delete(File f) async {
    if (await f.exists()) await f.delete();
  }
}
