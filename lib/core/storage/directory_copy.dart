import 'dart:io';

Future<void> copyDirectoryContents(
  Directory source,
  Directory destination,
) async {
  await destination.create(recursive: true);
  await for (final entity in source.list(followLinks: false)) {
    final name = entity.uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .last;
    if (entity is File) {
      await entity.copy(
        '${destination.path}${Platform.pathSeparator}$name',
      );
    } else if (entity is Directory) {
      await copyDirectoryContents(
        entity,
        Directory(
          '${destination.path}${Platform.pathSeparator}$name',
        ),
      );
    }
  }
}
