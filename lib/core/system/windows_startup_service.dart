import 'dart:io';

class StartupToggleResult {
  final bool success;
  final String? error;

  const StartupToggleResult({required this.success, this.error});
}

class WindowsStartupService {
  WindowsStartupService._();

  static const String _regPath =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String _valueName = 'LumenMusic';

  static Future<bool> isEnabled() async {
    if (!Platform.isWindows) return false;
    try {
      final result = await Process.run(
        'reg',
        ['query', _regPath, '/v', _valueName],
        runInShell: false,
      );
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<StartupToggleResult> setEnabled(bool enabled) async {
    if (!Platform.isWindows) {
      return const StartupToggleResult(
        success: false,
        error: '开机自启仅支持 Windows 桌面端',
      );
    }
    try {
      if (enabled) {
        final exePath = '"${Platform.resolvedExecutable}"';
        final result = await Process.run(
          'reg',
          ['add', _regPath, '/v', _valueName, '/t', 'REG_SZ', '/d', exePath, '/f'],
          runInShell: false,
        );
        if (result.exitCode == 0) {
          return const StartupToggleResult(success: true);
        }
        return StartupToggleResult(
          success: false,
          error: '写入注册表失败: ${result.stderr}',
        );
      } else {
        final result = await Process.run(
          'reg',
          ['delete', _regPath, '/v', _valueName, '/f'],
          runInShell: false,
        );
        // Exit code 0 = deleted, 1 = value already absent
        if (result.exitCode == 0 || result.exitCode == 1) {
          return const StartupToggleResult(success: true);
        }
        return StartupToggleResult(
          success: false,
          error: '移除注册表项失败: ${result.stderr}',
        );
      }
    } catch (e) {
      return StartupToggleResult(success: false, error: '操作异常: $e');
    }
  }
}
