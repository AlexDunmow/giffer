import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_config.dart';
import '../models/gif_item.dart';
import '../services/app_config_store.dart';
import '../services/clipboard_service.dart';
import '../services/gif_export_service.dart';
import '../services/gif_search_service.dart';
import '../services/library_service.dart';

class GifferController extends ChangeNotifier {
  static const int maximumSearchResults = 144;

  GifferController({
    required AppConfigStore configStore,
    required LibraryService libraryService,
    required GifClipboardService clipboardService,
    required GifSearchService searchService,
    GifExportService? exportService,
  }) : _configStore = configStore,
       _libraryService = libraryService,
       _clipboardService = clipboardService,
       _searchService = searchService,
       _exportService = exportService ?? GifExportService();

  final AppConfigStore _configStore;
  final LibraryService _libraryService;
  final GifClipboardService _clipboardService;
  final GifSearchService _searchService;
  final GifExportService _exportService;

  bool get canSaveAs => _exportService.isSupported;

  AppConfig config = const AppConfig();
  List<GifItem> library = const [];
  List<GifItem> searchResults = const [];
  SearchCursor _cursor = const SearchCursor();
  String query = '';
  String? searchError;
  String? searchWarning;
  bool searching = false;
  bool loadingMore = false;
  bool importing = false;
  bool hasMore = false;
  final Set<String> busyItemIds = {};
  int _searchGeneration = 0;

  List<GifItem> get favorites =>
      library.where((item) => item.isFavorite).toList();

  Future<void> initialize() async {
    config = await _configStore.load();
    library = await _libraryService.load();
  }

  Future<void> saveConfig(AppConfig next) async {
    await _configStore.save(next);
    config = next;
    notifyListeners();
    if (query.isNotEmpty) await search(query);
  }

  Future<void> search(String nextQuery) async {
    final normalized = nextQuery.trim();
    query = normalized;
    _searchGeneration += 1;
    final generation = _searchGeneration;
    searchResults = const [];
    _cursor = const SearchCursor();
    searchError = null;
    searchWarning = null;
    hasMore = false;

    if (normalized.isEmpty) {
      searching = false;
      notifyListeners();
      return;
    }

    searching = true;
    notifyListeners();
    try {
      final page = await _searchService.search(
        query: normalized,
        config: config,
      );
      if (generation != _searchGeneration) return;
      searchResults = _libraryService
          .applyFavoriteState(page.items)
          .take(maximumSearchResults)
          .toList();
      _cursor = page.cursor;
      hasMore = page.hasMore && searchResults.length < maximumSearchResults;
      searchWarning = page.warning;
    } on GifSearchException catch (error) {
      if (generation != _searchGeneration) return;
      searchError = error.message;
    } on Object {
      if (generation != _searchGeneration) return;
      searchError = 'Search is temporarily unavailable.';
    } finally {
      if (generation == _searchGeneration) {
        searching = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMore() async {
    if (loadingMore || searching || !hasMore || query.isEmpty) return;
    final generation = _searchGeneration;
    loadingMore = true;
    notifyListeners();
    try {
      final page = await _searchService.search(
        query: query,
        config: config,
        cursor: _cursor,
      );
      if (generation != _searchGeneration) return;
      final combined = [
        ...searchResults,
        ..._libraryService.applyFavoriteState(page.items),
      ];
      searchResults = combined.take(maximumSearchResults).toList();
      _cursor = page.cursor;
      hasMore = page.hasMore && searchResults.length < maximumSearchResults;
      searchWarning = page.warning;
    } on GifSearchException catch (error) {
      if (generation == _searchGeneration) searchWarning = error.message;
    } finally {
      if (generation == _searchGeneration) {
        loadingMore = false;
        notifyListeners();
      }
    }
  }

  void suspendTransientWork() {
    _searchGeneration += 1;
    final changed = searching || loadingMore;
    searching = false;
    loadingMore = false;
    if (changed) notifyListeners();
  }

  Future<void> useGif(GifItem item) async {
    if (busyItemIds.contains(item.id)) return;
    busyItemIds.add(item.id);
    notifyListeners();
    try {
      final file = await _libraryService.save(item);
      await _clipboardService.copyGif(file);
      library = await _libraryService.load();
      searchResults = _libraryService.applyFavoriteState(searchResults);
    } finally {
      busyItemIds.remove(item.id);
      notifyListeners();
    }
  }

  Future<bool> saveGifAs(GifItem item) async {
    if (!canSaveAs || busyItemIds.contains(item.id)) return false;
    busyItemIds.add(item.id);
    notifyListeners();
    try {
      final destination = await _exportService.choosePath(item);
      if (destination == null) return false;
      final file = await _libraryService.save(item);
      library = await _libraryService.load();
      searchResults = _libraryService.applyFavoriteState(searchResults);
      await _exportService.saveFile(file, destination);
      return true;
    } finally {
      busyItemIds.remove(item.id);
      notifyListeners();
    }
  }

  Future<void> deleteFromLibrary(GifItem item) async {
    await _libraryService.delete(item);
    library = await _libraryService.load();
    searchResults = _libraryService.applyFavoriteState(searchResults);
    notifyListeners();
  }

  Future<void> renameGif(GifItem item, String displayName) async {
    await _libraryService.rename(item, displayName);
    library = await _libraryService.load();
    notifyListeners();
  }

  Future<void> toggleFavorite(GifItem item) async {
    if (busyItemIds.contains(item.id)) return;
    busyItemIds.add(item.id);
    notifyListeners();
    try {
      final favorite = !item.isFavorite;
      final savedFile = favorite && !item.isLocal
          ? await _libraryService.save(item)
          : item.localFile;
      await _libraryService.setFavorite(
        item,
        favorite: favorite,
        savedFile: savedFile,
      );
      library = await _libraryService.load();
      searchResults = _libraryService.applyFavoriteState(searchResults);
    } finally {
      busyItemIds.remove(item.id);
      notifyListeners();
    }
  }

  Future<void> importBytes(Uint8List bytes, {required String fileName}) {
    return _runImport(
      () => _libraryService.importBytes(bytes, suggestedName: fileName),
    );
  }

  Future<void> importUrl(Uri uri) {
    return _runImport(() => _libraryService.importUrl(uri));
  }

  Future<void> importFromClipboard() async {
    final content = await _clipboardService.readGif();
    if (content == null) {
      throw const FormatException(
        'The clipboard does not contain a GIF or GIF URL.',
      );
    }
    if (content.bytes case final bytes?) {
      return importBytes(
        bytes,
        fileName: content.suggestedName ?? 'pasted.gif',
      );
    }
    if (content.uri case final uri?) {
      return _runImport(
        () => _libraryService.importUri(
          uri,
          suggestedName: content.suggestedName,
        ),
      );
    }
    throw const FormatException(
      'The clipboard does not contain a GIF or GIF URL.',
    );
  }

  Future<void> _runImport(Future<Object> Function() operation) async {
    if (importing) {
      throw const FormatException('Another GIF is already being added.');
    }
    importing = true;
    notifyListeners();
    try {
      await operation();
      library = await _libraryService.load();
    } finally {
      importing = false;
      notifyListeners();
    }
  }
}
