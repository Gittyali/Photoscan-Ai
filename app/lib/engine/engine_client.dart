import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'engine_models.dart';
import 'video_models.dart';

/// Where a deleted file should go. Mirrors the engine's DeleteMode.
enum DeleteMode { recycleBin, recoveryBin, permanent }

extension on DeleteMode {
  String get wire => switch (this) {
        DeleteMode.recycleBin => 'recycle_bin',
        DeleteMode.recoveryBin => 'recovery_bin',
        DeleteMode.permanent => 'permanent',
      };
}

class EngineException implements Exception {
  final String message;
  EngineException(this.message);
  @override
  String toString() => message;
}

/// Manages the Python CV engine subprocess and the JSON-lines protocol.
///
/// Spawns the engine once, then multiplexes many request/response calls over a
/// single stdio pipe. Unsolicited scan-progress events are surfaced on
/// [scanProgress]. Everything is offline — the engine never touches the network.
class EngineClient {
  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  int _nextId = 0;
  final Map<String, Completer<dynamic>> _pending = {};
  final StreamController<ScanProgress> _progressController =
      StreamController<ScanProgress>.broadcast();
  final StreamController<VideoScanProgress> _videoProgressController =
      StreamController<VideoScanProgress>.broadcast();

  bool _initialized = false;
  bool heicSupported = false;
  bool acceleratedBlur = false;
  bool recycleBinSupported = false;
  bool videoSupported = false;

  // Diagnostics captured to explain a failed/crashed engine to the user.
  final List<String> _stderrTail = [];
  String _resolvedCommand = '';
  IOSink? _engineLog;

  Stream<ScanProgress> get scanProgress => _progressController.stream;
  Stream<VideoScanProgress> get videoScanProgress =>
      _videoProgressController.stream;
  bool get isRunning => _process != null;

  String get _stderrText => _stderrTail.isEmpty
      ? '(the engine produced no error output)'
      : _stderrTail.join('\n');

