import 'dart:io';

import 'package:flutter_app/core/storage/directory_copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('copies nested contents and empty directories without removing existing files', () async {
    final root = await Directory.systemTemp.createTemp('directory-copy-');
    addTearDown(() => root.delete(recursive: true));
    final source = Directory('${root.path}/source');
    final target = Directory('${root.path}/target');
    await Directory('${source.path}/nested/empty').create(recursive: true);
    await File('${source.path}/nested/data.json').writeAsString('test');
    await target.create();
    await File('${target.path}/keep.txt').writeAsString('keep');
    await copyDirectoryContents(source, target);
    expect(await File('${target.path}/nested/data.json').readAsString(), 'test');
    expect(await Directory('${target.path}/nested/empty').exists(), isTrue);
    expect(await File('${target.path}/keep.txt').readAsString(), 'keep');
  });
}
