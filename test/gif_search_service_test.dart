import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:giffer/src/models/app_config.dart';
import 'package:giffer/src/models/gif_item.dart';
import 'package:giffer/src/services/gif_search_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('interleaves Tenor and GIPHY results and preserves cursors', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'tenor.com') {
        return http.Response(_tenorBootstrap(), 200);
      }
      if (request.url.host == 'tenor.googleapis.com') {
        expect(request.url.queryParameters['key'], 'web-key');
        expect(request.url.queryParameters['client_key'], 'tenor_web');
        return http.Response(_tenorResponse, 200);
      }
      if (request.url.host == 'api.giphy.com') {
        return http.Response(_giphyResponse, 200);
      }
      return http.Response('not found', 404);
    });
    final service = GifSearchService(client: client);

    final page = await service.search(
      query: 'hello',
      config: const AppConfig(giphyApiKey: 'giphy'),
    );

    expect(page.items, hasLength(2));
    expect(page.items[0].provider, GifProvider.tenor);
    expect(page.items[1].provider, GifProvider.giphy);
    expect(page.cursor.tenorPosition, 'tenor-next');
    expect(page.cursor.giphyOffset, 1);
    expect(page.hasMore, isTrue);
  });

  test('keeps GIPHY results when Tenor fails', () async {
    var tenorRequests = 0;
    final client = MockClient((request) async {
      if (request.url.host == 'tenor.com') {
        return http.Response(_tenorBootstrap(), 200);
      }
      if (request.url.host == 'tenor.googleapis.com') {
        tenorRequests += 1;
        return http.Response('unauthorized', 401);
      }
      return http.Response(_giphyResponse, 200);
    });
    final service = GifSearchService(client: client);

    final page = await service.search(
      query: 'hello',
      config: const AppConfig(giphyApiKey: 'giphy'),
    );

    expect(page.items.single.provider, GifProvider.giphy);
    expect(page.warning, contains('Search source'));
    expect(page.warning, contains('HTTP 401'));
    expect(tenorRequests, 2);
  });
}

String _tenorBootstrap() {
  final config = base64Encode(
    utf8.encode(
      jsonEncode({
        'API_V2_URL': 'https://tenor.googleapis.com/v2',
        'API_V2_KEY': 'web-key',
        'API_V2_CLIENT_KEY': 'tenor_web',
      }),
    ),
  );
  return '<html><script id="data" type="text/x-cache">$config</script></html>';
}

const _tenorResponse = '''
{
  "results": [
    {
      "id": "tenor-1",
      "content_description": "Tenor hello",
      "media_formats": {
        "tinygif": {"url": "https://media.tenor.test/preview.gif"},
        "gif": {
          "url": "https://media.tenor.test/original.gif",
          "dims": [320, 240]
        }
      }
    }
  ],
  "next": "tenor-next"
}
''';

const _giphyResponse = '''
{
  "data": [
    {
      "id": "giphy-1",
      "title": "GIPHY hello",
      "images": {
        "fixed_width_small": {"url": "https://media.giphy.test/preview.gif"},
        "original": {
          "url": "https://media.giphy.test/original.gif",
          "width": "480",
          "height": "270"
        }
      }
    }
  ],
  "pagination": {"count": 1, "total_count": 10}
}
''';
