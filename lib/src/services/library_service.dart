import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/gif_item.dart';

class LibraryService {
  LibraryService({Directory? libraryDirectory, http.Client? client})
    : libraryDirectory = libraryDirectory ?? _defaultLibraryDirectory(),
      _client = client ?? http.Client();

  final Directory libraryDirectory;
  final http.Client _client;
  static const _maxGifBytes = 64 * 1024 * 1024;
  final Set<String> _favoriteFiles = {};
  final Map<String, String> _sourceFiles = {};
  final Map<String, String> _displayNames = {};
  bool _metadataLoaded = false;
  Future<void> _metadataWrite = Future.value();

  File get _metadataFile => File('${libraryDirectory.path}/.library.json');
  File get _legacyFavoritesFile =>
      File('${libraryDirectory.path}/.favorites.json');

  Future<List<GifItem>> load() async {
    await _ensureLibraryDirectory();
    await _ensureMetadataLoaded();
    final files = await libraryDirectory
        .list(followLinks: false)
        .where((entity) => entity is File && _isGifPath(entity.path))
        .cast<File>()
        .toList();

    final items = <GifItem>[];
    for (final file in files) {
      final stat = await file.stat();
      items.add(
        GifItem(
          id: file.path,
          title:
              _displayNames[_fileName(file.path)] ??
              _legacyDisplayName(file.path),
          provider: GifProvider.library,
          previewUrl: null,
          originalUrl: null,
          localPath: file.path,
          modifiedAt: stat.modified,
          isFavorite: _favoriteFiles.contains(_fileName(file.path)),
        ),
      );
    }
    items.sort((left, right) {
      if (left.isFavorite != right.isFavorite) {
        return left.isFavorite ? -1 : 1;
      }
      return (right.modifiedAt ?? DateTime(0)).compareTo(
        left.modifiedAt ?? DateTime(0),
      );
    });
    return items;
  }

  Future<File> save(GifItem item) async {
    if (item.localFile case final localFile?) {
      return localFile;
    }
    final source = item.originalUrl;
    if (source == null) {
      throw StateError('This GIF has no downloadable source.');
    }

    final file = await importUrl(source, suggestedName: item.title);
    await _ensureMetadataLoaded();
    final fileName = _fileName(file.path);
    _displayNames[fileName] = _normalizeDisplayName(item.title);
    final sourceKey = _sourceKey(item);
    if (sourceKey != null) _sourceFiles[sourceKey] = fileName;
    await _persistMetadata();
    return file;
  }

  Future<File> importBytes(
    Uint8List bytes, {
    String suggestedName = 'imported.gif',
  }) {
    return _storeStream(
      Stream.value(bytes),
      suggestedName: suggestedName,
      contentLength: bytes.length,
    );
  }

  Future<File> importFile(File file, {String? suggestedName}) async {
    final stat = await file.stat();
    return _storeStream(
      file.openRead(),
      suggestedName: suggestedName ?? _fileName(file.path),
      contentLength: stat.size,
    );
  }

  Future<File> importUri(Uri uri, {String? suggestedName}) {
    if (uri.isScheme('file')) {
      return importFile(File.fromUri(uri), suggestedName: suggestedName);
    }
    return importUrl(uri, suggestedName: suggestedName);
  }

