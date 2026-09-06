import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:giffer/src/controller/giffer_controller.dart';
import 'package:giffer/src/models/app_config.dart';
import 'package:giffer/src/models/gif_item.dart';
import 'package:giffer/src/services/app_config_store.dart';
import 'package:giffer/src/services/clipboard_service.dart';
import 'package:giffer/src/services/gif_search_service.dart';
import 'package:giffer/src/services/library_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('using a remote GIF saves it to the library before copying', () async {
    final root = await Directory.systemTemp.createTemp('giffer-controller-');
    addTearDown(() => root.delete(recursive: true));
    final clipboard = _RecordingClipboard();
    final libraryDirectory = Directory('${root.path}/library');
    final downloadClient = MockClient((request) async {
      final body = request.url.path.contains('url-import')
          ? 'GIF89a-url-import'
          : 'GIF89a-test';
      return http.Response.bytes(body.codeUnits, 200);
    });
    final libraryService = LibraryService(
      libraryDirectory: libraryDirectory,
      client: downloadClient,
    );
    final controller = GifferController(
      configStore: AppConfigStore(rootDirectory: root),
      libraryService: libraryService,
      clipboardService: clipboard,
      searchService: GifSearchService(),
    );
    await controller.initialize();

    final remoteGif = GifItem(
      id: 'remote-1',
      title: 'A remote GIF',
      provider: GifProvider.tenor,
      previewUrl: Uri.parse('https://example.test/preview.gif'),
      originalUrl: Uri.parse('https://example.test/original.gif'),
    );
    await controller.useGif(remoteGif);

    expect(controller.library, hasLength(1));
    expect(controller.library.single.title, 'A remote GIF');
    expect(
      controller.library.single.localPath!.split(Platform.pathSeparator).last,
      startsWith('a-remote-gif-'),
    );
    expect(clipboard.copiedFile, isNotNull);
    expect(await clipboard.copiedFile!.exists(), isTrue);
    expect(clipboard.copiedFile!.path, controller.library.single.localPath);

    await controller.importBytes(
      Uint8List.fromList('GIF87a-upload'.codeUnits),
      fileName: 'uploaded.gif',
    );
    clipboard.pasteContent = ClipboardGifContent(
      bytes: Uint8List.fromList('GIF89a-pasted'.codeUnits),
      suggestedName: 'pasted.gif',
    );
    await controller.importFromClipboard();
    await controller.importUrl(
      Uri.parse('https://example.test/url-import.gif'),
    );
    await controller.importBytes(
      Uint8List.fromList('GIF89a-pasted'.codeUnits),
      fileName: 'same-content-different-name.gif',
    );

    expect(controller.library, hasLength(4));

    await controller.toggleFavorite(remoteGif);
    expect(controller.favorites, hasLength(1));
    expect(controller.library.first.isFavorite, isTrue);
    expect(
      libraryService.applyFavoriteState([remoteGif]).single.isFavorite,
      isTrue,
    );

    final favorite = controller.favorites.single;
    await controller.renameGif(favorite, 'Best reaction');
    expect(controller.favorites.single.title, 'Best reaction');

    final reloadedController = GifferController(
      configStore: AppConfigStore(rootDirectory: root),
      libraryService: LibraryService(
        libraryDirectory: libraryDirectory,
        client: downloadClient,
      ),
      clipboardService: clipboard,
      searchService: GifSearchService(),
    );
    await reloadedController.initialize();
    expect(reloadedController.library.first.isFavorite, isTrue);
    expect(reloadedController.favorites.single.title, 'Best reaction');
    expect(
      await File('${libraryDirectory.path}/.library.json').exists(),
      isTrue,
    );
  });

  test('caps paginated search results', () async {
    final root = await Directory.systemTemp.createTemp('giffer-search-cap-');
    addTearDown(() => root.delete(recursive: true));
    final searchService = _PagedSearchService();
    final controller = GifferController(
      configStore: AppConfigStore(rootDirectory: root),
      libraryService: LibraryService(
        libraryDirectory: Directory('${root.path}/library'),
      ),
      clipboardService: _RecordingClipboard(),
      searchService: searchService,
    );
    await controller.initialize();

    await controller.search('many results');
    while (controller.hasMore) {
      await controller.loadMore();
    }

    expect(
      controller.searchResults,
      hasLength(GifferController.maximumSearchResults),
    );
    expect(searchService.requests, 4);
    expect(controller.hasMore, isFalse);
  });
}

class _RecordingClipboard implements GifClipboardService {
  File? copiedFile;
  ClipboardGifContent? pasteContent;

  @override
  Future<void> copyGif(File file) async {
    copiedFile = file;
  }

  @override
  Future<ClipboardGifContent?> readGif() async => pasteContent;
}

class _PagedSearchService extends GifSearchService {
  int requests = 0;

  @override
  Future<GifSearchPage> search({
    required String query,
    required AppConfig config,
    SearchCursor cursor = const SearchCursor(),
  }) async {
    final page = requests++;
    return GifSearchPage(
      items: List.generate(
        40,
        (index) => GifItem(
          id: '$page-$index',
          title: 'Result $page-$index',
          provider: GifProvider.tenor,
          previewUrl: Uri.parse('https://example.test/$page-$index.gif'),
          originalUrl: Uri.parse('https://example.test/$page-$index.gif'),
        ),
      ),
      cursor: SearchCursor(giphyOffset: page + 1),
      hasMore: true,
    );
  }
}
