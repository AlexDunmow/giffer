import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../models/app_config.dart';
import '../models/gif_item.dart';

class SearchCursor {
  const SearchCursor({
    this.tenorPosition,
    this.giphyOffset = 0,
    this.tenorExhausted = false,
    this.giphyExhausted = false,
  });

  final String? tenorPosition;
  final int giphyOffset;
  final bool tenorExhausted;
  final bool giphyExhausted;
}

class GifSearchPage {
  const GifSearchPage({
    required this.items,
    required this.cursor,
    required this.hasMore,
    this.warning,
  });

  final List<GifItem> items;
  final SearchCursor cursor;
  final bool hasMore;
  final String? warning;
}

class GifSearchService {
  GifSearchService({http.Client? client}) : _client = client ?? http.Client();

  static const _pageSize = 24;
  static final _tenorBootstrapUri = Uri.https('tenor.com', '/');
  static const _webHeaders = {
    'Accept': 'text/html,application/xhtml+xml,application/json',
    'User-Agent':
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
        'Chrome/140.0 Safari/537.36 Giffer/1.0',
  };
  final http.Client _client;
  _TenorWebConfig? _tenorWebConfig;

  Future<GifSearchPage> search({
    required String query,
    required AppConfig config,
    SearchCursor cursor = const SearchCursor(),
  }) async {
    final tenorFuture = !cursor.tenorExhausted
        ? _searchTenor(query, cursor.tenorPosition)
        : Future.value(
            _ProviderPage(
              items: const [],
              next: cursor.tenorPosition,
              exhausted: true,
            ),
          );
    final giphyFuture = config.hasGiphy && !cursor.giphyExhausted
        ? _searchGiphy(query, config.giphyApiKey, cursor.giphyOffset)
        : Future.value(
            _ProviderPage(
              items: const [],
              next: cursor.giphyOffset.toString(),
              exhausted: true,
            ),
          );

    final settled = await Future.wait([
      _settle('Search source', tenorFuture),
      _settle('GIPHY', giphyFuture),
    ]);
    final tenor = settled[0];
    final giphy = settled[1];
    final items = _interleave(tenor.page?.items ?? [], giphy.page?.items ?? []);
    final errors = [tenor.error, giphy.error].whereType<String>().toList();

    if (items.isEmpty && errors.isNotEmpty) {
      throw GifSearchException(errors.join(' '));
    }

    final tenorPage = tenor.page;
    final giphyPage = giphy.page;
    final nextCursor = SearchCursor(
      tenorPosition: tenorPage?.next ?? cursor.tenorPosition,
      giphyOffset: int.tryParse(giphyPage?.next ?? '') ?? cursor.giphyOffset,
      tenorExhausted: tenorPage?.exhausted ?? cursor.tenorExhausted,
      giphyExhausted:
          !config.hasGiphy || (giphyPage?.exhausted ?? cursor.giphyExhausted),
    );

    return GifSearchPage(
      items: items,
      cursor: nextCursor,
      hasMore: !nextCursor.tenorExhausted || !nextCursor.giphyExhausted,
      warning: errors.isEmpty ? null : errors.join(' '),
    );
  }

  Future<_SettledPage> _settle(
    String provider,
    Future<_ProviderPage> request,
  ) async {
    try {
      return _SettledPage(page: await request);
    } on Object catch (error) {
      return _SettledPage(error: '$provider: ${_readableError(error)}');
    }
  }

  Future<_ProviderPage> _searchTenor(String query, String? position) async {
    Uri searchUri(_TenorWebConfig credentials) {
      return credentials.apiBase.replace(
        pathSegments: [...credentials.apiBase.pathSegments, 'search'],
        queryParameters: {
          'q': query,
          'key': credentials.apiKey,
          'client_key': credentials.clientKey,
          'limit': '$_pageSize',
          'contentfilter': 'medium',
          'media_filter': 'gif,tinygif',
          if (position != null && position.isNotEmpty) 'pos': position,
        },
      );
    }

    var credentials = await _loadTenorWebConfig();
    var response = await _client.get(
      searchUri(credentials),
      headers: _webHeaders,
    );
    if (response.statusCode == 401 || response.statusCode == 403) {
      _tenorWebConfig = null;
      credentials = await _loadTenorWebConfig();
      response = await _client.get(
        searchUri(credentials),
        headers: _webHeaders,
      );
    }
    final json = _decodeResponse(response, 'Search source');
    final rawResults = json['results'];
    if (rawResults is! List) {
      throw const FormatException(
        'The search source returned invalid results.',
      );
    }

    final items = rawResults
        .whereType<Map<String, Object?>>()
        .map(_parseTenorItem)
        .whereType<GifItem>()
        .toList();
    final next = json['next']?.toString();
    return _ProviderPage(
      items: items,
      next: next,
      exhausted: items.isEmpty || next == null || next.isEmpty,
    );
  }

  Future<_TenorWebConfig> _loadTenorWebConfig() async {
    if (_tenorWebConfig case final cached?) return cached;

    final response = await _client.get(
      _tenorBootstrapUri,
      headers: _webHeaders,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GifSearchException(
        'Search setup failed with HTTP ${response.statusCode}.',
      );
    }

    final document = html_parser.parse(response.body);
    final encodedConfig = document.querySelector('script#data')?.text.trim();
    if (encodedConfig == null || encodedConfig.isEmpty) {
      throw const FormatException(
        'Search setup did not contain provider configuration.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(
        utf8.decode(base64.decode(base64.normalize(encodedConfig))),
      );
    } on Object {
      throw const FormatException('Search provider configuration was invalid.');
    }
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Search provider configuration was invalid.');
    }

