import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/controller/giffer_controller.dart';
import 'src/services/app_config_store.dart';
import 'src/services/app_directories.dart';
import 'src/services/clipboard_service.dart';
import 'src/services/gif_search_service.dart';
import 'src/services/image_memory_policy.dart';
import 'src/services/library_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureGifferImageCache();
  final directories = await AppDirectories.resolve();

  final controller = GifferController(
    configStore: AppConfigStore(rootDirectory: directories.root),
    libraryService: LibraryService(libraryDirectory: directories.library),
    clipboardService: SuperClipboardService(),
    searchService: GifSearchService(),
  );
  await controller.initialize();

  runApp(GifferApp(controller: controller));
}
