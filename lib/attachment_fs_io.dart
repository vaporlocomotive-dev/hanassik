import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'attachment_guard.dart';

const int _maxSymlinkExpansions = 40;

@visibleForTesting
class AttachmentFsOps {
  const AttachmentFsOps({
    this.entityTypeSync = _defaultEntityTypeSync,
    this.resolveSymbolicLinksSync = _defaultResolveSymbolicLinksSync,
    this.linkTargetSync = _defaultLinkTargetSync,
  });

  final FileSystemEntityType Function(String path, {required bool followLinks})
      entityTypeSync;
  final String Function(String path, FileSystemEntityType type)
      resolveSymbolicLinksSync;
  final String Function(String path) linkTargetSync;

  static FileSystemEntityType _defaultEntityTypeSync(
    String path, {
    required bool followLinks,
  }) {
    return FileSystemEntity.typeSync(path, followLinks: followLinks);
  }

  static String _defaultResolveSymbolicLinksSync(
    String path,
    FileSystemEntityType type,
  ) {
    final entity = switch (type) {
      FileSystemEntityType.directory => Directory(path),
      FileSystemEntityType.link => Link(path),
      _ => File(path),
    };
    return entity.resolveSymbolicLinksSync();
  }

  static String _defaultLinkTargetSync(String path) {
    return Link(path).targetSync();
  }
}

const AttachmentFsOps _defaultFsOps = AttachmentFsOps();

@visibleForTesting
AttachmentFsOps? fsOpsOverride;

AttachmentFsOps get _fsOps => fsOpsOverride ?? _defaultFsOps;

bool get fsIsCaseSensitiveFileSystem => !Platform.isWindows;

bool get fsBackslashIsSeparator => Platform.isWindows;

final RegExp _windowsDrivePrefix = RegExp(r'^[A-Za-z]:/');
final RegExp _windowsDriveOnlyPrefix = RegExp(r'^[A-Za-z]:');

bool _usesBackslashSeparators(String path) {
  return Platform.isWindows ||
      _windowsDriveOnlyPrefix.hasMatch(path) ||
      path.startsWith(r'\\');
}

String _normalizeResolvedPath(String rawPath) {
  return normalizeCanonicalPath(
    rawPath,
    backslashIsSeparator: _usesBackslashSeparators(rawPath),
  );
}

bool _isFsPathWithin(
  String rootPath,
  String targetPath, {
  bool allowEqual = false,
}) {
  return isPathWithinDirectory(
    rootPath,
    targetPath,
    allowEqual: allowEqual,
    caseSensitive: fsIsCaseSensitiveFileSystem,
    backslashIsSeparator: _usesBackslashSeparators(rootPath) ||
        _usesBackslashSeparators(targetPath),
  );
}

class _LinkBudget {
  _LinkBudget(this.remaining);

  int remaining;
}

({String rootPrefix, String remainder})? _parseAbsolutePath(String rawPath) {
  if (rawPath.isEmpty || rawPath.contains('\u0000')) {
    return null;
  }

  final forwardSlashes = _usesBackslashSeparators(rawPath)
      ? rawPath.replaceAll('\\', '/')
      : rawPath;
  if (_windowsDrivePrefix.hasMatch(forwardSlashes)) {
    return (
      rootPrefix: '${forwardSlashes[0].toUpperCase()}:/',
      remainder: forwardSlashes.substring(3),
    );
  }
  if (forwardSlashes.startsWith('/')) {
    if (forwardSlashes.startsWith('//')) {
      return null;
    }
    return (
      rootPrefix: '/',
      remainder: forwardSlashes.substring(1),
    );
  }
  return null;
}

FileSystemEntityType? _safeEntityTypeSync(String path) {
  try {
    return _fsOps.entityTypeSync(path, followLinks: false);
  } on FileSystemException {
    return null;
  }
}

String fsResolveCanonicalFileSystemPath(String rawPath) {
  return _resolveCanonicalPath(rawPath, _LinkBudget(_maxSymlinkExpansions));
}

String _resolveCanonicalPath(String rawPath, _LinkBudget budget) {
  final parsed = _parseAbsolutePath(rawPath);
  if (parsed == null) {
    return '';
  }

  var current = parsed.rootPrefix;
  var sawUnverifiedSegment = false;

  for (final segment in parsed.remainder.split('/')) {
    if (segment.isEmpty || segment == '.') {
      continue;
    }
    if (segment == '..') {
      if (sawUnverifiedSegment) {
        return '';
      }
      current = _parentPath(current) ?? current;
      continue;
    }

    final candidate = _joinPath(current, segment);
    final type = _safeEntityTypeSync(candidate);
    if (type == null) {
      return '';
    }
    if (type == FileSystemEntityType.notFound) {
      sawUnverifiedSegment = true;
      current = candidate;
      continue;
    }

    if (type == FileSystemEntityType.link) {
      if (budget.remaining <= 0) {
        return '';
      }
      budget.remaining--;

      final resolvedLink = _resolveLink(candidate, current, budget);
      if (resolvedLink.path.isEmpty) {
        return '';
      }
      current = resolvedLink.path;
      sawUnverifiedSegment = !resolvedLink.verified;
      continue;
    }

    final resolvedEntity = _resolveNonLinkEntity(candidate, type);
    if (resolvedEntity.isEmpty) {
      return '';
    }
    current = resolvedEntity;
    sawUnverifiedSegment = false;
  }

  return _normalizeResolvedPath(current);
}