    final apiBase = Uri.tryParse(decoded['API_V2_URL']?.toString() ?? '');
    final apiKey = decoded['API_V2_KEY']?.toString() ?? '';
    final clientKey = decoded['API_V2_CLIENT_KEY']?.toString() ?? '';
    if (apiBase == null ||
        apiBase.scheme != 'https' ||
        apiBase.host.isEmpty ||
        apiKey.isEmpty ||
        clientKey.isEmpty) {
      throw const FormatException(
        'Search provider configuration did not include a usable endpoint.',
      );
    }

    return _tenorWebConfig = _TenorWebConfig(
      apiBase: apiBase,
      apiKey: apiKey,
      clientKey: clientKey,
    );
  }

  Future<_ProviderPage> _searchGiphy(
    String query,
    String apiKey,
    int offset,
  ) async {
    final uri = Uri.https('api.giphy.com', '/v1/gifs/search', {
      'api_key': apiKey,
      'q': query,
      'limit': '$_pageSize',
      'offset': '$offset',
      'rating': 'pg-13',
      'bundle': 'messaging_non_clips',
    });
    final response = await _client.get(uri);
    final json = _decodeResponse(response, 'GIPHY');
    final rawResults = json['data'];
    if (rawResults is! List) {
      throw const FormatException('GIPHY returned an invalid result list.');
    }

    final items = rawResults
        .whereType<Map<String, Object?>>()
        .map(_parseGiphyItem)
        .whereType<GifItem>()
        .toList();
    final pagination = json['pagination'] as Map<String, Object?>? ?? const {};
    final count = _asInt(pagination['count']) ?? items.length;
    final total = _asInt(pagination['total_count']);
    final nextOffset = offset + count;
    return _ProviderPage(
      items: items,
      next: '$nextOffset',
      exhausted:
          items.isEmpty ||
          count == 0 ||
          nextOffset >= 5000 ||
          (total != null && nextOffset >= total),
    );
  }

  Map<String, Object?> _decodeResponse(http.Response response, String name) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GifSearchException(
        '$name request failed with HTTP ${response.statusCode}.',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, Object?>) {
      throw FormatException('$name returned an invalid response.');
    }
    return decoded;
  }

  GifItem? _parseTenorItem(Map<String, Object?> json) {
    final formats = json['media_formats'] as Map<String, Object?>?;
    final preview = formats?['tinygif'] as Map<String, Object?>?;
    final original = formats?['gif'] as Map<String, Object?>?;
    final previewUri = Uri.tryParse(preview?['url']?.toString() ?? '');
    final originalUri = Uri.tryParse(original?['url']?.toString() ?? '');
    if (previewUri == null || originalUri == null) return null;
    final dimensions = original?['dims'] as List<Object?>?;

    return GifItem(
      id: json['id']?.toString() ?? originalUri.toString(),
      title: json['content_description']?.toString() ?? 'GIF',
      provider: GifProvider.tenor,
      previewUrl: previewUri,
      originalUrl: originalUri,
      width: dimensions?.isNotEmpty == true ? _asInt(dimensions![0]) : null,
      height: dimensions != null && dimensions.length > 1
          ? _asInt(dimensions[1])
          : null,
    );
  }

  GifItem? _parseGiphyItem(Map<String, Object?> json) {
    final images = json['images'] as Map<String, Object?>?;
    final preview =
        (images?['fixed_width_small'] ?? images?['downsized'])
            as Map<String, Object?>?;
    final original = images?['original'] as Map<String, Object?>?;
    final previewUri = Uri.tryParse(preview?['url']?.toString() ?? '');
    final originalUri = Uri.tryParse(original?['url']?.toString() ?? '');
    if (previewUri == null || originalUri == null) return null;

    return GifItem(
      id: json['id']?.toString() ?? originalUri.toString(),
      title: json['title']?.toString() ?? 'GIPHY GIF',
      provider: GifProvider.giphy,
      previewUrl: previewUri,
      originalUrl: originalUri,
      width: _asInt(original?['width']),
      height: _asInt(original?['height']),
    );
  }

  List<GifItem> _interleave(List<GifItem> left, List<GifItem> right) {
    final result = <GifItem>[];
    final longest = left.length > right.length ? left.length : right.length;
    for (var index = 0; index < longest; index++) {
      if (index < left.length) result.add(left[index]);
      if (index < right.length) result.add(right[index]);
    }
    return result;
  }

  int? _asInt(Object? value) => switch (value) {
    int number => number,
    String text => int.tryParse(text),
    _ => null,
  };

  String _readableError(Object error) {
    if (error is GifSearchException) return error.message;
    if (error is FormatException) return error.message;
    return 'Search is temporarily unavailable.';
  }
}

class GifSearchException implements Exception {
  const GifSearchException(this.message);
  final String message;

  @override
  String toString() => message;
}

class _ProviderPage {
  const _ProviderPage({
    required this.items,
    required this.next,
    required this.exhausted,
  });

  final List<GifItem> items;
  final String? next;
  final bool exhausted;
}

class _SettledPage {
  const _SettledPage({this.page, this.error});
  final _ProviderPage? page;
  final String? error;
}

class _TenorWebConfig {
  const _TenorWebConfig({
    required this.apiBase,
    required this.apiKey,
    required this.clientKey,
  });

  final Uri apiBase;
  final String apiKey;
  final String clientKey;
}
