import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../storage/atomic_file.dart';
import 'adventurer_news_storage_common.dart';

class AdventurerNewsStorage {
  const AdventurerNewsStorage();

  static const _fileName = 'adventurer-news-last-seen-build-v1.txt';

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<int?> readLastSeen() async {
    final file = await _file();
    if (!await file.exists()) return null;
    return parseLastSeenBuild(await file.readAsString());
  }

  Future<void> writeLastSeen(int build) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    await atomicWriteString(file, build.toString());
  }
}
