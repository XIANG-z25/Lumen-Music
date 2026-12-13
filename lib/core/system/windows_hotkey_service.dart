import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../../models/settings_models.dart';

typedef _GetCurrentThreadIdNative = Uint32 Function();
typedef _GetCurrentThreadIdDart = int Function();

typedef _RegisterHotKeyNative = Int32 Function(
  IntPtr hWnd,
  Int32 id,
  Uint32 fsModifiers,
  Uint32 vk,
);
typedef _RegisterHotKeyDart = int Function(
  int hWnd,
  int id,
  int fsModifiers,
  int vk,
);

typedef _UnregisterHotKeyNative = Int32 Function(IntPtr hWnd, Int32 id);
typedef _UnregisterHotKeyDart = int Function(int hWnd, int id);

typedef _PostThreadMessageWNative = Int32 Function(
  Uint32 idThread,
  Uint32 msg,
  IntPtr wParam,
  IntPtr lParam,
);
typedef _PostThreadMessageWDart = int Function(
  int idThread,
  int msg,
  int wParam,
  int lParam,
);

base class _WinMsg extends Struct {
  @IntPtr()
  external int hwnd;
  @Uint32()
  external int message;
  @IntPtr()
  external int wParam;
  @IntPtr()
  external int lParam;
  @Uint32()
  external int time;
  @Int32()
  external int ptX;
  @Int32()
  external int ptY;
}

typedef _GetMessageWNative = Int32 Function(
  Pointer<_WinMsg> lpMsg,
  IntPtr hWnd,
  Uint32 wMsgFilterMin,
  Uint32 wMsgFilterMax,
);
typedef _GetMessageWDart = int Function(
  Pointer<_WinMsg> lpMsg,
  int hWnd,
  int wMsgFilterMin,
  int wMsgFilterMax,
);

class _HotkeyIsolatePayload {
  final SendPort sendPort;
  final List<({int actionIndex, int modifiers, int vk})> entries;

  const _HotkeyIsolatePayload(this.sendPort, this.entries);
}

void _hotkeyIsolateEntry(_HotkeyIsolatePayload payload) {
  const wmHotkey = 0x0312;
  final k32 = DynamicLibrary.open('kernel32.dll');
  final u32 = DynamicLibrary.open('user32.dll');

  final getTid =
      k32.lookupFunction<_GetCurrentThreadIdNative, _GetCurrentThreadIdDart>(
    'GetCurrentThreadId',
  );
  final registerHotKey =
      u32.lookupFunction<_RegisterHotKeyNative, _RegisterHotKeyDart>(
    'RegisterHotKey',
  );
  final unregisterHotKey =
      u32.lookupFunction<_UnregisterHotKeyNative, _UnregisterHotKeyDart>(
    'UnregisterHotKey',
  );
  final getMessage =
      u32.lookupFunction<_GetMessageWNative, _GetMessageWDart>('GetMessageW');

  final tid = getTid();
  final failedIndices = <int>[];
  final registeredIds = <int>[];

  for (final item in payload.entries) {
    final id = item.actionIndex + 1;
    final ok = registerHotKey(0, id, item.modifiers, item.vk);
    if (ok != 0) {
      registeredIds.add(id);
    } else {
      failedIndices.add(item.actionIndex);
    }
  }

  payload.sendPort.send(('ready', tid, failedIndices));

  final msg = calloc<_WinMsg>();
  try {
    while (getMessage(msg, 0, 0, 0) > 0) {
      if (msg.ref.message == wmHotkey) {
        final actionIndex = msg.ref.wParam - 1;
        payload.sendPort.send(('hotkey', actionIndex));
      }
    }
  } finally {
    for (final id in registeredIds) {
      unregisterHotKey(0, id);
    }
    calloc.free(msg);
  }
}

/// Manages Windows system-wide hotkeys via Win32 `RegisterHotKey` on a
/// dedicated background isolate so global shortcuts work even when minimized.
class WindowsHotkeyService {
  Isolate? _isolate;
  ReceivePort? _receivePort;
  StreamSubscription<dynamic>? _sub;
  int? _threadId;

  Future<List<ShortcutAction>> syncBindings({
    required bool enabled,
    required Map<ShortcutAction, ShortcutBinding> bindings,
    required void Function(ShortcutAction action) onTriggered,
  }) async {
    await stop();
    if (!Platform.isWindows || !enabled) return const [];

    final entries = <({int actionIndex, int modifiers, int vk})>[];
    for (final entry in bindings.entries) {
      if (entry.value.winVkCode > 0) {
        entries.add((
          actionIndex: entry.key.index,
          modifiers: entry.value.winModifiers,
          vk: entry.value.winVkCode,
        ));
      }
    }
    if (entries.isEmpty) return const [];

    final rp = ReceivePort();
    _receivePort = rp;
    final readyCompleter = Completer<List<ShortcutAction>>();

    _sub = rp.listen((message) {
      if (message is (String, int, List<int>) && message.$1 == 'ready') {
        _threadId = message.$2;
        final failed = message.$3
            .where((i) => i >= 0 && i < ShortcutAction.values.length)
            .map((i) => ShortcutAction.values[i])
            .toList();
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(failed);
        }
      } else if (message is (String, int) && message.$1 == 'hotkey') {
        final idx = message.$2;
        if (idx >= 0 && idx < ShortcutAction.values.length) {
          onTriggered(ShortcutAction.values[idx]);
        }
      }
    });

    _isolate = await Isolate.spawn(
      _hotkeyIsolateEntry,
      _HotkeyIsolatePayload(rp.sendPort, entries),
    );

    return readyCompleter.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () => const [],
    );
  }

  Future<void> stop() async {
    const wmQuit = 0x0012;
    if (_threadId != null && Platform.isWindows) {
      try {
        final u32 = DynamicLibrary.open('user32.dll');
        final postThreadMsg = u32.lookupFunction<_PostThreadMessageWNative,
            _PostThreadMessageWDart>('PostThreadMessageW');
        postThreadMsg(_threadId!, wmQuit, 0, 0);
      } catch (_) {}
      _threadId = null;
    }
    await _sub?.cancel();
    _sub = null;
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }
}
