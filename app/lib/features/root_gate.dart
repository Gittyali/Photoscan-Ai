import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/window_scaffold.dart';
import '../state/app_providers.dart';
import 'common/theme_toggle.dart';
import 'home/home_screen.dart';

/// Boots the engine before showing the app: splash while starting, a friendly
/// retry screen on failure, and the home screen once ready.
class RootGate extends ConsumerWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engineAsync = ref.watch(engineStartProvider);

    return WindowScaffold(
      actions: const [ThemeToggleButton()],
      child: engineAsync.when(
        loading: () => const _Splash(),
        error: (err, _) => _EngineError(
          message: err.toString(),
          // Recreate the engine client from scratch so a half-started process
          // is disposed and a fresh one is spawned.
          onRetry: () => ref.invalidate(engineProvider),
        ),
        // A nested Navigator keeps the custom title bar visible across all
        // in-app navigation (pushed routes fill only the content area).
        data: (_) => Navigator(
          onGenerateRoute: (settings) => MaterialPageRoute(
            settings: settings,
            builder: (_) => const HomeScreen(),
          ),
        ),
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.accent, Color(0xFF60A5FA)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(Icons.auto_awesome, color: Colors.white, size: 30),
          ),
          const SizedBox(height: 24),
          Text(AppConstants.appName, style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text('Starting up privately…', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 24),
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ],
      ),
    );
  }
}

class _EngineError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _EngineError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: AppColors.danger),
            const SizedBox(height: 16),
            Text("The photo engine didn't start",
                style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            // Scrollable + selectable so the underlying cause is visible and
            // can be copied/shared.
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.colorScheme.outline),
              ),
              child: Scrollbar(
                child: SingleChildScrollView(
                  child: SelectableText(
                    message,
                    style: const TextStyle(
                        fontFamily: 'Consolas', fontSize: 12, height: 1.4),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
