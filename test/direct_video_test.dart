import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/video_source/direct_video.dart';
import 'package:kazumi/services/video_source/video_source_format.dart';

void main() {
  test('classifies explicit HTTP media paths with parameters', () {
    expect(
      directVideoFormat('https://example.org/M.M3U8?a=1#f'),
      VideoSourceFormat.hls,
    );
    expect(
      directVideoFormat('https://example.org/1.mp4'),
      VideoSourceFormat.auto,
    );
  });
  test('keeps landing pages and non-web paths in the normal resolver', () {
    for (final url in [
      'data:text/plain,a.m3u8',
      'blob:https://example.org/abc.mp4',
      'https://example.org/watch?video=https://example.org/m.m3u8',
      'https://user@example.org/a.mp4',
      'wrong',
      '/page.mp4',
      'https://example.org/watch',
    ]) {
      expect(directVideoFormat(url), isNull, reason: url);
    }
  });
  test('only native GET playlist requests can be used directly', () {
    const url = 'https://example.org/a.m3u8?a=1';
    expect(androidMediaRequest(url, 'GET', null), VideoSourceFormat.hls);
    for (final m in ['POST', 'HEAD', null]) {
      expect(androidMediaRequest(url, m, null), isNull);
    }
    expect(
      androidMediaRequest('https://doubleclick.net/video.m3u8', 'GET', null),
      isNull,
    );
  });
  test('skip segments and unrequested media files', () {
    const range = {'Range': 'bytes=0-'};
    const url = 'https://example.org/v.mp4';
    expect(androidMediaRequest(url, 'GET', null), isNull);
    expect(androidMediaRequest(url, 'GET', range), VideoSourceFormat.auto);
    expect(
      androidMediaRequest('https://example.org/a.ts', 'GET', range),
      isNull,
    );
  });
}
