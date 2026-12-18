import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Keeps shop photos in the app's documents folder. The picker hands back a
/// temp file that the OS may clear, so we copy it somewhere permanent.
class PhotoStore {
  PhotoStore(this._dir);

  final Directory _dir;

  static Future<PhotoStore> open() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'photos'));
    await dir.create(recursive: true);
    return PhotoStore(dir);
  }

  /// Copies [sourcePath] into the store and returns the stored file name.
  Future<String> save(String sourcePath, String visitId) async {
    final name = '$visitId${p.extension(sourcePath).toLowerCase()}';
    await File(sourcePath).copy(p.join(_dir.path, name));
    return name;
  }

  File fileFor(String name) => File(p.join(_dir.path, name));
}
