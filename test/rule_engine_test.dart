import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/request/core/network_exception.dart';
import 'package:kazumi/services/plugin/rule_engine.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';
import 'package:kazumi/services/plugin/xpath_rule_strategy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const xpathResponse = '''
<html>
  <article class="result"><h2><a href="/video/alpha">Alpha</a></h2></article>
  <div class="road"><a href="/play/alpha-1">第1集</a></div>
</html>
''';
  final apiSearchFixture = jsonEncode({
    'data': [
      {'name': 'API result', 'id': 'api-id'},
    ],
  });
  final apiChapterFixture = jsonEncode({
    'data': {
      'roads': [
        {
          'name': 'API road',
          'episodes': [
            {'name': 'Episode 1', 'url': '/api-play/1'},
          ],
        },
      ],
    },
  });

  for (final searchMode in [RuleMode.xpath, RuleMode.api]) {
    for (final chapterMode in [RuleMode.xpath, RuleMode.api]) {
      test('supports $searchMode search with $chapterMode chapters', () async {
        final executor = _FakeExecutor([
          searchMode == RuleMode.api ? apiSearchFixture : xpathResponse,
          chapterMode == RuleMode.api ? apiChapterFixture : xpathResponse,
        ]);
        final engine = RuleEngine(
          requestExecutor: executor,
          logFailures: false,
        );
        final config = _config(
          searchMode: searchMode,
          chapterMode: chapterMode,
        );

        final search = await engine.search(config, 'test keyword');
        final chapters = await engine.queryChapters(
          config,
          search.response.data.first.src,
        );

        expect(search.rawResponse, isNotEmpty);
        expect(search.matchedFragments, isNotEmpty);
        expect(search.diagnostics, isEmpty);
        expect(chapters.rawResponse, isNotEmpty);
        expect(chapters.diagnostics, isEmpty);
        expect(chapters.roads, isNotEmpty);
        expect(executor.requests, hasLength(2));
      });
    }
  }

  group('playlist requests', () {
    const timeout = NetworkException(
      type: NetworkExceptionType.connectionTimeout,
      message: 'connection timed out',
    );
    const dropped = NetworkException(
      type: NetworkExceptionType.connectionError,
      message: 'connection closed',
    );
    final config = _config(
      searchMode: RuleMode.xpath,
      chapterMode: RuleMode.xpath,
    );

    Future<RuleChapterTrace> fetch(
      _FakeExecutor executor, {
      CancelToken? token,
      RuleExecutionConfig? rule,
    }) =>
        RuleEngine(requestExecutor: executor, logFailures: false)
            .queryChapters(rule ?? config, '/show', cancelToken: token);

    for (final failure in [timeout, dropped]) {
      test('recovers after one GET ${failure.type.name}', () async {
        final executor = _FakeExecutor([failure, xpathResponse]);
        final result = await fetch(executor);
        expect(result.roads, hasLength(1));
        expect(executor.requests, hasLength(2));
        expect(executor.requests.last, same(executor.requests.first));
        expect(executor.connectTimeouts, [const Duration(seconds: 4), null]);
      });
    }

    test('stops after two failures, preserving the last cause', () async {
      final executor = _FakeExecutor([timeout, dropped, xpathResponse]);
      await expectLater(
          fetch(executor),
          throwsA(isA<ChapterErrorException>()
              .having((e) => e.cause, 'cause', same(dropped))));
      expect(executor.requests, hasLength(2));
    });

    test('does not retry a POST, HTTP rejection, or empty playlist', () async {
      final api =
          _config(searchMode: RuleMode.xpath, chapterMode: RuleMode.api);
      api.chapterApiConfig.request.method = 'POST';
      final post = _FakeExecutor([timeout, apiChapterFixture]);
      await expectLater(
          fetch(post, rule: api), throwsA(isA<ChapterErrorException>()));
      expect(post.connectTimeouts, [null]);
      for (final response in [_badResponse('forbidden'), '<html></html>']) {
        final executor = _FakeExecutor([response, xpathResponse]);
        await expectLater(
            fetch(executor), throwsA(isA<ChapterErrorException>()));
        expect(executor.requests, hasLength(1));
      }
    });

    test('does not retry a cancelled lookup', () async {
      final token = CancelToken();
      final executor = _FakeExecutor([dropped, xpathResponse]);
      final result = fetch(executor, token: token);
      token.cancel();
      await expectLater(
          result,
          throwsA(isA<NetworkException>()
              .having((e) => e.type, 'type', NetworkExceptionType.cancel)));
      expect(executor.requests, hasLength(1));
      await executor.tokens.single!.whenCancel;
      await expectLater(
          fetch(executor, token: token), throwsA(isA<NetworkException>()));
      expect(executor.requests, hasLength(1));
    });

    test('cancel releases the caller even when the server stays silent',
        () async {
      final pending = Completer<String>();
      final executor = _FakeExecutor([pending.future, xpathResponse]);
      final token = CancelToken();
      final result = fetch(executor, token: token);
      token.cancel();
      await expectLater(
          result,
          throwsA(isA<NetworkException>()
              .having((e) => e.type, 'type', NetworkExceptionType.cancel)));
      expect(executor.tokens.single!.isCancelled, isTrue);
      pending.completeError(timeout);
      await Future<void>.delayed(Duration.zero);
      expect(executor.requests, hasLength(1));
    });

    testWidgets('both attempts share one deadline and abort only their own I/O',
        (tester) async {
      final caller = CancelToken();
      final first = Completer<String>();
      final second = Completer<String>();
      final executor = _FakeExecutor([first.future, second.future]);
      final result = expectLater(
          fetch(executor, token: caller),
          throwsA(isA<ChapterErrorException>().having(
              (e) => e.cause,
              'cause',
              isA<NetworkException>().having((e) => e.type, 'type',
                  NetworkExceptionType.receiveTimeout))));
      await tester.pump(const Duration(seconds: 4));
      first.completeError(timeout);
      await tester.pump();
      expect(executor.requests, hasLength(2));
      await tester.pump(const Duration(seconds: 8));
      await result;
      expect(executor.tokens.last!.isCancelled, isTrue);
      expect(caller.isCancelled, isFalse);
      second.complete(xpathResponse);
      await tester.pump();
      expect(executor.requests, hasLength(2));
    });
  });

  test('API search never turns a non-JSON captcha page into captcha flow',
      () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(['<html>captcha</html>']),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(
          searchMode: RuleMode.api,
          chapterMode: RuleMode.xpath,
          antiCrawler: _antiCrawler(),
        ),
        'keyword',
      ),
      throwsA(isA<SearchErrorException>()),
    );
  });

  test('maps an empty relative search XPath to a typed parse error', () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor([xpathResponse]),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(
          searchMode: RuleMode.xpath,
          chapterMode: RuleMode.xpath,
          searchName: '',
        ),
        'keyword',
      ),
      throwsA(
        isA<SearchErrorException>().having(
              (error) => error.cause,
              'cause',
              isA<XPathRuleFormatException>()
                  .having(
                    (error) => error.kind,
                    'kind',
                    XPathRuleFormatKind.invalidSelector,
                  )
                  .having(
                    (error) => error.field,
                    'field',
                    XPathRuleField.searchName,
                  ),
            ),
      ),
    );
  });

  test('maps an empty chapter XPath to a typed parse error', () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor([xpathResponse]),
      logFailures: false,
    );

    await expectLater(
      engine.queryChapters(
        _config(
          searchMode: RuleMode.xpath,
          chapterMode: RuleMode.xpath,
          chapterResult: '',
        ),
        '/video/1',
      ),
      throwsA(
        isA<ChapterErrorException>().having(
              (error) => error.cause,
              'cause',
              isA<XPathRuleFormatException>()
                  .having(
                    (error) => error.kind,
                    'kind',
                    XPathRuleFormatKind.invalidSelector,
                  )
                  .having(
                    (error) => error.field,
                    'field',
                    XPathRuleField.chapterResult,
                  ),
            ),
      ),
    );
  });

  test('chapter parsing never triggers the search captcha flow', () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(['<html>captcha</html>']),
      logFailures: false,
    );

    await expectLater(
      engine.queryChapters(
        _config(
          searchMode: RuleMode.xpath,
          chapterMode: RuleMode.xpath,
          antiCrawler: _antiCrawler(),
        ),
        '/video/1',
      ),
      throwsA(isA<ChapterErrorException>()),
    );
  });

  test('wraps request failures in a search error', () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(
        const [],
        error: StateError('offline'),
      ),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(searchMode: RuleMode.api, chapterMode: RuleMode.api),
        'keyword',
      ),
      throwsA(
        isA<SearchErrorException>()
            .having((error) => error.cause, 'cause', isA<StateError>()),
      ),
    );
  });

  test('turns failed XPath challenge response into captcha flow', () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(
        const [],
        error: _badResponse('<html>captcha</html>'),
      ),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(
          searchMode: RuleMode.xpath,
          chapterMode: RuleMode.xpath,
          antiCrawler: _antiCrawler(),
        ),
        'keyword',
      ),
      throwsA(isA<CaptchaRequiredException>()),
    );
  });

  test('turns Cloudflare challenge header into captcha flow', () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(
        const [],
        error: _badResponse(
          '',
          headers: {'cf-mitigated': ['challenge']},
        ),
      ),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(
          searchMode: RuleMode.xpath,
          chapterMode: RuleMode.xpath,
          antiCrawler: _antiCrawler(),
        ),
        'keyword',
      ),
      throwsA(isA<CaptchaRequiredException>()),
    );
  });

  test('keeps failed non-challenge XPath response as search error', () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(
        const [],
        error: _badResponse('<html>forbidden</html>'),
      ),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(
          searchMode: RuleMode.xpath,
          chapterMode: RuleMode.xpath,
          antiCrawler: _antiCrawler(),
        ),
        'keyword',
      ),
      throwsA(isA<SearchErrorException>()),
    );
  });

  test('API search does not turn failed challenge response into captcha flow',
      () async {
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(
        const [],
        error: _badResponse('<html>captcha</html>'),
      ),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(
          searchMode: RuleMode.api,
          chapterMode: RuleMode.xpath,
          antiCrawler: _antiCrawler(),
        ),
        'keyword',
      ),
      throwsA(isA<SearchErrorException>()),
    );
  });

  test('propagates cancellation without wrapping it', () async {
    const cancellation = NetworkException(
      type: NetworkExceptionType.cancel,
      message: 'cancelled',
    );
    final engine = RuleEngine(
      requestExecutor: _FakeExecutor(const [], error: cancellation),
      logFailures: false,
    );

    await expectLater(
      engine.search(
        _config(searchMode: RuleMode.api, chapterMode: RuleMode.api),
        'keyword',
        cancelToken: CancelToken(),
      ),
      throwsA(same(cancellation)),
    );
  });
}

NetworkException _badResponse(
  String body, {
  int statusCode = 403,
  Map<String, List<String>>? headers,
}) {
  final requestOptions = RequestOptions(
    path: 'https://example.com/search?q=keyword',
  );
  return NetworkException(
    type: NetworkExceptionType.badResponse,
    message: 'server error',
    statusCode: statusCode,
    rawError: DioException(
      requestOptions: requestOptions,
      response: Response<String>(
        requestOptions: requestOptions,
        statusCode: statusCode,
        data: body,
        headers: headers == null ? null : Headers.fromMap(headers),
      ),
      type: DioExceptionType.badResponse,
    ),
  );
}

class _FakeExecutor implements RuleRequestExecutor {
  _FakeExecutor(List<Object> responses, {this.error})
      : _responses = List<Object>.of(responses);

  final List<Object> _responses;
  final List<Duration?> connectTimeouts = [];
  final List<CancelToken?> tokens = [];
  final Object? error;
  final List<PreparedRuleRequest> requests = [];

  @override
  Future<String> execute(
    PreparedRuleRequest request,
    RuleExecutionConfig config, {
    CancelToken? cancelToken,
    Duration? connectTimeout,
  }) async {
    requests.add(request);
    connectTimeouts.add(connectTimeout);
    tokens.add(cancelToken);
    if (error != null) throw error!;
    final response = _responses.removeAt(0);
    if (response is String) return response;
    if (response is Future<String>) return response;
    throw response;
  }
}

RuleExecutionConfig _config({
  required String searchMode,
  required String chapterMode,
  AntiCrawlerConfig? antiCrawler,
  String searchName = '//h2/a',
  String chapterResult = '//a',
}) {
  return RuleExecutionConfig(
    pluginName: 'runtime-test',
    baseUrl: 'https://example.com/',
    usePost: false,
    searchMode: searchMode,
    chapterMode: chapterMode,
    searchUrl: 'https://example.com/search?q=@keyword',
    searchList: '//article[@class="result"]',
    searchName: searchName,
    searchResult: '//h2/a',
    chapterRoads: '//div[@class="road"]',
    chapterResult: chapterResult,
    searchApiConfig: ApiSearchConfig(
      request: ApiRequestConfig(
        url: 'https://example.com/api/search',
        query: {'q': '@keyword'},
      ),
      listPath: r'$.data[*]',
      namePath: r'$.name',
      sourcePath: r'$.id',
    ),
    chapterApiConfig: ApiChapterConfig(
      request: ApiRequestConfig(
        url: 'https://example.com/api/videos/@source',
      ),
      roadsPath: r'$.data.roads[*]',
      roadNamePath: r'$.name',
      episodesPath: r'$.episodes[*]',
      episodeNamePath: r'$.name',
      episodeUrlPath: r'$.url',
    ),
    antiCrawlerConfig: antiCrawler ?? AntiCrawlerConfig.empty(),
  );
}

AntiCrawlerConfig _antiCrawler() {
  return AntiCrawlerConfig(
    enabled: true,
    captchaType: CaptchaType.imageCaptcha,
    captchaImage: '',
    captchaInput: '',
    captchaButton: '',
    captchaDetectType: CaptchaDetectType.text,
    captchaDetectValue: 'captcha',
  );
}
