import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/api_client.dart';
import 'package:fqapp/services/drama_contract.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('optional fields and empty lists remain valid', () {
    expect(
      dramaDrift(DramaEndpoint.video, {'main_url': 'https://example.test'}),
      isNull,
    );
    expect(
      dramaDrift(DramaEndpoint.detail, {
        'data': {
          '123': {
            'video_data': {'series_title': '剧'},
          },
        },
      }),
      isNull,
    );
    for (final e in [
      DramaEndpoint.comments,
      DramaEndpoint.danmaku,
      DramaEndpoint.hotComments,
    ]) {
      expect(
        dramaDrift(e, {
          'data': {'data_list': []},
        }),
        isNull,
      );
      expect(
        dramaDrift(e, {
          'data': {
            'data_list': {'private': 'token'},
          },
        }),
        '${e.name} data_list=map',
      );
    }
  });
  test('drift only contains constant keys and types', () {
    expect(
      dramaDrift(DramaEndpoint.video, {
        'main_url': 'private',
        'variants': 'secret',
      }),
      'video variants=string',
    );
    expect(
      dramaDrift(DramaEndpoint.detail, {
        'data': {
          'private': {'series_title': 'title', 'celebrities': 'secret'},
        },
      }),
      'detail celebrities=string',
    );
  });
  test('malformed and HTTP responses have distinct categories', () async {
    for (final (status, failure) in [
      (200, ApiFailure.malformed),
      (429, ApiFailure.limited),
      (403, ApiFailure.denied),
      (404, ApiFailure.missing),
      (503, ApiFailure.server),
    ]) {
      final client = MockClient((_) async => http.Response('private', status));
      addTearDown(client.close);
      final api = ApiClient(client: client, baseUrl: 'http://localhost:9000');
      await expectLater(
        api.content('x', tab: '短剧'),
        throwsA(
          isA<ApiException>().having((e) => e.failure, 'category', failure),
        ),
      );
    }
  });
}
