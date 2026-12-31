import 'dart:async';
import 'package:kazumi/services/video_source/pending_media.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/network/proxy_utils.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/webview/video/video_webview_controller.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_inappwebview_android/flutter_inappwebview_android.dart'
    as android_webview;
import 'package:kazumi/utils/media.dart';
import 'package:kazumi/services/video_source/direct_video.dart';

class VideoWebviewAndroidImpl
    extends VideoWebviewController<PlatformInAppWebViewController> {
  PlatformHeadlessInAppWebView? headlessWebView;
  bool hasInjectedScripts = false;
  bool shouldInjectIframeRedirect = false;
  bool _nativeFallback = false;
  String? _activeUrl;
  final _pendingMedia = PendingMedia();
  int _reportedErrors = 0;
  bool _retried = false;

  void _trace(String text) => KazumiLogger().i('VideoResolve: $text');

  @override
  Future<void> init() async {
    await _setupProxy();
    headlessWebView ??= PlatformHeadlessInAppWebView(
      PlatformHeadlessInAppWebViewCreationParams(
        initialSettings: InAppWebViewSettings(
          useShouldInterceptRequest: true,
          mediaPlaybackRequiresUserGesture: true,
          cacheEnabled: false,
          blockNetworkImage: true,
          loadsImagesAutomatically: false,
          upgradeKnownHostsToHTTPS: false,
          safeBrowsingEnabled: false,
          mixedContentMode: MixedContentMode.MIXED_CONTENT_COMPATIBILITY_MODE,
          geolocationEnabled: false,
        ),
        onWebViewCreated: (controller) {
          _trace('WebView created');
          webviewController = controller;
          initEventController.add(true);
        },
        shouldInterceptRequest: (controller, request) async {
          if (!_nativeFallback ||
              _activeUrl == null ||
              isVideoSourceLoaded) {
            return null;
          }
          final url = request.url.toString();
          final format = androidMediaRequest(
            url,
            request.method,
            request.headers,
          );
          if (format == null) return null;
          // Give the JS response parser priority. Some embedded players don't
          // expose their native HLS requests to fetch/XHR or the video tag.
          _pendingMedia.consider(url, () {
            if (_activeUrl == null || isVideoSourceLoaded) return;
            isVideoSourceLoaded = true;
            isIframeLoaded = true;
            videoLoadingEventController.add(false);
            _trace('native GET fallback ${format.name}');
            // Let the player detect the format, as for a script-resolved GET.
            notifyVideoSourceResolved(url);
          });
          return null;
        },
        onReceivedError: (controller, request, error) {
          if (_activeUrl == null || isVideoSourceLoaded) return;
          if (_pendingMedia.reject(request.url.toString())) {
            _trace('discard failed media candidate host=${request.url.host}');
          }
          final main = request.isForMainFrame == true;
          final code =
              RegExp(
                r'ERR_[A-Z0-9_]+',
              ).firstMatch(error.description)?.group(0) ??
              error.type.toString();
          if (main || _reportedErrors++ < 8) {
            _trace('error main=$main host=${request.url.host} code=$code');
          }
          if (main &&
              !_retried &&
              request.url.toString() == _activeUrl &&
              const {
                'ERR_CONNECTION_TIMED_OUT',
                'ERR_TIMED_OUT',
                'ERR_CONNECTION_CLOSED',
                'ERR_CONNECTION_RESET',
                'ERR_NETWORK_CHANGED',
              }.contains(code)) {
            _retried = true;
            _trace('retry page once');
            unawaited(
              controller.loadUrl(urlRequest: URLRequest(url: request.url)),
            );
          }
        },
        onReceivedHttpError: (controller, request, response) {
          if (_activeUrl == null || isVideoSourceLoaded) return;
          final status = response.statusCode;
          if (_pendingMedia.reject(request.url.toString())) {
            rejectedMediaStatus = status;
            _trace('discard failed media candidate host=${request.url.host}');
          }
          final main = request.isForMainFrame == true;
          if (main && (status == 404 || status == 410) &&
              request.url.toString() == _activeUrl) {
            onMissingPage?.call(status!);
          }
          if (main || _reportedErrors++ < 8) {
            _trace(
              'HTTP ${response.statusCode} main=$main host=${request.url.host}',
            );
          }
        },
        onConsoleMessage: (controller, message) {
          if (_activeUrl == null || _reportedErrors >= 8) return;
          final kind = RegExp(
            r'\b(TypeError|ReferenceError|SyntaxError|SecurityError|NotAllowedError|ERR_[A-Z_]+)\b',
          ).firstMatch(message.message)?.group(1);
          if (kind != null) {
            _reportedErrors++;
            _trace(
              'console $kind bridge=${message.message.contains("flutter_inappwebview")}',
            );
          }
        },
        onLoadStart: (controller, url) async {
          if (_activeUrl != null && url?.scheme != 'about') {
            _trace('page start host=${url?.host}');
          }
          logEventController.add('started loading: $url');
        },
        onLoadStop: (controller, url) {
          if (_activeUrl != null && url?.scheme != 'about') {
            _trace('page loaded host=${url?.host}');
          }
          logEventController.add('loading completed: $url');
        },
      ),
    );
    await headlessWebView?.run();
  }

  @override
  Future<void> loadUrl(
    String url,
    bool useLegacyParser, {
    int offset = 0,
  }) async {
    await unloadPage();
    if (!hasInjectedScripts) {
      addJavaScriptHandlers(useLegacyParser);
      await addUserScripts(useLegacyParser);
      hasInjectedScripts = true;
    }
    _nativeFallback = !useLegacyParser;
    rejectedMediaStatus = null;
    _activeUrl = url;
    _reportedErrors = 0;
    _retried = false;
    count = 0;
    this.offset = offset;
    isIframeLoaded = false;
    isVideoSourceLoaded = false;
    shouldInjectIframeRedirect = true;
    videoLoadingEventController.add(true);

    await webviewController?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  void addJavaScriptHandlers(bool useLegacyParser) {
    logEventController.add('Adding LogBridge handler');
    webviewController?.addJavaScriptHandler(
      handlerName: 'LogBridge',
      callback: (args) {
        String message = args[0].toString();
        if (_activeUrl == null || message.contains('about:blank')) return;
        if (message.startsWith('BlobParser script loaded')) {
          _trace('JS fetch ready');
        }
        if (message.startsWith('VideoTagParser script loaded')) {
          _trace('JS video ready');
        }
        logEventController.add(message);
      },
    );

    if (useLegacyParser) {
      logEventController.add('Adding JSBridgeDebug handler');
      webviewController?.addJavaScriptHandler(
        handlerName: 'JSBridgeDebug',
        callback: (args) {
          String message = args[0].toString();
          logEventController.add('Callback received: $message');
          logEventController.add(
            'If there is audio but no video, please report it to the rule developer.',
          );
          if ((message.contains('http') || message.startsWith('//')) &&
              !message.contains('googleads') &&
              !message.contains('googlesyndication.com') &&
              !message.contains('prestrain.html') &&
              !message.contains('prestrain%2Ehtml') &&
              !message.contains('adtrafficquality')) {
            logEventController.add('Parsing video source $message');
            String encodedUrl = Uri.encodeFull(message);
            if (decodeVideoSource(encodedUrl) != encodedUrl) {
              isIframeLoaded = true;
              isVideoSourceLoaded = true;
              videoLoadingEventController.add(false);
              logEventController.add(
                'Loading video source ${decodeVideoSource(encodedUrl)}',
              );
              unloadPage();
              final videoUrl = decodeVideoSource(encodedUrl);
              notifyVideoSourceResolved(videoUrl);
            }
          }
        },
      );
    } else {
      logEventController.add('Adding VideoBridgeDebug handler');
      webviewController?.addJavaScriptHandler(
        handlerName: 'VideoBridgeDebug',
        callback: (args) {
          String message = args[0].toString();
          logEventController.add('Callback received: $message');
          if (message.contains('http') &&
              !isVideoSourceLoaded &&
              _activeUrl != null) {
            _trace('JS resolved');
            logEventController.add('Loading video source: $message');
            isIframeLoaded = true;
            isVideoSourceLoaded = true;
            videoLoadingEventController.add(false);
            unloadPage();
            notifySniffedSource(
              message,
              method: args.elementAtOrNull(1),
              body: args.elementAtOrNull(2),
            );
          }
        },
      );
    }
  }

  Future<void> addUserScripts(bool useLegacyParser) async {
    final List<UserScript> scripts = [];

    if (useLegacyParser) {
      logEventController.add('Adding JSBridgeDebug UserScript');
      const String jsBridgeDebugScript = """
        window.flutter_inappwebview.callHandler('LogBridge', 'JSBridgeDebug script loaded: ' + window.location.href);
        function processIframeElement(iframe) {
          window.flutter_inappwebview.callHandler('LogBridge', 'Processing iframe element');
          let src = iframe.getAttribute('src');
          if (src) {
            window.flutter_inappwebview.callHandler('JSBridgeDebug', src);
          }
        }

        const _observer = new MutationObserver((mutations) => {
          window.flutter_inappwebview.callHandler('LogBridge', 'Scanning for iframes...');
          mutations.forEach(mutation => {
            if (mutation.type === 'attributes' && mutation.target.nodeName === 'IFRAME') {
              processIframeElement(mutation.target);
            } else {
              mutation.addedNodes.forEach(node => {
                if (node.nodeName === 'IFRAME') processIframeElement(node);
                if (node.querySelectorAll) {
                  node.querySelectorAll('iframe').forEach(processIframeElement);
                }
              });
            }
          });  
        });

        _observer.observe(document.documentElement, {
          childList: true,
          subtree: true,
          attributes: true,
          attributeFilter: ['src']
        });
      """;
      scripts.add(
        UserScript(
          source: jsBridgeDebugScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      );
    } else {
      logEventController.add('Adding VideoBridgeDebug UserScripts');
      const String blobParserScript = """
        window.flutter_inappwebview.callHandler('LogBridge', 'BlobParser script loaded: ' + window.location.href);
        const _fetchMethods = new WeakMap();
        const _fetch = window.fetch;
        if (_fetch) {
            window.fetch = function (input, init) {
                const method = String((init && init.method) || (input && input.method) || 'GET').toUpperCase();
                return _fetch.apply(window, arguments).then((response) => {
                    _fetchMethods.set(response, method);
                    return response;
                });
            };
        }

        const _r_text = window.Response.prototype.text;
        window.Response.prototype.text = function () {
            return new Promise((resolve, reject) => {
                _r_text.call(this).then((text) => {
                    resolve(text);
                    if (text.trim().startsWith("#EXTM3U")) {
                        window.flutter_inappwebview.callHandler('LogBridge', 'M3U8 source found: ' + this.url);
                        window.flutter_inappwebview.callHandler('VideoBridgeDebug', this.url, _fetchMethods.get(this) || 'GET', text);
                    }
                }).catch(reject);
            });
        }

        const _open = window.XMLHttpRequest.prototype.open;
        window.XMLHttpRequest.prototype.open = function (...args) {
            this.addEventListener("load", () => {
                try {
                    let content = this.responseText;
                    if (content.trim().startsWith("#EXTM3U")) {
                        window.flutter_inappwebview.callHandler('LogBridge', 'M3U8 source found: ' + args[1]);
                        window.flutter_inappwebview.callHandler('VideoBridgeDebug', args[1], args[0], content);
                    };
                } catch {}
            });
            return _open.apply(this, args);
        };
      """;

      const String videoTagParserScript = """
        window.flutter_inappwebview.callHandler('LogBridge', 'VideoTagParser script loaded: ' + window.location.href);
        const _observer = new MutationObserver((mutations) => {
          window.flutter_inappwebview.callHandler('LogBridge', 'Scanning for video elements...');
          for (const mutation of mutations) {
            if (mutation.type === "attributes" && mutation.target.nodeName === "VIDEO") {
              if (processVideoElement(mutation.target)) return;
              continue;
            }
            for (const node of mutation.addedNodes) {
              if (node.nodeName === "VIDEO") {
                if (processVideoElement(node)) return;
              }
              if (node.querySelectorAll) {
                for (const video of node.querySelectorAll("video")) {
                  if (processVideoElement(video)) return;
                }
              }
            }
          }
        });
        function processVideoElement(video) {
          window.flutter_inappwebview.callHandler('LogBridge', 'Scanning video element for source URL');
          let src = video.getAttribute('src');
          if (src && src.includes('http') && !src.startsWith('blob:') && !src.includes('googleads')) {
            src = video.src;
            _observer.disconnect();
            window.flutter_inappwebview.callHandler('LogBridge', 'VIDEO source found: ' + src);
            window.flutter_inappwebview.callHandler('VideoBridgeDebug', src);
            return true;
          }
          const sources = video.getElementsByTagName('source');
          for (let source of sources) {
            src = source.getAttribute('src');
            if (src && src.includes('http') && !src.startsWith('blob:') && !src.includes('googleads')) {
              src = source.src;
              _observer.disconnect();
              window.flutter_inappwebview.callHandler('LogBridge', 'VIDEO source found (source tag): ' + src);
              window.flutter_inappwebview.callHandler('VideoBridgeDebug', src);
              return true;
            }
          }
        }

        function setupVideoProcessing() {
          for (const video of document.querySelectorAll("video")) {
            if (processVideoElement(video)) return;
          }
          _observer.observe(document.body, {
            childList: true,
            subtree: true,
            attributes: true,
            attributeFilter: ['src']
          });
        }
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', setupVideoProcessing);
        } else {
          setupVideoProcessing();
        }
    """;
      scripts.add(
        UserScript(
          source: blobParserScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      );
      scripts.add(
        UserScript(
          source: videoTagParserScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      );
    }

    await webviewController?.addUserScripts(userScripts: scripts);
  }

  @override
  Future<void> unloadPage() async {
    _activeUrl = null;
    _pendingMedia.reset();
    await webviewController!.loadUrl(
      urlRequest: URLRequest(url: WebUri("about:blank")),
    );
  }

  @override
  Future<void> dispose() async {
    _activeUrl = null;
    _pendingMedia.reset();
    await headlessWebView?.dispose();
    headlessWebView = null;
    webviewController = null;
    disposeEventControllers();
  }

  Future<void> _setupProxy() async {
    final bool proxyEnable = GStorage.getSetting(SettingsKeys.proxyEnable);
    if (!proxyEnable) {
      return;
    }

    final String proxyUrl = GStorage.getSetting(SettingsKeys.proxyUrl);
    final formattedProxy = ProxyUtils.getFormattedProxyUrl(proxyUrl);
    if (formattedProxy == null) {
      return;
    }

    try {
      final proxyAvailable =
          await android_webview.AndroidWebViewFeature.instance()
              .isFeatureSupported(WebViewFeature.PROXY_OVERRIDE);
      if (!proxyAvailable) {
        KazumiLogger().w('WebView: 当前 Android 版本不支持代理');
        return;
      }

      final proxyController = android_webview.AndroidProxyController.instance();
      await proxyController.clearProxyOverride();
      await proxyController.setProxyOverride(
        settings: ProxySettings(proxyRules: [ProxyRule(url: formattedProxy)]),
      );
      KazumiLogger().i('WebView: 代理设置成功 $formattedProxy');
    } catch (e) {
      KazumiLogger().e('WebView: 设置代理失败 $e');
    }
  }
}
