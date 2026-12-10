import 'dart:convert';
import 'dart:io';

import 'package:flutter_app/core/storage/windows_legacy_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late WindowsLegacyStorage storage;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('guild-storage-test-');
    storage = WindowsLegacyStorage(
      legacy: Directory('${root.path}/legacy'),
      current: Directory('${root.path}/current'),
    );
    await storage.legacy.create();
    await storage.current.create();
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  Future<File> write(Directory dir, String relative, String contents) async {
    final file = File('${dir.path}/$relative');
    await file.parent.create(recursive: true);
    return file.writeAsString(contents);
  }

  test('transfer keeps exactly one live profile and rebases managed paths', () async {
    await write(storage.legacy, 'account-state-v1.json', 'original-account');
    final image = await write(storage.legacy, 'desktop-pet/presets/a.png', 'image');
    final external = File('${root.path}/user-export.png').path;
    await write(storage.legacy, 'desktop-pet/config.json',
      jsonEncode({'imageA': image.path, 'imageB': external}));
    await write(storage.legacy, 'syncthing-config/config.xml',
      '<configuration><folder path="${storage.legacy.path}/accounts/a"/></configuration>');
    await write(storage.legacy, 'adventurer-news-last-seen-build-v1.txt', '274');

    await storage.transfer(ensureIdle: () async {}, internal: true);

    expect(await storage.legacy.exists(), isFalse);
    expect(await storage.choiceFile.readAsString(), 'transferred\n');
    expect(await File('${storage.current.path}/account-state-v1.json').readAsString(),
        'original-account');
    expect(await File('${storage.backup.path}/account-state-v1.json').readAsString(),
        'original-account');
    final config = jsonDecode(await File('${storage.current.path}/desktop-pet/config.json')
        .readAsString()) as Map<String, dynamic>;
    expect(config['imageA'], '${storage.current.absolute.path}/desktop-pet/presets/a.png');
    expect(config['imageB'], external);
    expect(await File('${storage.current.path}/syncthing-config/config.xml').readAsString(),
        contains('${storage.current.absolute.path}/accounts/a'));
    expect(await File('${storage.current.path}/adventurer-news-last-seen-build-v1.txt').exists(),
        isFalse);
    expect(await File('${storage.backup.path}/desktop-pet/presets/a.png').readAsString(), 'image');
  });

  test('single registered edition migrates without asking', () async {
    await write(storage.legacy, 'fixture.txt', 'old');
    expect(await storage.prepare(
      soleInstalledEdition: () async => true,
      ensureIdle: () async {},
      internal: true,
    ), isFalse);
    expect(await storage.choiceFile.readAsString(), 'transferred\n');
    expect(await File('${storage.current.path}/fixture.txt').readAsString(), 'old');
    expect(await File('${storage.backup.path}/fixture.txt').readAsString(), 'old');
  });

  test('two editions or unknown ownership never migrate automatically', () async {
    await write(storage.legacy, 'fixture.txt', 'old');
    expect(await storage.prepare(
      soleInstalledEdition: () async => false,
      ensureIdle: () async => throw StateError('must not migrate'),
      internal: false,
    ), isTrue);
    expect(await storage.choiceFile.exists(), isFalse);
    expect(await File('${storage.legacy.path}/fixture.txt').readAsString(), 'old');
  });

  test('existing private data always requires a choice', () async {
    await write(storage.legacy, 'fixture.txt', 'old');
    await write(storage.current, 'fixture.txt', 'private');
    expect(await storage.prepare(
      soleInstalledEdition: () async => true,
      ensureIdle: () async => throw StateError('must not migrate'),
      internal: true,
    ), isTrue);
    expect(await File('${storage.current.path}/fixture.txt').readAsString(), 'private');
  });

  test('fresh or already migrated edition does not ask again', () async {
    expect(await storage.prepare(
      soleInstalledEdition: () async => throw StateError('unneeded registry lookup'),
      ensureIdle: () async {},
      internal: true,
    ), isFalse);
    await write(storage.legacy, 'fixture.txt', 'new legacy data');
    expect(await storage.prepare(
      soleInstalledEdition: () async => throw StateError('unneeded registry lookup'),
      ensureIdle: () async {},
      internal: true,
    ), isFalse);
    expect(await storage.choiceFile.readAsString(), 'independent\n');
    expect(await storage.legacy.exists(), isTrue);
  });

  test('independent choice never reads or removes legacy data', () async {
    await write(storage.legacy, 'account-state-v1.json', 'old');
    await storage.keepIndependent();
    expect(await storage.choiceFile.readAsString(), 'independent\n');
    expect(await File('${storage.legacy.path}/account-state-v1.json').readAsString(), 'old');
  });

  test('never overwrites existing private data', () async {
    await write(storage.legacy, 'account-state-v1.json', 'old');
    await write(storage.current, 'account-state-v1.json', 'private');
    await expectLater(storage.transfer(ensureIdle: () async {}, internal: false),
        throwsStateError);
    expect(await File('${storage.current.path}/account-state-v1.json').readAsString(), 'private');
    expect(await File('${storage.legacy.path}/account-state-v1.json').readAsString(), 'old');
  });

  test('failure before commit keeps original and removes staging', () async {
    await write(storage.legacy, 'desktop-pet/config.json', 'broken json');
    await expectLater(storage.transfer(ensureIdle: () async {}, internal: true),
        throwsFormatException);
    expect(await storage.legacy.exists(), isTrue);
    expect(await storage.staging.exists(), isFalse);
    expect(await storage.backup.exists(), isFalse);
    expect(await storage.choiceFile.exists(), isFalse);
  });

  test('never deletes the sole surviving interrupted migration copy', () async {
    await storage.legacy.delete();
    await write(storage.staging, 'account-state-v1.json', 'only copy');
    await expectLater(storage.recoverInterruptedTransfer(), throwsStateError);
    expect(await File('${storage.staging.path}/account-state-v1.json').readAsString(), 'only copy');
  });

  test('interrupted rename restores the original directory without overwriting', () async {
    await write(storage.legacy, 'account-state-v1.json', 'old');
    await storage.legacy.rename(storage.backup.path);
    await storage.staging.create();
    await storage.recoverInterruptedTransfer();
    expect(await File('${storage.legacy.path}/account-state-v1.json').readAsString(), 'old');
    expect(await storage.staging.exists(), isFalse);
    expect(await storage.backup.exists(), isFalse);
  });
}
