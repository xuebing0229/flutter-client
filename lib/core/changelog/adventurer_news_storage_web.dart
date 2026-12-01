import '../web/web_platform_bridge.dart';
import 'adventurer_news_storage_common.dart';

class AdventurerNewsStorage {
  const AdventurerNewsStorage();

  static const _key = 'adventurers-guild.news.last-seen-build.v1';

  Future<int?> readLastSeen() async {
    return parseLastSeenBuild(webStorageGet(_key));
  }

  Future<void> writeLastSeen(int build) async {
    webStorageSet(_key, build.toString());
  }
}
