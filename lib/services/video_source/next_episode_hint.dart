import 'dart:async';
import 'package:kazumi/services/video_source/video_source_service.dart';

/// A single-use, memory-only hint. No player is opened in the background.
class NextEpisodeHint {
  NextEpisodeHint({required this.create, required this.allowed,
      DateTime Function()? clock}) : _now=clock ?? DateTime.now;
  final IVideoSourceService Function() create;
  final bool Function() allowed;
  final DateTime Function() _now;
  Object? _owner;
  String? _page;
  IVideoSourceService? _request;
  VideoSource? _ready;
  DateTime? _validTo;
  Timer? _expiry;
  int _revision=0;

  static bool nearEnd(Duration position,Duration duration) {
    final remaining=duration-position;
    return position>=Duration.zero && duration>=const Duration(minutes:5) &&
      remaining>=const Duration(seconds:8) && remaining<=const Duration(seconds:75);
  }

  Future<void> prepare(Object owner, String page, {required bool legacy}) async {
    if (_owner!=null || !allowed()) return;
    final uri=Uri.tryParse(page);
    if (uri==null || uri.scheme!='https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) return;
    _owner=owner;
    _page=page;
    final revision=++_revision;
    final service=create();
    _request=service;
    try {
      final source=await service.resolve(page,useLegacyParser:legacy,
        timeout:const Duration(seconds:12));
      final link=Uri.tryParse(source.url);
      if (revision!=_revision || !allowed() || link==null ||
          !['http','https'].contains(link.scheme) || link.host.isEmpty ||
          link.userInfo.isNotEmpty || source.type!=VideoSourceType.online) return;
      _ready=source;
      _validTo=_now().add(const Duration(seconds:90));
      _expiry=Timer(const Duration(seconds:90),clear);
    } catch (_) {
      // Failing to prepare the next episode must not affect current playback.
    } finally {
      if (_request==service) _request=null;
      try {await service.dispose();} catch (_) {}
    }
  }

  VideoSource? take(Object owner, String page,int offset) {
    final result=_ready;
    final valid=result!=null && identical(owner,_owner) && _page==page &&
        _validTo!=null && _now().isBefore(_validTo!) && allowed();
    clear();
    if (!valid) return null;
    return VideoSource(url:result.url,offset:offset,type:result.type,format:result.format);
  }

  void clear() {
    ++_revision;
    _request?.cancel();
    _request=null;
    _ready=null;
    _owner=null;
    _page=null;
    _validTo=null;
    _expiry?.cancel();
    _expiry=null;
  }
}
