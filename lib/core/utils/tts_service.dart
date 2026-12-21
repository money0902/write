import 'dart:async';
import 'dart:io';

/// 文本朗读服务。
///
/// 桌面端（Windows）调用系统自带的 SAPI 语音（System.Speech）朗读，
/// 无需引入原生插件，避免打包与镜像下载依赖。非 Windows 平台直接报错。
class TtsException implements Exception {
  final String message;
  TtsException(this.message);
  @override
  String toString() => message;
}

class TtsService {
  Process? _proc;

  bool get supported => Platform.isWindows;
  bool get speaking => _proc != null;

  /// 朗读 [text]。[rate] 取值 -10..10（0 为正常语速）。
  /// [onDone] 在朗读结束或被打断后回调（可能来自非主 isolate 的计时器，调用方需自行切回 UI）。
  Future<void> speak(String text, {int rate = 0, void Function()? onDone}) async {
    await stop();
    final clean = text.trim();
    if (clean.isEmpty) {
      onDone?.call();
      return;
    }
    if (!Platform.isWindows) {
      throw TtsException('当前系统暂不支持朗读（仅支持 Windows 桌面端）');
    }

    final dir = Directory.systemTemp.createTempSync('write_tts_');
    final file = File('${dir.path}${Platform.pathSeparator}speak.txt');
    file.writeAsStringSync(clean, flush: true);
    final clamped = rate.clamp(-10, 10);
    final script = 'Add-Type -AssemblyName System.Speech;'
        '\$s = New-Object System.Speech.Synthesis.SpeechSynthesizer;'
        '\$s.Rate = $clamped;'
        '\$t = Get-Content -Raw -Encoding UTF8 '
        "'${file.path.replaceAll("'", "''")}';"
        'if (\$t) { \$s.Speak(\$t) };';

    final Process proc;
    try {
      proc = await Process.start(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script],
      );
    } catch (e) {
      throw TtsException('朗读启动失败：$e');
    }
    // 丢弃输出，避免管道缓冲塞满导致卡死
    proc.stdout.drain<void>();
    proc.stderr.drain<void>();
    _proc = proc;
    unawaited(proc.exitCode.then((_) async {
      if (identical(_proc, proc)) {
        _proc = null;
        onDone?.call();
      }
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    }));
  }

  Future<void> stop() async {
    final p = _proc;
    _proc = null;
    if (p == null) return;
    try {
      p.kill();
    } catch (_) {}
  }
}