({String path, bool verified}) _resolveLink(
  String candidate,
  String parentDir,
  _LinkBudget budget,
) {
  try {
    return (
      path: _normalizeResolvedPath(
        _fsOps.resolveSymbolicLinksSync(candidate, FileSystemEntityType.link),
      ),
      verified: true,
    );
  } on FileSystemException {
    // Dangling link or unreadable target; fall back to Link.targetSync().
  }

  try {
    final linkTarget = _fsOps.linkTargetSync(candidate);
    if (linkTarget.isEmpty || linkTarget.contains('\u0000')) {
      return (path: '', verified: false);
    }
    if (_parseAbsolutePath(linkTarget) != null) {
      return (
        path: _resolveCanonicalPath(linkTarget, budget),
        verified: false,
      );
    }
    final forwardTarget = linkTarget.replaceAll('\\', '/');
    if (forwardTarget.startsWith('/') ||
        _windowsDriveOnlyPrefix.hasMatch(forwardTarget)) {
      return (path: '', verified: false);
    }
    return (
      path: _resolveCanonicalPath(_joinPath(parentDir, linkTarget), budget),
      verified: false,
    );
  } on FileSystemException {
    return (path: '', verified: false);
  }
}

String _resolveNonLinkEntity(String candidate, FileSystemEntityType type) {
  try {
    return _normalizeResolvedPath(
      _fsOps.resolveSymbolicLinksSync(candidate, type),
    );
  } on FileSystemException {
    return '';
  }
}

bool fsDeleteFileIfWithinDirectory(
  String rootPath,
  String targetPath, {
  String? pruneEmptyParentWithinRoot,
}) {
  if (rootPath.isEmpty ||
      targetPath.isEmpty ||
      rootPath.contains('\u0000') ||
      targetPath.contains('\u0000')) {
    return false;
  }

  final trimmedRoot = _stripTrailingSlashes(rootPath);
  if (trimmedRoot.isEmpty || _parseAbsolutePath(targetPath) == null) {
    return false;
  }
  if (_safeEntityTypeSync(trimmedRoot) != FileSystemEntityType.directory) {
    return false;
  }

  final canonicalRoot = fsResolveCanonicalFileSystemPath(trimmedRoot);
  if (canonicalRoot.isEmpty || _parentPath(canonicalRoot) == null) {
    return false;
  }

  final rawType = _safeEntityTypeSync(targetPath);
  if (rawType != FileSystemEntityType.file) {
    return false;
  }

  final canonicalTarget = fsResolveCanonicalFileSystemPath(targetPath);
  if (canonicalTarget.isEmpty ||
      !_isFsPathWithin(canonicalRoot, canonicalTarget)) {
    return false;
  }

  final canonicalType = _safeEntityTypeSync(canonicalTarget);
  if (canonicalType != FileSystemEntityType.file) {
    return false;
  }

  try {
    File(canonicalTarget).deleteSync();
  } on FileSystemException {
    return false;
  }

  if (pruneEmptyParentWithinRoot != null) {
    _pruneEmptyParent(canonicalTarget, pruneEmptyParentWithinRoot);
  }
  return true;
}

int fsClearDirectoryContentsWithinRoot(String rootPath) {
  if (rootPath.isEmpty || rootPath.contains('\u0000')) {
    return 0;
  }

  final trimmedRoot = _stripTrailingSlashes(rootPath);
  if (trimmedRoot.isEmpty) {
    return 0;
  }
  final rootType = _safeEntityTypeSync(trimmedRoot);
  if (rootType != FileSystemEntityType.directory) {
    return 0;
  }

  final canonicalRoot = fsResolveCanonicalFileSystemPath(trimmedRoot);
  if (canonicalRoot.isEmpty || _parentPath(canonicalRoot) == null) {
    return 0;
  }

  final rootDir = Directory(canonicalRoot);
  if (!rootDir.existsSync()) {
    return 0;
  }

  return _deleteChildrenWithinRoot(canonicalRoot, rootDir);
}

