import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:giffer/src/app.dart';
import 'package:giffer/src/controller/giffer_controller.dart';
import 'package:giffer/src/models/gif_item.dart';
import 'package:giffer/src/services/app_config_store.dart';
import 'package:giffer/src/services/clipboard_service.dart';
import 'package:giffer/src/services/gif_export_service.dart';
import 'package:giffer/src/services/gif_search_service.dart';
import 'package:giffer/src/services/library_service.dart';
import 'package:giffer/src/widgets/gif_grid.dart';

void main() {
  late Directory root;
  late GifferController controller;
  late _FakeExportService exportService;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('giffer-widget-');
    exportService = _FakeExportService();
    controller = GifferController(
      configStore: AppConfigStore(rootDirectory: root),
      libraryService: LibraryService(
        libraryDirectory: Directory('${root.path}/library'),
      ),
      clipboardService: _FakeClipboard(),
      searchService: GifSearchService(),
      exportService: exportService,
    );
    await controller.initialize();
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  testWidgets('opens to an empty local library', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GifferApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('GIFFER'), findsOneWidget);
    expect(find.text('My library'), findsNWidgets(2));
    expect(find.text('No saved GIFs'), findsOneWidget);
    expect(find.text('SEARCH GIFS'), findsOneWidget);
    expect(find.text('Search library'), findsOneWidget);

    await tester.tap(find.text('Favourites'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('No favourites yet'), findsOneWidget);

    await tester.tap(find.text('My library').first);
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Upload GIF'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('From URL'), findsOneWidget);
  });

  testWidgets('compact mobile search view fits without source branding', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(560, 440));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GifferApp(controller: controller));

    await tester.tap(find.text('Search'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Search GIFs'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final shortcuts = tester.widget<CallbackShortcuts>(
      find.byType(CallbackShortcuts),
    );
    expect(
      shortcuts.bindings.keys,
      isNot(
        contains(const SingleActivator(LogicalKeyboardKey.keyV, control: true)),
      ),
    );

    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('GIPHY API KEY'), findsOneWidget);
    expect(find.textContaining('TENOR'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  bool navSelected(WidgetTester tester, String label) {
    final text = tester.widget<Text>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.data == label &&
            widget.style?.fontSize == 11,
      ),
    );
    return text.style?.fontWeight == FontWeight.w700;
  }

  testWidgets('compact layout swipes between views and keeps their state', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(560, 440));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    controller.library = [
      for (var index = 0; index < 12; index++)
        GifItem(
          id: 'gif-$index',
          title: 'GIF $index',
          provider: GifProvider.library,
          previewUrl: null,
          originalUrl: null,
          localPath: '/missing/$index.gif',
        ),
    ];
    await tester.pumpWidget(GifferApp(controller: controller));
    await tester.pump();

    ScrollPosition libraryScroll() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(GifGrid),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    await tester.drag(find.byType(GifGrid), const Offset(0, -150));
    await tester.pumpAndSettle();
    final libraryOffset = libraryScroll().pixels;
    expect(libraryOffset, greaterThan(0));

    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);
    expect(navSelected(tester, 'Favourites'), isTrue);
    expect(navSelected(tester, 'Library'), isFalse);

    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(find.text('Search GIFs'), findsOneWidget);
    expect(navSelected(tester, 'Search'), isTrue);

    await tester.drag(find.byType(PageView), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);
    expect(navSelected(tester, 'Favourites'), isTrue);

    await tester.drag(find.byType(PageView), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.byType(GifGrid), findsOneWidget);
    expect(navSelected(tester, 'Library'), isTrue);
    expect(libraryScroll().pixels, libraryOffset);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact bottom navigation stays in sync with swiping', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(560, 440));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GifferApp(controller: controller));
    await tester.pump();

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Search GIFs'), findsOneWidget);
    expect(navSelected(tester, 'Search'), isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);

    await tester.drag(find.byType(PageView), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);
    expect(navSelected(tester, 'Favourites'), isTrue);
    expect(tester.testTextInput.hasAnyClients, isFalse);

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('No saved GIFs'), findsOneWidget);
    expect(navSelected(tester, 'Library'), isTrue);

    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);
    expect(navSelected(tester, 'Favourites'), isTrue);
  });

  testWidgets('wide layout does not swipe between views', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GifferApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(PageView), findsNothing);
    await tester.drag(find.text('No saved GIFs'), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(find.text('No saved GIFs'), findsOneWidget);
    expect(find.text('No favourites yet'), findsNothing);
  });

  testWidgets('library tiles do not repeat their saved status', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GifGrid(
            items: const [
              GifItem(
                id: 'saved-gif',
                title: 'Saved GIF',
                provider: GifProvider.library,
                previewUrl: null,
                originalUrl: null,
                localPath: '/missing/saved.gif',
              ),
            ],
            busyItemIds: const {},
            onUse: (_) {},
            onToggleFavorite: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('Add to favourites'), findsOneWidget);
    expect(find.text('SAVED'), findsNothing);

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<ResizeImage>());
    final provider = image.image as ResizeImage;
    expect(provider.width, inInclusiveRange(1, 512));
  });

  for (final view in ['My library', 'Favourites', 'Search']) {
    testWidgets('$view offers Save As without copying the GIF', (tester) async {
      await tester.binding.setSurfaceSize(const Size(560, 440));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final item = GifItem(
        id: 'save-as-gif',
        title: 'Save this GIF',
        provider: view == 'Search' ? GifProvider.tenor : GifProvider.library,
        previewUrl: Uri.parse('https://example.test/preview.gif'),
        originalUrl: Uri.parse('https://example.test/original.gif'),
        localPath: view == 'Search' ? null : '/missing/saved.gif',
        isFavorite: true,
      );
      controller.library = [item];
      controller.query = 'reaction';
      controller.searchResults = [item];
      await tester.pumpWidget(GifferApp(controller: controller));
      if (view != 'My library') {
        await tester.tap(find.text(view).last);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byTooltip('GIF actions'));
      await tester.pumpAndSettle();
      expect(find.text('Save As…'), findsOneWidget);
      expect(
        find.text('Rename'),
        view == 'Search' ? findsNothing : findsOneWidget,
      );

      await tester.tap(find.text('Save As…'));
      await tester.pumpAndSettle();

      expect(exportService.selectedItem, same(item));
      expect(find.text('GIF saved'), findsNothing);
      expect(find.text('GIF copied and saved'), findsNothing);
      expect(controller.busyItemIds, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Save As errors describe saving and clear the busy state', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(560, 440));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    controller.library = [
      const GifItem(
        id: 'failed-export',
        title: 'GIF',
        provider: GifProvider.library,
        previewUrl: null,
        originalUrl: null,
        localPath: '/missing/saved.gif',
      ),
    ];
    exportService.error = const FileSystemException('Cannot save');
    await tester.pumpWidget(GifferApp(controller: controller));

    await tester.tap(find.byTooltip('GIF actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save As…'));
    await tester.pumpAndSettle();

    expect(find.text('That GIF could not be saved.'), findsOneWidget);
    expect(find.text('GIF saved'), findsNothing);
    expect(controller.busyItemIds, isEmpty);
  });

  testWidgets('hidden lifecycle unmounts GIFs until the app is visible', (
    tester,
  ) async {
    controller.library = [
      const GifItem(
        id: 'pixel',
        title: 'Pixel',
        provider: GifProvider.library,
        previewUrl: null,
        originalUrl: null,
        localPath: '/missing/pixel.gif',
      ),
    ];
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GifferApp(controller: controller));

    expect(find.byType(Image), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();

    expect(find.byKey(const ValueKey('suspended')), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.byType(Image), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('native tray hide and reopen unloads and restores GIFs', (
    tester,
  ) async {
    controller.library = [
      const GifItem(
        id: 'pixel',
        title: 'Pixel',
        provider: GifProvider.library,
        previewUrl: null,
        originalUrl: null,
        localPath: '/missing/pixel.gif',
      ),
    ];
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GifferApp(controller: controller));

    expect(find.byType(Image), findsOneWidget);

    final messenger = tester.binding.defaultBinaryMessenger;
    final hideResponseFuture = messenger.handlePlatformMessage(
      'dev.giffer/window',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('prepareToHide'),
      ),
      null,
    );
    await tester.pump();
    final hideResponse = await hideResponseFuture;
    expect(const StandardMethodCodec().decodeEnvelope(hideResponse!), isNull);

    expect(find.byKey(const ValueKey('suspended')), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    final restoreResponse = await messenger.handlePlatformMessage(
      'dev.giffer/window',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('restoreAfterShow'),
      ),
      null,
    );
    expect(
      const StandardMethodCodec().decodeEnvelope(restoreResponse!),
      isNull,
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('suspended')), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _FakeClipboard implements GifClipboardService {
  @override
  Future<void> copyGif(File file) async {}

  @override
  Future<ClipboardGifContent?> readGif() async => null;
}

class _FakeExportService extends GifExportService {
  GifItem? selectedItem;
  Object? error;

  @override
  bool get isSupported => true;

  @override
  Future<String?> choosePath(GifItem item) async {
    selectedItem = item;
    if (error case final error?) throw error;
    return null;
  }
}
