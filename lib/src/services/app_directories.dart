import 'dart:io';

import 'package:path_provider/path_provider.dart';

class AppDirectories {
  const AppDirectories({required this.root, required this.library});

  final Directory root;
  final Directory library;

  static Future<AppDirectories> resolve() async {
    final Directory root;
    if (Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home == null || home.isEmpty) {
        throw StateError('HOME is not set; cannot locate Giffer storage.');
      }
      root = Directory('$home/.giffer');
    } else {
      root = await getApplicationSupportDirectory();
    }

    return AppDirectories(
      root: root,
      library: Directory('${root.path}${Platform.pathSeparator}library'),
    );
  }
}