int _deleteChildrenWithinRoot(String canonicalRoot, Directory rootDir) {
  var deleted = 0;
  final pending = <({String canonical, Directory dir})>[
    (canonical: canonicalRoot, dir: rootDir),
  ];
  final directoriesToRemove = <({String canonical, Directory dir})>[];

  while (pending.isNotEmpty) {
    final frame = pending.removeLast();
    if (frame.canonical != canonicalRoot) {
      directoriesToRemove.add(frame);
    }

    List<FileSystemEntity> entries;
    try {
      entries = frame.dir.listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }

    for (final entry in entries) {
      final type = _safeEntityTypeSync(entry.path);
      if (type == null ||
          type == FileSystemEntityType.link ||
          type == FileSystemEntityType.notFound) {
        continue;
      }

      final entryName = _entryBasename(entry.path);
      if (entryName.isEmpty || entryName == '.' || entryName == '..') {
        continue;
      }
      final expectedCanonical = _joinPath(frame.canonical, entryName);
      final canonicalEntry = fsResolveCanonicalFileSystemPath(entry.path);
      final matchesExpected = fsIsCaseSensitiveFileSystem
          ? canonicalEntry == expectedCanonical
          : canonicalEntry.toLowerCase() == expectedCanonical.toLowerCase();
      if (!matchesExpected || !_isFsPathWithin(canonicalRoot, canonicalEntry)) {
        continue;
      }

      if (type == FileSystemEntityType.directory) {
        pending
            .add((canonical: canonicalEntry, dir: Directory(canonicalEntry)));
      } else if (type == FileSystemEntityType.file) {
        try {
          File(canonicalEntry).deleteSync();
          deleted++;
        } on FileSystemException {
          // Ignore entries that could not be removed.
        }
      }
    }
  }

  for (final frame in directoriesToRemove.reversed) {
    try {
      final directory = Directory(frame.canonical);
      if (directory.existsSync()) {
        directory.deleteSync();
        deleted++;
      }
    } on FileSystemException {
      // Ignore entries that could not be removed.
    }
  }
  return deleted;
}

void _pruneEmptyParent(String canonicalTarget, String pruneRootPath) {
  if (pruneRootPath.isEmpty || pruneRootPath.contains('\u0000')) {
    return;
  }

  final trimmedPruneRoot = _stripTrailingSlashes(pruneRootPath);
  if (trimmedPruneRoot.isEmpty) {
    return;
  }
  if (_safeEntityTypeSync(trimmedPruneRoot) != FileSystemEntityType.directory) {
    return;
  }

  final canonicalPruneRoot = fsResolveCanonicalFileSystemPath(trimmedPruneRoot);
  if (canonicalPruneRoot.isEmpty || _parentPath(canonicalPruneRoot) == null) {
    return;
  }

  var parentPath = _parentPath(canonicalTarget);
  while (parentPath != null) {
    if (_safeEntityTypeSync(parentPath) != FileSystemEntityType.directory) {
      return;
    }

    final canonicalParent = fsResolveCanonicalFileSystemPath(parentPath);
    if (canonicalParent.isEmpty ||
        !_isFsPathWithin(canonicalPruneRoot, canonicalParent)) {
      return;
    }

    try {
      final parentDir = Directory(canonicalParent);
      if (!parentDir.existsSync() ||
          parentDir.listSync(followLinks: false).isNotEmpty) {
        return;
      }
      parentDir.deleteSync();
    } on FileSystemException {
      // Ignore non-empty or already removed parent directories.
      return;
    }
    parentPath = _parentPath(canonicalParent);
  }
}

String _joinPath(String base, String segment) {
  if (base.endsWith('/')) {
    return '$base$segment';
  }
  return '$base/$segment';
}

String _stripTrailingSlashes(String rawPath) {
  final parsed = _parseAbsolutePath(rawPath);
  if (parsed == null) {
    return '';
  }
  final treatBackslash = _usesBackslashSeparators(rawPath);
  var result = rawPath;
  while (result.length > parsed.rootPrefix.length &&
      (result.endsWith('/') || (treatBackslash && result.endsWith('\\')))) {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

String _entryBasename(String path) {
  final normalized =
      _usesBackslashSeparators(path) ? path.replaceAll('\\', '/') : path;
  return _basename(normalized);
}

String? _parentPath(String normalizedPath) {
  if (normalizedPath == '/' ||
      (normalizedPath.length == 3 && normalizedPath.endsWith(':/'))) {
    return null;
  }

  final slashIndex = normalizedPath.lastIndexOf('/');
  if (slashIndex < 0) {
    return null;
  }
  if (slashIndex == 0) {
    return '/';
  }
  if (slashIndex == 2 && normalizedPath[1] == ':') {
    return normalizedPath.substring(0, 3);
  }
  return normalizedPath.substring(0, slashIndex);
}

String _basename(String normalizedPath) {
  final slashIndex = normalizedPath.lastIndexOf('/');
  if (slashIndex < 0 || slashIndex == normalizedPath.length - 1) {
    return '';
  }
  return normalizedPath.substring(slashIndex + 1);
}
