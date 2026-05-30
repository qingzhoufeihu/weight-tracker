import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 把用户选的餐食照片复制进 app 私有文档目录，返回持久化后的路径。
/// （image_picker 返回的是临时缓存路径，可能被系统清理，需自己留存。）
class PhotoStorage {
  static Future<String> saveMealPhoto(
      String srcPath, String date, String meal) async {
    final dir = await getApplicationDocumentsDirectory();
    final mealsDir = Directory(p.join(dir.path, 'meals'));
    if (!await mealsDir.exists()) {
      await mealsDir.create(recursive: true);
    }
    final ext = p.extension(srcPath);
    // 文件名带时间戳，避免覆盖时旧图缓存残留。
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final dest =
        p.join(mealsDir.path, '${date}_${meal}_$stamp${ext.isEmpty ? '.jpg' : ext}');
    await File(srcPath).copy(dest);
    return dest;
  }

  static Future<void> deleteIfExists(String? path) async {
    if (path == null) return;
    final f = File(path);
    if (await f.exists()) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }
}
