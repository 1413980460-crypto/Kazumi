import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Read only the two public SoC properties once, outside the playback loop.
/// Unknown devices keep their existing playback and image cache settings.
abstract final class XRingO3 {
  static final bool active = Platform.isAndroid && _detect();

  static bool matches(String manufacturer, String model) =>
      manufacturer.trim().toLowerCase() == 'xring' &&
      model.trim().toUpperCase() == 'O3';

  static bool _detect() {
    try {
      final getProperty = DynamicLibrary.open('libc.so').lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
          int Function(Pointer<Utf8>, Pointer<Utf8>)>('__system_property_get');
      return using((arena) {
        // Android bionic's PROP_VALUE_MAX includes the terminating NUL.
        const size = 92;
        final value = arena<Uint8>(size).cast<Utf8>();
        String read(String key) {
          final n = getProperty(key.toNativeUtf8(allocator: arena), value);
          return n > 0 && n < size ? value.toDartString(length: n) : '';
        }

        return matches(read('ro.soc.manufacturer'), read('ro.soc.model'));
      });
    } catch (_) {
      return false;
    }
  }
}
