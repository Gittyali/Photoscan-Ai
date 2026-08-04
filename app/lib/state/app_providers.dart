import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../engine/engine_client.dart';
import '../engine/engine_models.dart';

/// The folder the user picked on the home screen (null until chosen).
final selectedFolderProvider = StateProvider<String?>((ref) => null);

/// Holds the single [EngineClient] for the app's lifetime and disposes it
/// cleanly when the process shuts down.
final engineProvider = Provider<EngineClient>((ref) {
  final client = EngineClient();
  ref.onDispose(() {
    // Fire-and-forget graceful shutdown of the engine subprocess.
    client.dispose();
  });
  return client;
});

/// Starts the engine (spawns the Python process and performs the handshake).
///
/// The UI watches this: while it resolves, a splash is shown; on error, a
/// friendly retry screen; on success, the app is ready.
final engineStartProvider = FutureProvider<EngineClient>((ref) async {
  final client = ref.watch(engineProvider);
  final supportDir = await getApplicationSupportDirectory();
  final dataDir = p.join(supportDir.path, 'PhotoPilotAI');
  await client.start(dataDir);
  return client;
});

/// Items currently in the Recovery Bin. Invalidate after any restore/delete.
final recoveryItemsProvider =
    FutureProvider.autoDispose<List<RecoveryItem>>((ref) async {
  final engine = ref.watch(engineProvider);
  return engine.listRecovery();
});