  Future<File> importUrl(Uri source, {String? suggestedName}) async {
    if (!source.isScheme('http') && !source.isScheme('https')) {
      throw const FormatException(
        'Only HTTP and HTTPS GIF URLs are supported.',
      );
    }

    final request = http.Request('GET', source);
    request.headers['Accept'] = 'image/gif,image/*;q=0.8';
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'GIF download failed with HTTP ${response.statusCode}.',
        uri: source,
      );
    }

    final urlName = source.pathSegments.isEmpty
        ? 'downloaded.gif'
        : source.pathSegments.last;
    return _storeStream(
      response.stream,
      suggestedName: suggestedName ?? urlName,
      contentLength: response.contentLength,
    );
  }

  Future<File> _storeStream(
    Stream<List<int>> stream, {
    required String suggestedName,
    int? contentLength,
  }) async {
    if (contentLength != null && contentLength > _maxGifBytes) {
      throw const FormatException('GIFs must be 64 MB or smaller.');
    }

    await _ensureLibraryDirectory();
    final temporary = File(
      '${libraryDirectory.path}/.giffer-${DateTime.now().microsecondsSinceEpoch}.part',
    );

    try {
      final sink = temporary.openWrite();
      var bytesWritten = 0;
      try {
        await for (final chunk in stream) {
          bytesWritten += chunk.length;
          if (bytesWritten > _maxGifBytes) {
            throw const FormatException('GIFs must be 64 MB or smaller.');
          }
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (!await _hasGifSignature(temporary)) {
        throw const FormatException('The selected content is not a GIF.');
      }

      final digest = (await sha256.bind(temporary.openRead()).first).toString();
      final digestSuffix = '-${digest.substring(0, 10)}.gif';
      await for (final entity in libraryDirectory.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith(digestSuffix)) {
          await entity.setLastModified(DateTime.now());
          await _recordDefaultName(entity, suggestedName);
          return entity;
        }
      }
      final stem = _safeStem(suggestedName);
      final target = File('${libraryDirectory.path}/$stem$digestSuffix');
      if (await target.exists()) {
        await target.setLastModified(DateTime.now());
        await _recordDefaultName(target, suggestedName);
        return target;
      }
      final saved = await temporary.rename(target.path);
      await _recordDefaultName(saved, suggestedName);
      return saved;
    } finally {
      if (await temporary.exists()) {
        await temporary.delete();
      }
    }
  }

  Future<void> delete(GifItem item) async {
    final file = item.localFile;
    if (file != null && await file.exists()) {
      final fileName = _fileName(file.path);
      await file.delete();
      _favoriteFiles.remove(fileName);
      _sourceFiles.removeWhere((_, value) => value == fileName);
      _displayNames.remove(fileName);
      await _persistMetadata();
    }
  }

  Future<void> rename(GifItem item, String displayName) async {
    final localPath = item.localPath;
    if (localPath == null) {
      throw StateError('Only saved GIFs can be renamed.');
    }
    final normalized = _normalizeDisplayName(displayName);
    await _ensureMetadataLoaded();
    _displayNames[_fileName(localPath)] = normalized;
    await _persistMetadata();
  }

  List<GifItem> applyFavoriteState(Iterable<GifItem> items) {
    return items
        .map((item) => item.copyWith(isFavorite: _isFavorite(item)))
        .toList();
  }

  Future<void> setFavorite(
    GifItem item, {
    required bool favorite,
    File? savedFile,
  }) async {
    await _ensureLibraryDirectory();
    await _ensureMetadataLoaded();

    final sourceKey = _sourceKey(item);
    final fileName = savedFile != null
        ? _fileName(savedFile.path)
        : item.localPath != null
        ? _fileName(item.localPath!)
        : sourceKey == null
        ? null
        : _sourceFiles[sourceKey];
    if (fileName == null) {
      throw StateError('The GIF must be saved before it can be favorited.');
    }

    if (favorite) {
      _favoriteFiles.add(fileName);
      if (sourceKey != null) _sourceFiles[sourceKey] = fileName;
    } else {
      _favoriteFiles.remove(fileName);
    }
    await _persistMetadata();
  }

  bool _isFavorite(GifItem item) {
    final localPath = item.localPath;
    if (localPath != null) {
      return _favoriteFiles.contains(_fileName(localPath));
    }
    final sourceKey = _sourceKey(item);
    final fileName = sourceKey == null ? null : _sourceFiles[sourceKey];
    return fileName != null && _favoriteFiles.contains(fileName);
  }

  String? _sourceKey(GifItem item) {
    if (item.provider == GifProvider.library) return null;
    return '${item.provider.name}:${item.id}';
  }

  Future<void> _recordDefaultName(File file, String suggestedName) async {
    await _ensureMetadataLoaded();
    final fileName = _fileName(file.path);
    if (!_displayNames.containsKey(fileName)) {
      _displayNames[fileName] = _normalizeDisplayName(suggestedName);
      await _persistMetadata();
    }
  }

  Future<void> _ensureMetadataLoaded() async {
    if (_metadataLoaded) return;
    _metadataLoaded = true;
    final sourceFile = await _metadataFile.exists()
        ? _metadataFile
        : _legacyFavoritesFile;
    if (!await sourceFile.exists()) return;

    try {
      final decoded = jsonDecode(await sourceFile.readAsString());
      if (decoded is! Map<String, Object?>) return;
      final files = decoded['files'];
      if (files is List) {
        _favoriteFiles.addAll(files.whereType<String>());
      }
      final sources = decoded['sources'];
      if (sources is Map<String, Object?>) {
        for (final entry in sources.entries) {
          if (entry.value is String) {
            _sourceFiles[entry.key] = entry.value! as String;
          }
        }
      }
      final names = decoded['names'];
      if (names is Map<String, Object?>) {
        for (final entry in names.entries) {
          if (entry.value is String) {
            _displayNames[entry.key] = entry.value! as String;
          }
        }
      }
    } on FormatException {
      // A damaged metadata file should not block access to GIF files.
    }
  }

  Future<void> _persistMetadata() {
    final operation = _metadataWrite.then((_) => _writeMetadata());
    _metadataWrite = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _writeMetadata() async {
    await _ensureLibraryDirectory();
    final temporary = File('${_metadataFile.path}.tmp');
    final files = _favoriteFiles.toList()..sort();
    final sources = Map.fromEntries(
      _sourceFiles.entries.toList()
        ..sort((left, right) => left.key.compareTo(right.key)),
    );
    final names = Map.fromEntries(
      _displayNames.entries.toList()
        ..sort((left, right) => left.key.compareTo(right.key)),
    );
    const encoder = JsonEncoder.withIndent('  ');
    await temporary.writeAsString(
      '${encoder.convert({'version': 1, 'files': files, 'sources': sources, 'names': names})}\n',
    );
    await temporary.rename(_metadataFile.path);
    if (Platform.isLinux || Platform.isMacOS) {
      await Process.run('chmod', ['600', _metadataFile.path]);
    }
  }

  Future<void> _ensureLibraryDirectory() async {
    await libraryDirectory.create(recursive: true);
    if (Platform.isLinux || Platform.isMacOS) {
      await Process.run('chmod', ['700', libraryDirectory.parent.path]);
      await Process.run('chmod', ['700', libraryDirectory.path]);
    }
  }

  Future<bool> _hasGifSignature(File file) async {
    final handle = await file.open();
    try {
      final header = await handle.read(6);
      return String.fromCharCodes(header) == 'GIF87a' ||
          String.fromCharCodes(header) == 'GIF89a';
    } finally {
      await handle.close();
    }
  }

  static bool _isGifPath(String path) => path.toLowerCase().endsWith('.gif');

  static String _legacyDisplayName(String path) {
    final fileName = _fileName(path);
    return fileName
        .substring(0, fileName.length - 4)
        .replaceFirst(RegExp(r'-[0-9a-f]{10}$'), '')
        .replaceAll('-', ' ');
  }

  static String _normalizeDisplayName(String value) {
    final withoutExtension = value.replaceFirst(
      RegExp(r'\.gif$', caseSensitive: false),
      '',
    );
    final normalized = withoutExtension.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) {
      throw const FormatException('GIF names cannot be empty.');
    }
    return normalized.length <= 120 ? normalized : normalized.substring(0, 120);
  }

  static String _safeStem(String value) {
    final withoutExtension = value.replaceFirst(
      RegExp(r'\.gif$', caseSensitive: false),
      '',
    );
    final sanitized = withoutExtension
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp('^-+|-+\$'), '');
    return sanitized.isEmpty
        ? 'gif'
        : sanitized.substring(0, sanitized.length.clamp(0, 60));
  }

  static String _fileName(String path) =>
      path.split(Platform.pathSeparator).last;

  static Directory _defaultLibraryDirectory() {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) {
      throw StateError('HOME is not set; cannot locate the Giffer library.');
    }
    return Directory('$home/.giffer/library');
  }
}
