import 'dart:io';

import 'package:flutter/services.dart';

/// Makes the app use the font that is set on the phone, like native apps do.
class SystemFonts {
  SystemFonts._();

  static const String latin = 'PhoneLatin';
  static const String chinese = 'PhoneChinese';

  static const MethodChannel _channel =
      MethodChannel('com.lumenmusic/android_system');

  /// Enough for a variable font with all Chinese characters.
  static const int _maxBytes = 40 << 20;

  /// Until this is done, and where it finds nothing, text is drawn with the
  /// font that Flutter picks.
  static Future<void> load() async {
    if (!Platform.isAndroid) return;
    try {
      final found = await _channel.invokeListMethod<List<Object?>>(
        'systemFontFiles',
        {
          'samples': ['A', '永'],
        },
      );
      if (found == null || found.length != 2) return;
      final latinFiles = found[0].cast<String>();
      await Future.wait([
        _load(latin, latinFiles),
        _load(chinese, [
          for (final path in found[1].cast<String>())
            if (!latinFiles.contains(path)) path,
        ]),
      ]);
    } catch (_) {
      // Looks different, but works.
    }
  }

  static Future<void> _load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var isEmpty = true;
    for (final path in paths) {
      final file = File(path);
      if (path.endsWith('.ttc') || await file.length() > _maxBytes) continue;
      loader.addFont(file.readAsBytes().then(ByteData.sublistView));
      isEmpty = false;
    }
    if (!isEmpty) await loader.load();
  }
}
