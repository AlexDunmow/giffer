import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:giffer/src/controller/giffer_controller.dart';
import 'package:giffer/src/models/gif_item.dart';
import 'package:giffer/src/services/app_config_store.dart';
import 'package:giffer/src/services/clipboard_service.dart';
import 'package:giffer/src/services/gif_export_service.dart';
import 'package:giffer/src/services/gif_search_service.dart';
import 'package:giffer/src/services/library_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final animatedGif = base64Decode(
    'R0lGODlhAgACAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQA'
    'CgAAACwAAAAAAgACAAAIBgABCAQQEAAh+QQBCgABACwAAAAAAgACAIEAAP8AAAAA'
    'AAAAAAAIBgABCAQQEAA7',
  );
  final remoteGif = GifItem(
    id: 'remote',
    title: 'Happy reaction',
    provider: GifProvider.tenor,
    previewUrl: Uri.parse('https://example.test/preview.gif'),
    originalUrl: Uri.parse('https://example.test/original.gif'),
  );

  late Directory root;
  late GifferController controller;
  late _TestExportService exportService;
  late _RecordingClipboard clipboard;
  late List<Uri> downloads;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('giffer-export-');
    exportService = _TestExportService('${root.path}/export.gif');
    clipboard = _RecordingClipboard();
    downloads = [];
    final client = MockClient((request) async {
      downloads.add(request.url);
      return http.Response.bytes(animatedGif, 200);
    });
    addTearDown(client.close);
    controller = GifferController(
      configStore: AppConfigStore(rootDirectory: root),
      libraryService: LibraryService(
        libraryDirectory: Directory('${root.path}/library'),
        client: client,
      ),
      clipboardService: clipboard,
      searchService: GifSearchService(),
      exportService: exportService,
    );
    await controller.initialize();
  });

  tearDown(() async {
    controller.dispose();
    await root.delete(recursive: true);
  });

  test(
    'exports the original animated GIF and keeps it in the library',
    () async {
      expect(await controller.saveGifAs(remoteGif), isTrue);

      expect(downloads, [remoteGif.originalUrl]);
      expect(await File(exportService.destination!).readAsBytes(), animatedGif);
      expect(controller.library.single.title, remoteGif.title);
      expect(
        await controller.library.single.localFile!.readAsBytes(),
        animatedGif,
      );
      expect(clipboard.copies, 0);
      expect(controller.busyItemIds, isEmpty);
    },
  );

  test(
    'exports a renamed favourite locally without downloading or moving it',
    () async {
      await controller.importBytes(animatedGif, fileName: 'original.gif');
      await controller.toggleFavorite(controller.library.single);
      await controller.renameGif(controller.library.single, 'My favourite');
      final item = controller.library.single;

      expect(await controller.saveGifAs(item), isTrue);

      expect(exportService.selectedItem!.title, 'My favourite');
      expect(await File(exportService.destination!).readAsBytes(), animatedGif);
      expect(await item.localFile!.readAsBytes(), animatedGif);
      expect(controller.favorites.single.localPath, item.localPath);
      expect(downloads, isEmpty);
      expect(clipboard.copies, 0);
    },
  );

  test('cancelling does not download, export, or change the library', () async {
    exportService.destination = null;

    expect(await controller.saveGifAs(remoteGif), isFalse);

    expect(downloads, isEmpty);
    expect(controller.library, isEmpty);
    expect(await File('${root.path}/export.gif').exists(), isFalse);
    expect(controller.busyItemIds, isEmpty);
    expect(clipboard.copies, 0);
  });

  test(
    'a pending save prevents duplicate dialogs and copying the same GIF',
    () async {
      exportService.pending = Completer<String?>();
      final operation = controller.saveGifAs(remoteGif);

      expect(controller.busyItemIds, contains(remoteGif.id));
      expect(await controller.saveGifAs(remoteGif), isFalse);
      await controller.useGif(remoteGif);
      expect(exportService.requests, 1);
      expect(downloads, isEmpty);
      expect(clipboard.copies, 0);

      exportService.pending!.complete(null);
      expect(await operation, isFalse);
      expect(controller.busyItemIds, isEmpty);
    },
  );

  test('write failures clear the busy state and allow retrying', () async {
    exportService.destination = '${root.path}/missing/export.gif';

    await expectLater(
      controller.saveGifAs(remoteGif),
      throwsA(isA<FileSystemException>()),
    );

    expect(controller.busyItemIds, isEmpty);
    expect(controller.library, hasLength(1));
    exportService.destination = '${root.path}/retry.gif';
    expect(await controller.saveGifAs(controller.library.single), isTrue);
    expect(await File(exportService.destination!).readAsBytes(), animatedGif);
    expect(clipboard.copies, 0);
  });

  test(
    'saving onto the source file or a link preserves its contents',
    () async {
      await controller.importBytes(animatedGif, fileName: 'original.gif');
      final item = controller.library.single;
      exportService.destination = item.localPath;
      expect(await controller.saveGifAs(item), isTrue);
      expect(await item.localFile!.readAsBytes(), animatedGif);

      if (!Platform.isWindows) {
        final link = await Link(
          '${root.path}/linked.gif',
        ).create(item.localPath!);
        exportService.destination = link.path;
        expect(await controller.saveGifAs(item), isTrue);
        expect(await item.localFile!.readAsBytes(), animatedGif);
      }
    },
  );

  test('overwrites the exact destination chosen in the save dialog', () async {
    final destination = File(exportService.destination!);
    await destination.writeAsString('previous file contents');

    expect(await controller.saveGifAs(remoteGif), isTrue);

    expect(await destination.readAsBytes(), animatedGif);
  });

  test('native dialog suggests a GIF filename and filters GIF files', () async {
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    MethodCall? request;
    messenger.setMockMethodCallHandler(channel, (call) async {
      request = call;
      return '${root.path}/chosen.gif';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(
      await GifExportService().choosePath(remoteGif),
      '${root.path}/chosen.gif',
    );
    expect(request!.method, 'getSavePath');
    expect(request!.arguments['suggestedName'], 'Happy reaction.gif');
    expect(request!.arguments['acceptedTypeGroups'].single['extensions'], [
      'gif',
    ]);
  });

  test('suggested filenames preserve names and remove path characters', () {
    const names = {
      'Happy reaction': 'Happy reaction.gif',
      'Happy.GIF': 'Happy.gif',
      '  déjà vu 😄  ': 'déjà vu 😄.gif',
      '../folder\\name:?.gif': '_folder_name__.gif',
      ' ... ': 'gif.gif',
      '': 'gif.gif',
    };
    for (final entry in names.entries) {
      expect(GifExportService.suggestedFileName(entry.key), entry.value);
    }
  });
}

class _TestExportService extends GifExportService {
  _TestExportService(this.destination);

  String? destination;
  GifItem? selectedItem;
  Completer<String?>? pending;
  int requests = 0;

  @override
  bool get isSupported => true;

  @override
  Future<String?> choosePath(GifItem item) async {
    requests += 1;
    selectedItem = item;
    return pending == null ? destination : await pending!.future;
  }
}

class _RecordingClipboard implements GifClipboardService {
  int copies = 0;

  @override
  Future<void> copyGif(File file) async => copies += 1;

  @override
  Future<ClipboardGifContent?> readGif() async => null;
}