  /// Locate the engine executable.
  ///
  /// Production: a bundled `photopilot_engine.exe` sits next to the Flutter
  /// executable (under `data/engine/` or `engine/`).
  /// Development: fall back to running the Python module directly.
  ({String executable, List<String> args}) _resolveEngineCommand() {
    final String exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      p.join(exeDir, 'engine', 'photopilot_engine.exe'),
      p.join(exeDir, 'data', 'flutter_assets', 'engine', 'photopilot_engine.exe'),
      p.join(exeDir, 'photopilot_engine.exe'),
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) {
        return (executable: c, args: const <String>[]);
      }
    }
    // Dev fallback: run the module from the sibling `engine/` source tree.
    // The working directory / PYTHONPATH is resolved separately in [start].
    final python = Platform.isWindows ? 'python' : 'python3';
    return (executable: python, args: const ['-m', 'photopilot_engine']);
  }

  String? _findDevEngineDir() {
    Directory dir = Directory.current;
    for (int i = 0; i < 5; i++) {
      final candidate = Directory(p.join(dir.path, 'engine', 'photopilot_engine'));
      if (candidate.existsSync()) return dir.path;
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    return null;
  }

  /// Start the engine process and perform the handshake.
  Future<void> start(String dataDir) async {
    if (_process != null) return;

    final cmd = _resolveEngineCommand();
    String? workingDir;
    if (cmd.args.contains('-m')) {
      workingDir = _findDevEngineDir();
    }
    _resolvedCommand = '${cmd.executable} ${cmd.args.join(' ')}'.trim();

    // If we resolved to the dev Python fallback but there's no engine source
    // tree, the bundled engine is missing — say so precisely.
    final bool isBundledExe = cmd.args.isEmpty;
    if (!isBundledExe && workingDir == null) {
      throw EngineException(
        'The photo engine could not be found.\n\n'
        'The file "engine\\photopilot_engine.exe" should sit next to the app, '
        'but it is missing. Please reinstall the app (use the installer), and '
        'if your antivirus quarantined it, allow it and try again.',
      );
    }

    // Open a debug log next to the app data so failures are diagnosable.
    _openEngineLog(dataDir);
    _log('--- engine start ---\ncommand: $_resolvedCommand\n');

    try {
      _process = await Process.start(
        cmd.executable,
        cmd.args,
        workingDirectory: workingDir,
        // Ensure the module is importable in dev.
        environment: workingDir != null
            ? {...Platform.environment, 'PYTHONPATH': workingDir}
            : null,
      );
    } catch (e) {
      throw EngineException(
        'Could not start the photo engine.\n\n'
        'Tried to run: $_resolvedCommand\n$e',
      );
    }

    _stdoutSub = _process!.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine, onError: (_) {});

    // Capture stderr: drain it (so a full pipe never blocks the engine), keep a
    // rolling tail for diagnostics, and mirror it to the debug log.
    _process!.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      _stderrTail.add(line);
      if (_stderrTail.length > 40) _stderrTail.removeAt(0);
      _log('[engine] $line');
    }, onError: (_) {});

    unawaited(_process!.exitCode.then(_onExit));

    try {
      final result = await _send('init', {'dataDir': dataDir})
          .timeout(const Duration(seconds: 20));
      heicSupported = result['heicSupported'] as bool? ?? false;
      acceleratedBlur = result['acceleratedBlur'] as bool? ?? false;
      recycleBinSupported = result['recycleBinSupported'] as bool? ?? false;
      videoSupported = result['videoSupported'] as bool? ?? false;
      _initialized = true;
      _log('init ok (heic=$heicSupported, cv2=$acceleratedBlur, '
          'recycleBin=$recycleBinSupported, video=$videoSupported)');
    } on TimeoutException {
      _process?.kill();
      throw EngineException(
        'The photo engine started but did not respond.\n\n'
        'Details:\n$_stderrText',
      );
    }
  }

  void _openEngineLog(String dataDir) {
    try {
      final dir = Directory(p.join(dataDir, 'logs'));
      dir.createSync(recursive: true);
      _engineLog = File(p.join(dir.path, 'engine_client.log'))
          .openWrite(mode: FileMode.write);
    } catch (_) {
      _engineLog = null;
    }
  }

  void _log(String message) {
    try {
      _engineLog?.writeln('${DateTime.now().toIso8601String()} $message');
    } catch (_) {}
  }

  void _onExit(int code) {
    _log('engine exited with code $code');
    // Build a friendly-but-informative message including the real error output,
    // so a non-technical user can see (and share) exactly what went wrong.
    final err = EngineException(
      'The photo engine stopped unexpectedly (exit code $code).\n\n'
      'What the engine reported:\n$_stderrText',
    );
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(err);
    }
    _pending.clear();
    _process = null;
    _initialized = false;
  }

  void _onLine(String line) {
    if (line.isEmpty) return;
    late final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(line) as Map<String, dynamic>;
    } catch (_) {
      return; // ignore any non-JSON noise
    }

    // Unsolicited event (e.g. scan progress).
    if (msg.containsKey('event')) {
      final data = (msg['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      if (msg['event'] == 'scan_progress') {
        _progressController.add(ScanProgress.fromJson(data));
      } else if (msg['event'] == 'video_scan_progress') {
        _videoProgressController.add(VideoScanProgress.fromJson(data));
      }
      return;
    }

    // Command reply, routed by id.
    final id = msg['id']?.toString();
    if (id == null) return;
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;

    if (msg['ok'] == true) {
      completer.complete(msg['result']);
    } else {
      completer.completeError(
          EngineException(msg['error']?.toString() ?? 'Unknown engine error'));
    }
  }

  Future<dynamic> _send(String cmd, [Map<String, dynamic>? args]) {
    final process = _process;
    if (process == null) {
      return Future.error(EngineException('The photo engine is not running.'));
    }
    final id = (_nextId++).toString();
    final completer = Completer<dynamic>();
    _pending[id] = completer;
    final payload = jsonEncode({'id': id, 'cmd': cmd, 'args': args ?? {}});
    try {
      process.stdin.writeln(payload);
    } catch (e) {
      _pending.remove(id);
      return Future.error(EngineException('Could not reach the photo engine.'));
    }
    return completer.future;
  }

  void _ensureReady() {
    if (!_initialized) {
      throw EngineException('The photo engine is still starting up.');
    }
  }

  // ---- high-level API ----------------------------------------------------

  Future<ScanResult?> scan(String root, Map<String, dynamic> options) async {
    _ensureReady();
    final result = await _send('scan', {'root': root, 'options': options});
    final map = (result as Map).cast<String, dynamic>();
    if (map['cancelled'] == true) return null;
    return ScanResult.fromJson((map['result'] as Map).cast<String, dynamic>());
  }

  Future<void> cancelScan() => _send('cancel_scan');

  /// Scan a folder for videos. Shares the cancel/scan-thread machinery with the
  /// photo scan, so [cancelScan] cancels an in-flight video scan too.
  Future<VideoScanResult?> scanVideos(
      String root, Map<String, dynamic> options) async {
    _ensureReady();
    final result = await _send('scan_videos', {'root': root, 'options': options});
    final map = (result as Map).cast<String, dynamic>();
    if (map['cancelled'] == true) return null;
    return VideoScanResult.fromJson(
        (map['result'] as Map).cast<String, dynamic>());
  }

  /// Wipe the VideoScan analysis cache (metadata, hashes, previews). Returns the
  /// number of cached entries removed.
  Future<int> clearVideoCache() async {
    _ensureReady();
    final result = await _send('clear_video_cache');
    return ((result as Map)['cleared'] as num?)?.toInt() ?? 0;
  }

  Future<String?> thumbnail(String path, {int size = 320}) async {
    _ensureReady();
    try {
      final result = await _send('thumbnail', {'path': path, 'size': size});
      return (result as Map)['path'] as String?;
    } on EngineException {
      return null; // unreadable image → caller shows a placeholder
    }
  }

  Future<DeleteReport> delete(List<String> paths, DeleteMode mode) async {
    _ensureReady();
    // Guard against a stuck engine so the UI can never hang silently.
    final result = await _send('delete', {'paths': paths, 'mode': mode.wire})
        .timeout(const Duration(seconds: 45));
    return DeleteReport.fromJson((result as Map).cast<String, dynamic>());
  }

  Future<List<RecoveryItem>> listRecovery() async {
    _ensureReady();
    final result = await _send('list_recovery');
    return ((result as Map)['items'] as List)
        .map((e) => RecoveryItem.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<void> restore(List<String> ids) => _send('restore', {'ids': ids});
  Future<void> restoreAll() => _send('restore_all');
  Future<void> undoLast() => _send('undo_last');
  Future<void> permanentDelete(List<String> ids) =>
      _send('permanent_delete', {'ids': ids});

  Future<void> setProtected(String path, bool protected) =>
      _send('set_protected', {'path': path, 'protected': protected});

  Future<List<String>> listProtected() async {
    final result = await _send('list_protected');
    return ((result as Map)['paths'] as List).cast<String>();
  }

  Future<void> dispose() async {
    try {
      await _send('shutdown').timeout(const Duration(seconds: 2));
    } catch (_) {}
    await _stdoutSub?.cancel();
    _process?.kill();
    _process = null;
    await _progressController.close();
    await _videoProgressController.close();
  }
}
