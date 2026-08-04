import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/settings_controller.dart';

/// A compact light/dark toggle for the title bar. Cycles System → Light → Dark.
class ThemeToggleButton extends ConsumerWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final controller = ref.read(settingsProvider.notifier);

    final (IconData icon, String tip) = switch (mode) {
      ThemeMode.system => (Icons.brightness_auto_outlined, 'Theme: System'),
      ThemeMode.light => (Icons.light_mode_outlined, 'Theme: Light'),
      ThemeMode.dark => (Icons.dark_mode_outlined, 'Theme: Dark'),
    };

    return Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          final next = switch (mode) {
            ThemeMode.system => ThemeMode.light,
            ThemeMode.light => ThemeMode.dark,
            ThemeMode.dark => ThemeMode.system,
          };
          controller.setThemeMode(next);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Icon(icon, size: 18),
        ),
      ),
    );
  }
}
