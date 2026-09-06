import 'dart:convert';
import 'dart:io';

import '../models/app_config.dart';

class AppConfigStore {
  AppConfigStore({Directory? rootDirectory})
    : rootDirectory = rootDirectory ?? _defaultRootDirectory();

  final Directory rootDirectory;

  File get configFile => File('${rootDirectory.path}/config.json');

  Future<AppConfig> load() async {
    AppConfig fromDisk = const AppConfig();
    if (await configFile.exists()) {
      try {
        final decoded = jsonDecode(await configFile.readAsString());
        if (decoded is Map<String, Object?>) {
          fromDisk = AppConfig.fromJson(decoded);
        }
      } on FormatException {
        // A malformed config should not prevent access to the local library.
      }
    }

    return fromDisk.copyWith(
      giphyApiKey: fromDisk.giphyApiKey.isNotEmpty
          ? fromDisk.giphyApiKey
          : Platform.environment['GIPHY_API_KEY'] ?? '',
    );
  }

  Future<void> save(AppConfig config) async {
    await rootDirectory.create(recursive: true);
    final temporary = File('${configFile.path}.tmp');
    const encoder = JsonEncoder.withIndent('  ');
    await temporary.writeAsString('${encoder.convert(config.toJson())}\n');
    await temporary.rename(configFile.path);

    if (Platform.isLinux || Platform.isMacOS) {
      await Process.run('chmod', ['700', rootDirectory.path]);
      await Process.run('chmod', ['600', configFile.path]);
    }
  }

  static Directory _defaultRootDirectory() {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) {
      throw StateError('HOME is not set; cannot locate the Giffer library.');
    }
    return Directory('$home/.giffer');
  }
}
