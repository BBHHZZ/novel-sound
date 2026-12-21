import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/vps_hmac_signer.dart';

void main() {
  const testSecret = 'test-vps-hmac-secret-1234567890';
  const emptySha256 =
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

  group('VpsHmacSigner canonical string & HMAC-SHA256 vectors', () {
    test('empty body SHA-256 matches Rust auth.rs vector', () {
      expect(VpsHmacSigner.sha256Hex(Uint8List(0)), emptySha256);
    });

    test('empty body GET without query matches Rust auth.rs vector', () {
      final canonical = VpsHmacSigner.buildCanonicalString(
        method: 'GET',
        rawPath: '/health',
        rawQuery: '',
        timestampSec: 1700000000,
        nonce: '0123456789abcdef0123456789abcdef',
        body: Uint8List(0),
      );
      expect(
        canonical,
        'GET\n/health\n\n1700000000\n0123456789abcdef0123456789abcdef\n$emptySha256',
      );

      final headers = VpsHmacSigner.signHeaders(
        method: 'GET',
        rawPath: '/health',
        rawQuery: '',
        body: Uint8List(0),
        secret: testSecret,
        timestampSec: 1700000000,
        nonce: '0123456789abcdef0123456789abcdef',
      );
      expect(headers, {
        VpsHmacSigner.timestampHeader: '1700000000',
        VpsHmacSigner.nonceHeader: '0123456789abcdef0123456789abcdef',
        VpsHmacSigner.signatureHeader:
            '1d9d2c34e035b63b718a965cbaecfa39e20e3091c76a707bff59e39b6b0bffa8',
      });
    });

    test('GET with raw query preserves verbatim encoding and order', () {
      const rawQuery = 'q=%E4%B8%AD%E6%96%87+space&tab=3&a=1&b=2%2F3';
      final canonical = VpsHmacSigner.buildCanonicalString(
        method: 'get',
        rawPath: '/api/v1/search',
        rawQuery: '?$rawQuery',
        timestampSec: 1700000123,
        nonce: 'nonce_vec_2_test',
        body: Uint8List(0),
      );
      expect(
        canonical,
        'GET\n/api/v1/search\n$rawQuery\n1700000123\nnonce_vec_2_test\n$emptySha256',
      );

      final headers = VpsHmacSigner.signHeaders(
        method: 'get',
        rawPath: '/api/v1/search',
        rawQuery: rawQuery,
        body: Uint8List(0),
        secret: testSecret,
        timestampSec: 1700000123,
        nonce: 'nonce_vec_2_test',
      );
      expect(
        headers[VpsHmacSigner.signatureHeader],
        '44216b53e1a20c5b229d2c274af04a2c808d13abca3e3c01d4b51f8e3caa2cc1',
      );
    });

    test('POST with non-empty JSON body matches Rust auth.rs vector', () {
      final body = Uint8List.fromList(
        utf8.encode('{"book_id":"7123456","page":1}'),
      );
      expect(
        VpsHmacSigner.sha256Hex(body),
        'abd7724357e8c78f80d4815210a10dbe35acdafc63e4366588f0223f4a0814f5',
      );

      final canonical = VpsHmacSigner.buildCanonicalString(
        method: 'POST',
        rawPath: '/api/v1/comments/42/replies',
        rawQuery: 'count=20&offset=0',
        timestampSec: 1700000456,
        nonce: 'nonce-post-0003',
        body: body,
      );
      expect(
        canonical,
        'POST\n/api/v1/comments/42/replies\ncount=20&offset=0\n1700000456\n'
        'nonce-post-0003\n'
        'abd7724357e8c78f80d4815210a10dbe35acdafc63e4366588f0223f4a0814f5',
      );

      final headers = VpsHmacSigner.signHeaders(
        method: 'POST',
        rawPath: '/api/v1/comments/42/replies',
        rawQuery: 'count=20&offset=0',
        body: body,
        secret: testSecret,
        timestampSec: 1700000456,
        nonce: 'nonce-post-0003',
      );
      expect(
        headers[VpsHmacSigner.signatureHeader],
        '1ef758cbc5740ef3ec7259a4fa4429c1f869e08cb7a3b1217357e1a08a026c87',
      );
    });

    test('normalizes empty and relative rawPath to leading slash', () {
      final emptyPath = VpsHmacSigner.buildCanonicalString(
        method: 'GET',
        rawPath: '',
        rawQuery: '',
        timestampSec: 1700000000,
        nonce: 'nonce_1234',
        body: Uint8List(0),
      );
      expect(emptyPath.split('\n')[1], '/');

      final relPath = VpsHmacSigner.buildCanonicalString(
        method: 'GET',
        rawPath: 'api/v1/books',
        rawQuery: '',
        timestampSec: 1700000000,
        nonce: 'nonce_1234',
        body: Uint8List(0),
      );
      expect(relPath.split('\n')[1], '/api/v1/books');
    });

    test('generateNonce produces 32 lowercase hex characters', () {
      final a = VpsHmacSigner.generateNonce();
      final b = VpsHmacSigner.generateNonce();
      expect(a, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(b, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(a, isNot(b));
    });
  });

  group('VpsHmacSigner.stripLocalParams', () {
    test('removes _playback_purpose while preserving raw encoding & order', () {
      final input = Uri.parse(
        'http://127.0.0.1:18921/api/v1/videos/123'
        '?z=%E4%B8%AD%E6%96%87+a&_playback_purpose=foreground&a=1%2F2&empty=',
      );
      final cleaned = VpsHmacSigner.stripLocalParams(input);
      expect(
        cleaned.toString(),
        'http://127.0.0.1:18921/api/v1/videos/123'
        '?z=%E4%B8%AD%E6%96%87+a&a=1%2F2&empty=',
      );
    });

    test('drops query delimiter when _playback_purpose is the only param', () {
      final input = Uri.parse(
        'http://127.0.0.1:18921/api/v1/videos/123?_playback_purpose=prefetch#p1',
      );
      final cleaned = VpsHmacSigner.stripLocalParams(input);
      expect(cleaned.toString(), 'http://127.0.0.1:18921/api/v1/videos/123#p1');
      expect(cleaned.hasQuery, isFalse);
    });

    test('leaves URI unchanged when _playback_purpose is absent', () {
      final input = Uri.parse(
        'http://127.0.0.1:18921/api/v1/search?q=%E4%B8%AD&page=2',
      );
      final cleaned = VpsHmacSigner.stripLocalParams(input);
      expect(cleaned.toString(), input.toString());
    });
  });

  group('VpsHmacSigner.signedResourceBase', () {
    test(
      'uses quantized 15-min bucket exp, valid SRC-CAP HMAC, trailing /',
      () {
        final t1 = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
        final t2 = DateTime.fromMillisecondsSinceEpoch(1700000099 * 1000);
        final tNextBucket = DateTime.fromMillisecondsSinceEpoch(
          1700000100 * 1000,
        );

        final base1 = VpsHmacSigner.signedResourceBase(
          'https://vps.example.com///',
          testSecret,
          now: t1,
        );
        final base2 = VpsHmacSigner.signedResourceBase(
          'https://vps.example.com',
          testSecret,
          now: t2,
        );
        final baseNext = VpsHmacSigner.signedResourceBase(
          'https://vps.example.com',
          testSecret,
          now: tNextBucket,
        );

        expect(
          base1,
          'https://vps.example.com/_signed/1700001000/'
          '3ebcce2f80005ca5ec10992acdafbf4ce37e7dabfaaffa773946ccf17b183150/',
        );
        expect(base1.endsWith('/'), isTrue);
        // Same 15-minute bucket yields an identical cache-friendly prefix.
        expect(base2, base1);
        // Next 15-minute bucket advances expiry by exactly 900s.
        final expectedNextSig = VpsHmacSigner.hmacSha256Hex(
          testSecret,
          'SRC-CAP\n1700001900',
        );
        expect(
          baseNext,
          'https://vps.example.com/_signed/1700001900/$expectedNextSig/',
        );
        expect(baseNext.endsWith('/'), isTrue);
      },
    );
  });
}
