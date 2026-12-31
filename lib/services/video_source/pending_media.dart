import 'dart:async';

/// A WebView request is only a candidate. Give the page's response parser
/// priority and withdraw the candidate if the same URL fails to load.
final class PendingMedia {
  PendingMedia({this.delay = const Duration(seconds: 4)});

  final Duration delay;
  Timer? _timer;
  String? _url;
  final _failed = <String>{};

  void consider(String url, void Function() report) {
    if (_timer != null || _failed.contains(url)) return;
    _url = url;
    _timer = Timer(delay, () {
      _timer = null;
      _url = null;
      report();
    });
  }

  bool reject(String url) {
    if (_url != url) return false;
    _failed.add(url);
    _timer?.cancel();
    _timer = null;
    _url = null;
    return true;
  }

  void reset() {
    _timer?.cancel();
    _timer = null;
    _url = null;
    _failed.clear();
  }
}
