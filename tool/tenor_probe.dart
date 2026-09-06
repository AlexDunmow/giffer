import 'dart:io';

import 'package:giffer/src/models/app_config.dart';
import 'package:giffer/src/services/gif_search_service.dart';

Future<void> main(List<String> arguments) async {
  final query = arguments.isEmpty ? 'hello' : arguments.join(' ');
  try {
    final page = await GifSearchService().search(
      query: query,
      config: const AppConfig(),
    );
    stdout.writeln(
      'Tenor web search returned ${page.items.length} GIFs '
      '(next page: ${page.hasMore}).',
    );
  } on Object catch (error) {
    stderr.writeln('Tenor web search failed: $error');
    exitCode = 1;
  }
}
