import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_app/core/portability/backup_archive_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ArchiveFile file(String name) {
    final bytes = utf8.encode('test');
    return ArchiveFile(name, bytes.length, bytes);
  }

  test('archive index accepts only the manifest and supported assets', () {
    final archive = Archive()
      ..addFile(file('backup.json'))
      ..addFile(file('assets/order-reference-images/order/ref.png'));
    final index = indexBackupArchive(archive);
    expect(index.manifest.name, 'backup.json');
    expect(index.referencePaths, {'assets/order-reference-images/order/ref.png'});
  });

  test('archive index rejects unsafe paths and unknown files', () {
    for (final path in ['../backup.json', 'other.txt', 'assets/order-reference-images/../ref.png']) {
      final archive = Archive()
        ..addFile(file('backup.json'))
        ..addFile(file(path));
      expect(() => indexBackupArchive(archive), throwsFormatException);
    }
  });
}
