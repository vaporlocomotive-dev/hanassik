import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanassik/attachment_fs_io.dart';
import 'package:hanassik/attachment_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('isPathWithinDirectory', () {
    test('rejects sibling directory prefix bypass attempts', () {
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache_evil/file.txt'),
        isFalse,
      );
      expect(
        isPathWithinDirectory('/tmp/cache/', '/tmp/cache_evil/file.txt'),
        isFalse,
      );
      expect(
        isPathWithinDirectory(
          '/data/user/0/com.hanassik.hanassik/cache/file_picker',
          '/data/user/0/com.hanassik.hanassik/cache/file_picker_evil/pwn.txt',
        ),
        isFalse,
      );
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache/../cache_evil/file'),
        isFalse,
      );
      expect(
        isPathWithinDirectory(
          '/tmp/cache',
          '/tmp/cache/sub/../../cache_evil/file',
        ),
        isFalse,
      );
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache/../../../etc/passwd'),
        isFalse,
      );
      expect(
        isPathWithinDirectory(r'C:\tmp\cache', r'C:\tmp\cache_evil\file.txt'),
        isFalse,
      );
      expect(
        isPathWithinDirectory(r'C:\tmp\cache', r'D:\tmp\cache\file.txt'),
        isFalse,
      );
    });

    test('rejects equal root by default and invalid or relative paths', () {
      expect(isPathWithinDirectory('/tmp/cache', '/tmp/cache'), isFalse);
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache', allowEqual: true),
        isTrue,
      );
      expect(isPathWithinDirectory('/tmp/cache', 'cache/file.txt'), isFalse);
      expect(
        isPathWithinDirectory('tmp/cache', '/tmp/cache/file.txt'),
        isFalse,
      );
      expect(isPathWithinDirectory('', '/tmp/cache/file.txt'), isFalse);
      expect(isPathWithinDirectory('/tmp/cache', ''), isFalse);
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache/bad\u0000.txt'),
        isFalse,
      );
      expect(
        isPathWithinDirectory('/tmp/cache', '//tmp/cache/file.txt'),
        isFalse,
      );
    });

    test('allows canonical paths strictly inside root directory', () {
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache/file.txt'),
        isTrue,
      );
      expect(
        isPathWithinDirectory('/tmp/cache/', '/tmp/cache/12345/photo.png'),
        isTrue,
      );
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache/sub/../ok.txt'),
        isTrue,
      );
      expect(
        isPathWithinDirectory('/tmp/cache', '/tmp/cache/./nested/a.pdf'),
        isTrue,
      );
      expect(
        isPathWithinDirectory(r'C:\tmp\cache', r'c:\tmp\cache\sub\file.txt'),
        isTrue,
      );
    });
  });

  group('filesystem boundary and temp cleanup', () {
    late Directory tempBase;
    late Directory pickerDir;
    late Directory siblingDir;

    setUp(() {
      tempBase = Directory.systemTemp.createTempSync('hanassik_guard_test_');
      pickerDir = Directory('${tempBase.path}/file_picker')..createSync();
      siblingDir = Directory('${tempBase.path}/file_picker_evil')..createSync();
    });

    tearDown(() {
      if (tempBase.existsSync()) {
        tempBase.deleteSync(recursive: true);
      }
    });

    test('enforces directory boundary on real paths and traversal', () {
      final subDir = Directory('${pickerDir.path}/1001')..createSync();
      final insideFile = File('${subDir.path}/ok.txt')..writeAsStringSync('ok');
      final siblingFile = File('${siblingDir.path}/evil.txt')
        ..writeAsStringSync('evil');

      expect(
        isFilePathWithinDirectory(pickerDir.path, insideFile.path),
        isTrue,
      );
      expect(
        isFilePathWithinDirectory(pickerDir.path, siblingFile.path),
        isFalse,
      );
      expect(
        isFilePathWithinDirectory(
          pickerDir.path,
          '${subDir.path}/../../file_picker_evil/evil.txt',
        ),
        isFalse,
      );
    });

    test('rejects symlinks escaping to sibling directory', () {
      final siblingFile = File('${siblingDir.path}/secret.txt')
        ..writeAsStringSync('secret');
      final escapeLink = Link('${pickerDir.path}/escape.txt');
      final danglingLink = Link('${pickerDir.path}/dangling.txt');
      try {
        escapeLink.createSync(siblingFile.path);
        danglingLink.createSync('${siblingDir.path}/missing.txt');
      } on FileSystemException catch (error) {
        markTestSkipped('Symlink creation unavailable: ${error.message}');
        return;
      }

      expect(
        isFilePathWithinDirectory(pickerDir.path, escapeLink.path),
        isFalse,
      );
      expect(
        isFilePathWithinDirectory(pickerDir.path, danglingLink.path),
        isFalse,
      );
      expect(
        deleteTemporaryFileWithinRoot(pickerDir.path, escapeLink.path),
        isFalse,
      );
      expect(siblingFile.existsSync(), isTrue);
    });

    test('deletes only files inside root and prunes empty temp subdirectory',
        () {
      final subDir = Directory('${pickerDir.path}/1002')..createSync();
      final insideFile = File('${subDir.path}/temp.bin')
        ..writeAsBytesSync([1, 2, 3]);
      final siblingFile = File('${siblingDir.path}/keep.bin')
        ..writeAsBytesSync([4, 5, 6]);

      expect(
        deleteTemporaryFileWithinRoot(pickerDir.path, siblingFile.path),
        isFalse,
      );
      expect(siblingFile.existsSync(), isTrue);

      expect(
        deleteTemporaryFileWithinRoot(
          pickerDir.path,
          insideFile.path,
          pruneEmptyParentWithinRoot: pickerDir.path,
        ),
        isTrue,
      );
      expect(insideFile.existsSync(), isFalse);
      expect(subDir.existsSync(), isFalse);
      expect(pickerDir.existsSync(), isTrue);
      expect(siblingFile.existsSync(), isTrue);
    });

    test('clears nested picker cache without touching sibling directory', () {
      final nestedDir = Directory('${pickerDir.path}/a/b')
        ..createSync(recursive: true);
      final nestedFile = File('${nestedDir.path}/cached.dat')
        ..writeAsBytesSync([1, 2]);
      final siblingFile = File('${siblingDir.path}/safe.dat')
        ..writeAsBytesSync([3, 4]);

      final deleted = clearTemporaryDirectoryWithinRoot(pickerDir.path);

      expect(deleted, greaterThanOrEqualTo(3));
      expect(nestedFile.existsSync(), isFalse);
      expect(pickerDir.existsSync(), isTrue);
      expect(pickerDir.listSync(), isEmpty);
      expect(siblingFile.existsSync(), isTrue);
    });

    test('rejects symlink-then-parent lexical normalization bypass', () {
      final outsideSub = Directory('${siblingDir.path}/sub')..createSync();
      final victimFile = File('${siblingDir.path}/victim.txt')
        ..writeAsStringSync('keep');
      final linkPath = '${pickerDir.path}/escape_dir';
      if (!_createDirectoryLink(linkPath, outsideSub.path)) {
        markTestSkipped(
          'Directory link creation unavailable in this environment.',
        );
        return;
      }

      try {
        final traversalPath = '$linkPath/../victim.txt';
        expect(
          isFilePathWithinDirectory(pickerDir.path, traversalPath),
          isFalse,
        );
        expect(
          deleteTemporaryFileWithinRoot(pickerDir.path, traversalPath),
          isFalse,
        );
        expect(victimFile.existsSync(), isTrue);
      } finally {
        _removeDirectoryLink(linkPath);
      }
    });

    test('refuses to clear or delete when root directory itself is a symlink',
        () {
      final victimFile = File('${siblingDir.path}/keep.txt')
        ..writeAsStringSync('keep');
      final linkedRoot = '${tempBase.path}/symlinked_picker';
      if (!_createDirectoryLink(linkedRoot, siblingDir.path)) {
        markTestSkipped(
          'Directory link creation unavailable in this environment.',
        );
        return;
      }

      try {
        expect(clearTemporaryDirectoryWithinRoot(linkedRoot), 0);
        expect(clearTemporaryDirectoryWithinRoot('$linkedRoot/'), 0);
        expect(
          deleteTemporaryFileWithinRoot(
            linkedRoot,
            '$linkedRoot/keep.txt',
          ),
          isFalse,
        );
        expect(
          deleteTemporaryFileWithinRoot(
            '$linkedRoot/',
            '$linkedRoot/keep.txt',
          ),
          isFalse,
        );
        expect(victimFile.existsSync(), isTrue);
      } finally {
        _removeDirectoryLink(linkedRoot);
      }
    });

    test('resolves non-existent paths under filesystem root cleanly', () {
      const missingRoot = '/hanassik_missing_root_boundary_test';
      expect(
        isFilePathWithinDirectory(missingRoot, '$missingRoot/file.txt'),
        isTrue,
      );
      expect(
        isFilePathWithinDirectory(missingRoot, '${missingRoot}_evil/file.txt'),
        isFalse,
      );
    });

    test('fails closed on symlink cycles without throwing', () {
      final linkA = Link('${pickerDir.path}/loop_a');
      final linkB = Link('${pickerDir.path}/loop_b');
      try {
        linkA.createSync(linkB.path);
        linkB.createSync(linkA.path);
      } on FileSystemException catch (error) {
        markTestSkipped('Symlink creation unavailable: ${error.message}');
        return;
      }

      expect(
        isFilePathWithinDirectory(pickerDir.path, '${linkA.path}/file.txt'),
        isFalse,
      );

      final normalFile = File('${pickerDir.path}/normal.txt')
        ..writeAsStringSync('temp');
      expect(clearTemporaryDirectoryWithinRoot(pickerDir.path), 1);
      expect(normalFile.existsSync(), isFalse);
    });

    test('fails closed on symlinks targeting UNC paths', () {
      final uncLink = Link('${pickerDir.path}/unc_link');
      try {
        uncLink.createSync('//evil.example/share/secret.txt');
      } on FileSystemException catch (error) {
        markTestSkipped('Symlink creation unavailable: ${error.message}');
        return;
      }

      expect(
        isFilePathWithinDirectory(pickerDir.path, uncLink.path),
        isFalse,
      );
      expect(
        isFilePathWithinDirectory(pickerDir.path, '${uncLink.path}/nested.txt'),
        isFalse,
      );
    });

    test('handles self-referential symlink loops on filesystem safely', () {
      final loopLink = Link('${pickerDir.path}/self_loop');
      try {
        loopLink.createSync('self_loop');
      } on FileSystemException catch (error) {
        markTestSkipped('Symlink creation unavailable: ${error.message}');
        return;
      }

      expect(fsResolveCanonicalFileSystemPath(loopLink.path), '');
      expect(isFilePathWithinDirectory(pickerDir.path, loopLink.path), isFalse);
    });
  });

  group('sanitizeAttachmentFileName', () {
    test('strips traversal segments and control characters', () {
      expect(
        sanitizeAttachmentFileName('../../file_picker_evil/photo.jpg'),
        'photo.jpg',
      );
      expect(
        sanitizeAttachmentFileName(r'..\..\evil\doc.pdf'),
        'doc.pdf',
      );
      expect(
        sanitizeAttachmentFileName('  현장 사진.png  '),
        '현장 사진.png',
      );
      expect(
        sanitizeAttachmentFileName('a\u0000b\nc.txt'),
        'abc.txt',
      );
      expect(sanitizeAttachmentFileName('..'), isNull);
      expect(sanitizeAttachmentFileName('.'), isNull);
      expect(sanitizeAttachmentFileName('...'), isNull);
      expect(sanitizeAttachmentFileName('///'), isNull);
      expect(sanitizeAttachmentFileName('   '), isNull);
      expect(sanitizeAttachmentFileName('abcdef', maxLength: 4), 'abcd');
      expect(
        sanitizeAttachmentFileName('report\u202Egpj.exe'),
        'reportgpj.exe',
      );
      expect(
        sanitizeAttachmentFileName('a\u0085\u2066b\uFEFF.txt'),
        'ab.txt',
      );
      expect(
        sanitizeAttachmentFileName('a😀b', maxLength: 2),
        'a',
      );
    });

    test('handles UTF-16 surrogates, dot truncation, and non-positive limits',
        () {
      expect(sanitizeAttachmentFileName('abc.txt', maxLength: 0), isNull);
      expect(sanitizeAttachmentFileName('abc.txt', maxLength: -3), isNull);

      final emojiBoundary = sanitizeAttachmentFileName(
        '${'a' * 119}😀.png',
        maxLength: 120,
      );
      expect(emojiBoundary, 'a' * 119);
      expect(sanitizeAttachmentFileName('😀', maxLength: 1), isNull);

      expect(
        sanitizeAttachmentFileName('${'a' * 119} x.png', maxLength: 120),
        'a' * 119,
      );
      expect(
        sanitizeAttachmentFileName('..${' ' * 118}x.txt', maxLength: 120),
        isNull,
      );
      expect(
        sanitizeAttachmentFileName('.${' ' * 119}x.txt', maxLength: 120),
        isNull,
      );
    });
  });

  group('readBoundedStream', () {
    test('reads up to maxBytes and cancels immediately on overflow', () async {
      final exact = await readBoundedStream(
        Stream.fromIterable([
          [1, 2],
          [3, 4],
        ]),
        maxBytes: 4,
      );
      expect(exact, [1, 2, 3, 4]);

      var chunksProduced = 0;
      final controller = StreamController<List<int>>();
      final oversizedFuture = readBoundedStream(controller.stream, maxBytes: 4);
      controller.add([1, 2, 3]);
      chunksProduced++;
      controller.add([4, 5]);
      chunksProduced++;

      final result = await oversizedFuture;
      expect(result, isNull);
      expect(chunksProduced, 2);
      expect(controller.hasListener, isFalse);
      await controller.close();
    });

    test('rejects empty streams and non-positive limits', () async {
      expect(
        await readBoundedStream(const Stream<List<int>>.empty(), maxBytes: 10),
        isNull,
      );
      expect(
        await readBoundedStream(Stream.value([1]), maxBytes: 0),
        isNull,
      );
      expect(
        await readBoundedStream(
          Stream.fromIterable(
            List<List<int>>.filled(1026, const <int>[]),
          ),
          maxBytes: 10,
        ),
        isNull,
      );
    });

    test('handles interleaved empty chunks and propagates stream errors',
        () async {
      final withEmptyChunks = await readBoundedStream(
        Stream.fromIterable([
          const <int>[],
          [1, 2],
          const <int>[],
          [3],
          const <int>[],
        ]),
        maxBytes: 4,
      );
      expect(withEmptyChunks, [1, 2, 3]);

      final tooManyInterleavedEmpty = await readBoundedStream(
        Stream.fromIterable([
          [1],
          ...List<List<int>>.filled(1025, const <int>[]),
          [2],
        ]),
        maxBytes: 4,
      );
      expect(tooManyInterleavedEmpty, isNull);

      final controller = StreamController<List<int>>();
      final errorFuture = readBoundedStream(controller.stream, maxBytes: 10);
      controller
        ..add([1, 2])
        ..addError(StateError('stream failure'));
      await expectLater(errorFuture, throwsStateError);
      await controller.close();
    });
  });

  group('PickerCacheBridge', () {
    const channel = MethodChannel('com.hanassik.hanassik/picker_cache');

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      PickerCacheBridge.appCacheDirOverride = null;
      PickerCacheBridge.pickerCacheDirOverride = null;
      PickerCacheBridge.clearPickerCacheOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('short-circuits on non-Android platforms without invoking channel',
        () async {
      var channelCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        channelCalls++;
        return null;
      });

      for (final platform in [TargetPlatform.macOS, TargetPlatform.iOS]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(await PickerCacheBridge.getAppCacheDir(), isNull);
        expect(await PickerCacheBridge.getPickerCacheDir(), isNull);
        expect(await PickerCacheBridge.clearPickerCache(), isFalse);
      }
      expect(channelCalls, 0);
    });

    test('forwards method calls on Android and coerces null clear result',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final invokedMethods = <String>[];
      var clearResult = true as bool?;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        invokedMethods.add(call.method);
        switch (call.method) {
          case 'getAppCacheDir':
            return '/data/user/0/com.hanassik.hanassik/cache';
          case 'getPickerCacheDir':
            return '/data/user/0/com.hanassik.hanassik/cache/file_picker';
          case 'clearPickerCache':
            return clearResult;
          default:
            return null;
        }
      });

      expect(
        await PickerCacheBridge.getAppCacheDir(),
        '/data/user/0/com.hanassik.hanassik/cache',
      );
      expect(
        await PickerCacheBridge.getPickerCacheDir(),
        '/data/user/0/com.hanassik.hanassik/cache/file_picker',
      );
      expect(await PickerCacheBridge.clearPickerCache(), isTrue);

      clearResult = null;
      expect(await PickerCacheBridge.clearPickerCache(), isFalse);
      expect(
        invokedMethods,
        [
          'getAppCacheDir',
          'getPickerCacheDir',
          'clearPickerCache',
          'clearPickerCache',
        ],
      );
    });

    test('fails closed on MissingPluginException and PlatformException',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      // No handler registered -> MissingPluginException.
      expect(await PickerCacheBridge.getAppCacheDir(), isNull);
      expect(await PickerCacheBridge.getPickerCacheDir(), isNull);
      expect(await PickerCacheBridge.clearPickerCache(), isFalse);

      // Handler throwing PlatformException -> fail-closed defaults.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'ERR', message: 'boom');
      });
      expect(await PickerCacheBridge.getAppCacheDir(), isNull);
      expect(await PickerCacheBridge.getPickerCacheDir(), isNull);
      expect(await PickerCacheBridge.clearPickerCache(), isFalse);
    });
  });

  group('PR #7 post-merge path and link boundary hardening', () {
    test(
        'clearTemporaryDirectoryWithinRoot rejects UNC, double-slash, drive-relative, and relative paths without probing OS',
        () {
      final probedPaths = <String>[];
      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          probedPaths.add(path);
          return FileSystemEntityType.notFound;
        },
      );
      addTearDown(() => fsOpsOverride = null);

      const rejectedPaths = [
        '//',
        '///',
        r'\\',
        r'\\\',
        'C:',
        r'\\server\share',
        r'\\server\share\',
        r'\\server\share\dir\file',
        'relative/path',
      ];
      for (final rawPath in rejectedPaths) {
        expect(
          clearTemporaryDirectoryWithinRoot(rawPath),
          0,
          reason: 'Expected 0 deletions for rejected path: $rawPath',
        );
      }
      expect(probedPaths, isEmpty);
    });

    test(
        'rejects symlinks and mount points resolving to UNC, double-slash, or drive-relative targets',
        () {
      const posixDirs = {'/tmp', '/tmp/picker', '/tmp/picker/mount'};
      const winDirs = {'C:/tmp', 'C:/tmp/picker'};
      const uncLinks = {
        '/tmp/picker/unc_live': r'\\server\share\secret.txt',
      };
      const danglingTargets = {
        '/tmp/picker/unc_dangling': r'\\server\share\missing.txt',
        '/tmp/picker/double_slash_dangling': '//evil/share/missing.txt',
        'C:/tmp/picker/drive_rel_dangling': 'C:secret.txt',
      };

      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          if (posixDirs.contains(path) || winDirs.contains(path)) {
            return FileSystemEntityType.directory;
          }
          if (uncLinks.containsKey(path) || danglingTargets.containsKey(path)) {
            return FileSystemEntityType.link;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) {
          if (path == '/tmp/picker/mount') {
            return r'\\server\share\data';
          }
          if (uncLinks.containsKey(path)) {
            return uncLinks[path]!;
          }
          if (danglingTargets.containsKey(path)) {
            throw const FileSystemException('dangling target');
          }
          return path;
        },
        linkTargetSync: (path) {
          if (uncLinks.containsKey(path)) {
            return uncLinks[path]!;
          }
          if (danglingTargets.containsKey(path)) {
            return danglingTargets[path]!;
          }
          throw const FileSystemException('not a link');
        },
      );
      addTearDown(() => fsOpsOverride = null);

      expect(fsResolveCanonicalFileSystemPath('/tmp/picker/unc_live'), '');
      expect(
        isFilePathWithinDirectory('/tmp/picker', '/tmp/picker/unc_live'),
        isFalse,
      );

      expect(fsResolveCanonicalFileSystemPath('/tmp/picker/unc_dangling'), '');
      expect(
        isFilePathWithinDirectory('/tmp/picker', '/tmp/picker/unc_dangling'),
        isFalse,
      );

      expect(
        fsResolveCanonicalFileSystemPath('/tmp/picker/double_slash_dangling'),
        '',
      );
      expect(
        isFilePathWithinDirectory(
          '/tmp/picker',
          '/tmp/picker/double_slash_dangling',
        ),
        isFalse,
      );

      expect(
        fsResolveCanonicalFileSystemPath('C:/tmp/picker/drive_rel_dangling'),
        '',
      );
      expect(
        isFilePathWithinDirectory(
          'C:/tmp/picker',
          'C:/tmp/picker/drive_rel_dangling',
        ),
        isFalse,
      );

      expect(
        fsResolveCanonicalFileSystemPath('/tmp/picker/mount/file.txt'),
        '',
      );
      expect(
        isFilePathWithinDirectory('/tmp/picker', '/tmp/picker/mount/file.txt'),
        isFalse,
      );
    });

    test('normalizes Windows drive roots and rejects bare drive or UNC paths',
        () {
      expect(normalizeCanonicalPath(r'C:\'), 'C:/');
      expect(normalizeCanonicalPath('C:/'), 'C:/');
      expect(fsResolveCanonicalFileSystemPath(r'C:\'), 'C:/');
      expect(fsResolveCanonicalFileSystemPath('C:/'), 'C:/');

      for (final invalid in [
        'C:',
        r'C:rel\file.txt',
        r'\\server\share',
        r'\\server\share\',
        r'\\server\share\dir\file.txt',
        '//',
        r'\\',
      ]) {
        expect(normalizeCanonicalPath(invalid), '', reason: invalid);
        expect(fsResolveCanonicalFileSystemPath(invalid), '', reason: invalid);
      }

      expect(isPathWithinDirectory(r'C:\', r'C:\dir\file.txt'), isTrue);
      expect(isPathWithinDirectory('C:/', r'c:\dir\file.txt'), isTrue);
      expect(isPathWithinDirectory(r'C:\', r'C:\'), isFalse);
      expect(
        isPathWithinDirectory(r'C:\', r'C:\', allowEqual: true),
        isTrue,
      );
      expect(isPathWithinDirectory(r'C:\', r'D:\dir\file.txt'), isFalse);
      expect(isPathWithinDirectory('C:', r'C:\dir\file.txt'), isFalse);
      expect(
        isPathWithinDirectory(
          r'\\server\share',
          r'\\server\share\dir\file.txt',
        ),
        isFalse,
      );
      expect(
        isPathWithinDirectory(
          r'\\server\share\',
          r'\\server\share\dir\file.txt',
        ),
        isFalse,
      );
    });

    test('clearTemporaryDirectoryWithinRoot refuses filesystem and drive roots',
        () {
      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) =>
            FileSystemEntityType.directory,
        resolveSymbolicLinksSync: (path, type) => path,
      );
      addTearDown(() => fsOpsOverride = null);

      for (final rootPath in [
        '/',
        r'C:\',
        'C:/',
        r'C:\sub\..',
        '/tmp/..',
      ]) {
        expect(
          clearTemporaryDirectoryWithinRoot(rootPath),
          0,
          reason: 'Expected root clearing refusal for $rootPath',
        );
      }
    });

    test(
        'deleteTemporaryFileWithinRoot rejects UNC or bare drive paths and skips invalid prune roots',
        () {
      final tempBase =
          Directory.systemTemp.createTempSync('hanassik_prune_guard_');
      addTearDown(() {
        if (tempBase.existsSync()) {
          tempBase.deleteSync(recursive: true);
        }
      });

      final pickerDir = Directory('${tempBase.path}/file_picker')..createSync();
      final subDir = Directory('${pickerDir.path}/1003')..createSync();
      final insideFile = File('${subDir.path}/temp.bin')
        ..writeAsBytesSync([1, 2, 3]);

      expect(
        deleteTemporaryFileWithinRoot(r'\\server\share', insideFile.path),
        isFalse,
      );
      expect(
        deleteTemporaryFileWithinRoot('C:', insideFile.path),
        isFalse,
      );
      expect(
        deleteTemporaryFileWithinRoot(
          pickerDir.path,
          r'\\server\share\temp.bin',
        ),
        isFalse,
      );
      expect(
        deleteTemporaryFileWithinRoot(pickerDir.path, 'C:temp.bin'),
        isFalse,
      );
      expect(insideFile.existsSync(), isTrue);

      const defaultOps = AttachmentFsOps();
      final probedPaths = <String>[];
      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          probedPaths.add(path);
          return defaultOps.entityTypeSync(path, followLinks: followLinks);
        },
        resolveSymbolicLinksSync: defaultOps.resolveSymbolicLinksSync,
        linkTargetSync: defaultOps.linkTargetSync,
      );
      addTearDown(() => fsOpsOverride = null);

      for (final invalidPruneRoot in [
        '//',
        r'\\',
        r'\\server\share\',
        'C:',
      ]) {
        final file =
            File('${subDir.path}/file_${invalidPruneRoot.hashCode}.bin')
              ..writeAsBytesSync([1]);
        expect(
          deleteTemporaryFileWithinRoot(
            pickerDir.path,
            file.path,
            pruneEmptyParentWithinRoot: invalidPruneRoot,
          ),
          isTrue,
        );
        expect(file.existsSync(), isFalse);
      }

      expect(subDir.existsSync(), isTrue);
      expect(probedPaths.contains('/'), isFalse);
      expect(probedPaths.contains(r'\'), isFalse);
      expect(probedPaths.contains(r'\\server\share'), isFalse);
      expect(probedPaths.contains('C:'), isFalse);
    });

    test('enforces LinkBudget(40) exhaustion and bounded symlink loop checks',
        () {
      const dirs = {'/tmp', '/tmp/picker'};
      final links = <String, String>{};
      for (var i = 0; i < 41; i++) {
        links['/tmp/picker/l$i'] = i == 40 ? 'missing.txt' : 'l${i + 1}';
      }
      links['/tmp/picker/self'] = 'self';
      links['/tmp/picker/abs_self'] = '/tmp/picker/abs_self';
      links['/tmp/picker/cycle_a'] = 'cycle_b';
      links['/tmp/picker/cycle_b'] = 'cycle_a';

      var linkLookups = 0;
      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          if (dirs.contains(path)) {
            return FileSystemEntityType.directory;
          }
          if (links.containsKey(path)) {
            return FileSystemEntityType.link;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) {
          if (links.containsKey(path)) {
            throw const FileSystemException('dangling or cyclic link');
          }
          return path;
        },
        linkTargetSync: (path) {
          linkLookups++;
          final target = links[path];
          if (target == null) {
            throw const FileSystemException('not a link');
          }
          return target;
        },
      );
      addTearDown(() => fsOpsOverride = null);

      // Exactly 40 link expansions (ok_40_start -> l1 -> ... -> l40 -> missing.txt)
      // has 41 links above; l1 -> ... -> l40 -> missing.txt is 40 links!
      linkLookups = 0;
      expect(
        fsResolveCanonicalFileSystemPath('/tmp/picker/l1'),
        '/tmp/picker/missing.txt',
      );
      expect(linkLookups, 40);
      expect(
        isFilePathWithinDirectory('/tmp/picker', '/tmp/picker/l1'),
        isTrue,
      );

      // 41 link expansions (l0 -> l1 -> ... -> l40) exhausts _LinkBudget(40).
      linkLookups = 0;
      expect(fsResolveCanonicalFileSystemPath('/tmp/picker/l0'), '');
      expect(linkLookups, 40);
      expect(
        isFilePathWithinDirectory('/tmp/picker', '/tmp/picker/l0'),
        isFalse,
      );

      for (final loopPath in [
        '/tmp/picker/self',
        '/tmp/picker/abs_self',
        '/tmp/picker/cycle_a',
      ]) {
        linkLookups = 0;
        expect(fsResolveCanonicalFileSystemPath(loopPath), '');
        expect(linkLookups, 40);
        expect(
          isFilePathWithinDirectory('/tmp/picker', loopPath),
          isFalse,
        );
      }
    });

    test(
        'probes reachable descendant symlinks under ancestors reporting notFound like Android EACCES skips',
        () {
      const pickerPath = '/data/user/0/com.hanassik.hanassik/cache/file_picker';
      const escapeLinkPath = '$pickerPath/escape_link';
      const outsideTarget =
          '/data/user/0/com.hanassik.hanassik/files/secret.txt';
      const hiddenAncestors = {'/data/user', '/data/user/0'};
      final probedPaths = <String>[];

      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          probedPaths.add(path);
          if (hiddenAncestors.contains(path)) {
            return FileSystemEntityType.notFound;
          }
          if (path == pickerPath) {
            return FileSystemEntityType.directory;
          }
          if (path == escapeLinkPath) {
            return FileSystemEntityType.link;
          }
          if (path == outsideTarget) {
            return FileSystemEntityType.file;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) {
          if (path == escapeLinkPath) {
            return outsideTarget;
          }
          return path;
        },
        linkTargetSync: (path) => path,
      );
      addTearDown(() => fsOpsOverride = null);

      expect(
        fsResolveCanonicalFileSystemPath(escapeLinkPath),
        outsideTarget,
      );
      expect(probedPaths, contains(escapeLinkPath));
      expect(
        isFilePathWithinDirectory(pickerPath, escapeLinkPath),
        isFalse,
      );
    });

    test(
        'fails closed when resolveSymbolicLinksSync throws FileSystemException on non-link entities',
        () {
      const pickerPath = '/tmp/picker';
      const insideFile = '/tmp/picker/file.txt';
      const insideDir = '/tmp/picker/subdir';

      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          if (path == '/tmp' || path == pickerPath) {
            return FileSystemEntityType.directory;
          }
          if (path == insideFile) {
            return FileSystemEntityType.file;
          }
          if (path == insideDir) {
            return FileSystemEntityType.directory;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) {
          if (path == '/tmp' || path == pickerPath) {
            return path;
          }
          throw const FileSystemException('cannot resolve');
        },
        linkTargetSync: (path) {
          throw const FileSystemException('not a link');
        },
      );
      addTearDown(() => fsOpsOverride = null);

      expect(fsResolveCanonicalFileSystemPath(insideFile), '');
      expect(
        isFilePathWithinDirectory(pickerPath, insideFile),
        isFalse,
      );
      expect(fsResolveCanonicalFileSystemPath(insideDir), '');
      expect(
        isFilePathWithinDirectory(pickerPath, insideDir),
        isFalse,
      );
    });

    test('fails closed on parent traversal after notFound-hidden path segment',
        () {
      const hiddenLinkPath = '/data/user/0/hidden_link';
      const hiddenAncestors = {'/data/user', '/data/user/0'};

      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          if (hiddenAncestors.contains(path) || path == hiddenLinkPath) {
            return FileSystemEntityType.notFound;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) => path,
        linkTargetSync: (path) =>
            throw const FileSystemException('not accessible'),
      );
      addTearDown(() => fsOpsOverride = null);

      const traversalPath =
          '/data/user/0/hidden_link/../com.hanassik.hanassik/cache/file_picker/ok.txt';
      expect(fsResolveCanonicalFileSystemPath(traversalPath), '');
      expect(
        isFilePathWithinDirectory(
          '/data/user/0/com.hanassik.hanassik/cache/file_picker',
          traversalPath,
        ),
        isFalse,
      );
    });

    test('fails closed on parent traversal after unreadable link fallback', () {
      const unreadableLinkPath = '/data/user/0/unreadable_link';
      const linkTarget = '/data/user/0/com.hanassik.hanassik/cache/file_picker';
      const hiddenAncestors = {'/data/user', '/data/user/0'};

      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          if (hiddenAncestors.contains(path)) {
            return FileSystemEntityType.notFound;
          }
          if (path == unreadableLinkPath) {
            return FileSystemEntityType.link;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) {
          if (path == unreadableLinkPath) {
            throw const FileSystemException('EACCES');
          }
          return path;
        },
        linkTargetSync: (path) {
          if (path == unreadableLinkPath) {
            return linkTarget;
          }
          throw const FileSystemException('not a link');
        },
      );
      addTearDown(() => fsOpsOverride = null);

      const traversalPath =
          '/data/user/0/unreadable_link/../com.hanassik.hanassik/cache/file_picker/ok.txt';
      expect(fsResolveCanonicalFileSystemPath(traversalPath), '');
      expect(
        isFilePathWithinDirectory(
          '/data/user/0/com.hanassik.hanassik/cache/file_picker',
          traversalPath,
        ),
        isFalse,
      );
    });

    test('fails closed on parent traversal after unverified dangling symlink',
        () {
      const danglingDirPath = '/tmp/picker/dangling_dir';
      const danglingTargetPath = '/tmp/picker/missing_sub';
      const realDirs = {'/tmp', '/tmp/picker'};

      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          if (realDirs.contains(path)) {
            return FileSystemEntityType.directory;
          }
          if (path == danglingDirPath) {
            return FileSystemEntityType.link;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) {
          if (realDirs.contains(path)) {
            return path;
          }
          throw const FileSystemException('dangling target');
        },
        linkTargetSync: (path) {
          if (path == danglingDirPath) {
            return danglingTargetPath;
          }
          throw const FileSystemException('not a link');
        },
      );
      addTearDown(() => fsOpsOverride = null);

      const traversalPath = '$danglingDirPath/../ok.txt';
      expect(fsResolveCanonicalFileSystemPath(traversalPath), '');
      expect(
        isFilePathWithinDirectory('/tmp/picker', traversalPath),
        isFalse,
      );
    });

    test(
        'allows parent traversal after verified subdirectory under unverified ancestors',
        () {
      const cacheRoot = '/data/user/0/com.hanassik.hanassik/cache';
      const pickerPath = '$cacheRoot/file_picker';
      const subPath = '$pickerPath/sub';
      const hiddenAncestors = {'/data/user', '/data/user/0'};
      const realDirs = {
        '/data/user/0/com.hanassik.hanassik',
        cacheRoot,
        pickerPath,
        subPath,
      };

      fsOpsOverride = AttachmentFsOps(
        entityTypeSync: (path, {required bool followLinks}) {
          if (hiddenAncestors.contains(path)) {
            return FileSystemEntityType.notFound;
          }
          if (realDirs.contains(path)) {
            return FileSystemEntityType.directory;
          }
          return FileSystemEntityType.notFound;
        },
        resolveSymbolicLinksSync: (path, type) {
          if (realDirs.contains(path)) {
            return path;
          }
          throw const FileSystemException('unresolvable');
        },
        linkTargetSync: (path) {
          throw const FileSystemException('not a link');
        },
      );
      addTearDown(() => fsOpsOverride = null);

      const traversalPath = '$subPath/../ok.txt';
      expect(
        fsResolveCanonicalFileSystemPath(traversalPath),
        '$pickerPath/ok.txt',
      );
      expect(isFilePathWithinDirectory(pickerPath, traversalPath), isTrue);

      const directPath = '$pickerPath/ok.txt';
      expect(fsResolveCanonicalFileSystemPath(directPath), directPath);
      expect(isFilePathWithinDirectory(pickerPath, directPath), isTrue);
    });
    group('cleanup hardening', () {
      late Directory tempBase;
      late Directory pickerDir;

      setUp(() {
        tempBase = Directory.systemTemp.createTempSync('hanassik_cleanup_');
        pickerDir = Directory('${tempBase.path}/file_picker')..createSync();
      });

      tearDown(() {
        if (tempBase.existsSync()) {
          tempBase.deleteSync(recursive: true);
        }
      });

      test('clears deeply nested picker cache beyond sixteen levels', () {
        var current = pickerDir;
        for (var depth = 0; depth < 24; depth++) {
          current = Directory('${current.path}/d$depth')..createSync();
        }
        final deepFile = File('${current.path}/deep.dat')
          ..writeAsStringSync('deep');

        final deleted = clearTemporaryDirectoryWithinRoot(pickerDir.path);

        expect(deleted, 25);
        expect(deepFile.existsSync(), isFalse);
        expect(pickerDir.existsSync(), isTrue);
        expect(pickerDir.listSync(), isEmpty);
      });

      test('clears POSIX filenames containing literal backslashes', () {
        if (Platform.isWindows) {
          markTestSkipped(
              'Windows filenames cannot contain a literal backslash.');
          return;
        }
        final weirdFile = File('${pickerDir.path}/a\\b.txt')
          ..writeAsStringSync('weird');
        final nestedDir = Directory('${pickerDir.path}/nested')..createSync();
        final nestedWeird = File('${nestedDir.path}/c\\d.txt')
          ..writeAsStringSync('nested');

        expect(
          deleteTemporaryFileWithinRoot(
            pickerDir.path,
            weirdFile.path,
            pruneEmptyParentWithinRoot: pickerDir.path,
          ),
          isTrue,
        );
        expect(weirdFile.existsSync(), isFalse);

        final deleted = clearTemporaryDirectoryWithinRoot(pickerDir.path);
        expect(deleted, greaterThanOrEqualTo(2));
        expect(nestedWeird.existsSync(), isFalse);
        expect(nestedDir.existsSync(), isFalse);
      });

      test('prunes multiple empty parent directories up to the prune root', () {
        final nested = Directory('${pickerDir.path}/a/b/c')
          ..createSync(recursive: true);
        final nestedFile = File('${nested.path}/temp.bin')
          ..writeAsStringSync('temp');

        expect(
          deleteTemporaryFileWithinRoot(
            pickerDir.path,
            nestedFile.path,
            pruneEmptyParentWithinRoot: pickerDir.path,
          ),
          isTrue,
        );
        expect(nestedFile.existsSync(), isFalse);
        expect(Directory('${pickerDir.path}/a').existsSync(), isFalse);
        expect(pickerDir.existsSync(), isTrue);
      });

      test('rejects filesystem and drive roots for delete and prune boundaries',
          () {
        final directFile = File('${pickerDir.path}/victim.txt')
          ..writeAsStringSync('victim');
        expect(deleteTemporaryFileWithinRoot('/', directFile.path), isFalse);
        expect(deleteTemporaryFileWithinRoot('C:/', directFile.path), isFalse);
        expect(directFile.existsSync(), isTrue);

        final nested = Directory('${pickerDir.path}/prune/a')
          ..createSync(recursive: true);
        final nestedFile = File('${nested.path}/keep-parent.txt')
          ..writeAsStringSync('temp');
        expect(
          deleteTemporaryFileWithinRoot(
            pickerDir.path,
            nestedFile.path,
            pruneEmptyParentWithinRoot: '/',
          ),
          isTrue,
        );
        expect(nestedFile.existsSync(), isFalse);
        expect(nested.existsSync(), isTrue);
      });

      test('fails closed when entityTypeSync throws FileSystemException', () {
        final targetFile = File('${pickerDir.path}/unreadable.txt')
          ..writeAsStringSync('data');
        fsOpsOverride = AttachmentFsOps(
          entityTypeSync: (path, {required bool followLinks}) {
            throw const FileSystemException('EACCES');
          },
          resolveSymbolicLinksSync: (path, type) => path,
          linkTargetSync: (path) =>
              throw const FileSystemException('not a link'),
        );
        addTearDown(() => fsOpsOverride = null);

        expect(fsResolveCanonicalFileSystemPath(targetFile.path), '');
        expect(
          isFilePathWithinDirectory(pickerDir.path, targetFile.path),
          isFalse,
        );
        expect(
          deleteTemporaryFileWithinRoot(pickerDir.path, targetFile.path),
          isFalse,
        );
        expect(clearTemporaryDirectoryWithinRoot(pickerDir.path), 0);
        expect(targetFile.existsSync(), isTrue);
      });
    });
  });
}

bool _createDirectoryLink(String linkPath, String targetPath) {
  if (Platform.isWindows) {
    final result = Process.runSync(
      'cmd',
      [
        '/c',
        'mklink',
        '/J',
        linkPath.replaceAll('/', '\\'),
        targetPath.replaceAll('/', '\\'),
      ],
    );
    return result.exitCode == 0;
  }
  try {
    Link(linkPath).createSync(targetPath);
    return true;
  } on FileSystemException {
    return false;
  }
}

void _removeDirectoryLink(String linkPath) {
  if (Platform.isWindows) {
    Process.runSync(
      'cmd',
      ['/c', 'rmdir', linkPath.replaceAll('/', '\\')],
    );
    return;
  }
  try {
    Link(linkPath).deleteSync();
  } on FileSystemException {
    // Ignore if already removed.
  }
}
