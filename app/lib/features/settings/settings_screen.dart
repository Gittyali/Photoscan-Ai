import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/build_info.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../data/models/app_settings.dart';
import '../../engine/engine_client.dart';
import '../../state/app_providers.dart';
import '../../state/settings_controller.dart';

/// Plain-language settings. No thresholds or model names — just what users care
/// about: appearance, where deletes go, and how eager the cleanup should be.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final engine = ref.read(engineProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
              ),
              const SizedBox(width: 6),
              Text('Settings', style: theme.textTheme.headlineSmall),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Group(
                      title: 'Appearance',
                      child: _SegmentedRow<ThemeMode>(
                        label: 'Theme',
                        value: settings.themeMode,
                        options: const {
                          ThemeMode.system: 'System',
                          ThemeMode.light: 'Light',
                          ThemeMode.dark: 'Dark',
                        },
                        onChanged: controller.setThemeMode,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _Group(
                      title: 'When I delete photos',
                      child: RadioGroup<DeleteMode>(
                        groupValue: settings.deleteMode,
                        onChanged: (v) {
                          if (v != null) controller.setDeleteMode(v);
                        },
                        child: Column(
                          children: [
                            _RadioTile<DeleteMode>(
                              title: 'Send to Windows Recycle Bin',
                              subtitle:
                                  'Recommended — restore from Windows anytime.',
                              value: DeleteMode.recycleBin,
                              onSelect: () =>
                                  controller.setDeleteMode(DeleteMode.recycleBin),
                            ),
                            _RadioTile<DeleteMode>(
                              title: 'Keep in the app Recovery Bin',
                              subtitle: 'Restore right here in PhotoPilot AI.',
                              value: DeleteMode.recoveryBin,
                              onSelect: () => controller
                                  .setDeleteMode(DeleteMode.recoveryBin),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _Group(
                      title: 'What to look for',
                      child: Column(
                        children: [
                          _SwitchTile(
                            title: 'Find exact duplicates',
                            value: settings.detectDuplicates,
                            onChanged: controller.setDetectDuplicates,
                          ),
                          _SwitchTile(
                            title: 'Find blurry photos',
                            value: settings.detectBlurry,
                            onChanged: controller.setDetectBlurry,
                          ),
                          _SwitchTile(
                            title: 'Find similar look-alikes',
                            value: settings.detectSimilar,
                            onChanged: controller.setDetectSimilar,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _Group(
                      title: 'How thorough',
                      child: Column(
                        children: [
                          _SegmentedRow<Sensitivity>(
                            label: 'Blur detection',
                            value: settings.blurSensitivity,
                            options: {
                              for (final s in Sensitivity.values) s: s.label,
                            },
                            onChanged: controller.setBlurSensitivity,
                          ),
                          const SizedBox(height: 12),
                          _SegmentedRow<Sensitivity>(
                            label: 'Look-alike grouping',
                            value: settings.similarSensitivity,
                            options: {
                              for (final s in Sensitivity.values) s: s.label,
                            },
                            onChanged: controller.setSimilarSensitivity,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _Group(
                      title: 'Video Scan',
                      child: _VideoSettings(
                        settings: settings,
                        controller: controller,
                        engine: engine,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _AboutCard(engine: engine),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoSettings extends StatelessWidget {
  final AppSettings settings;
  final SettingsController controller;
  final EngineClient engine;

  const _VideoSettings({
    required this.settings,
    required this.controller,
    required this.engine,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        _SwitchTile(
          title: 'Include subfolders by default',
          value: settings.includeSubfolders,
          onChanged: controller.setIncludeSubfolders,
        ),
        const SizedBox(height: 8),
        _SegmentedRow<VideoThumbSize>(
          label: 'Thumbnail size',
          value: settings.videoThumbSize,
          options: {for (final s in VideoThumbSize.values) s: s.label},
          onChanged: controller.setVideoThumbSize,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: Text('Preview volume', style: theme.textTheme.bodyLarge)),
            Icon(settings.previewVolume == 0 ? Icons.volume_off : Icons.volume_up,
                size: 18, color: theme.iconTheme.color),
            SizedBox(
              width: 160,
              child: Slider(
                value: settings.previewVolume,
                onChanged: controller.setPreviewVolume,
              ),
            ),
          ],
        ),
        const Divider(height: 20),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('VideoScan cache', style: theme.textTheme.bodyLarge),
                  Text(
                    'Stored previews & analysis so rescans are instant. Clearing '
                    'is safe — it only removes cached data.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final n = await engine.clearVideoCache();
                  messenger.showSnackBar(SnackBar(
                      content: Text('Cleared VideoScan cache ($n entries).')));
                } catch (e) {
                  messenger.showSnackBar(
                      SnackBar(content: Text("Couldn't clear cache: $e")));
                }
              },
              icon: const Icon(Icons.cleaning_services_outlined, size: 18),
              label: const Text('Clear cache'),
            ),
          ],
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final Widget child;
  const _Group({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(title, style: theme.textTheme.titleMedium),
        ),
        AppCard(child: child),
      ],
    );
  }
}

class _SegmentedRow<T> extends StatelessWidget {
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  const _SegmentedRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
        SegmentedButton<T>(
          showSelectedIcon: false,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            textStyle: WidgetStatePropertyAll(theme.textTheme.labelLarge),
          ),
          segments: [
            for (final entry in options.entries)
              ButtonSegment(value: entry.key, label: Text(entry.value)),
          ],
          selected: {value},
          onSelectionChanged: (s) => onChanged(s.first),
        ),
      ],
    );
  }
}

class _RadioTile<T> extends StatelessWidget {
  final String title;
  final String subtitle;
  final T value;
  final VoidCallback onSelect;

  const _RadioTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onSelect,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            // Selection state is provided by the enclosing RadioGroup ancestor.
            Radio<T>(value: value),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.bodyLarge),
                  Text(subtitle, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchTile({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.bodyLarge)),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  final EngineClient engine;
  const _AboutCard({required this.engine});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.lock_outline, size: 18, color: AppColors.success),
              const SizedBox(width: 8),
              Text('Private by design', style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'PhotoPilot AI works completely offline. Your photos are analysed on '
            'this computer and are never uploaded anywhere.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in AppConstants.supportedFormats)
                PillBadge(text: f, color: AppColors.accent),
              if (!engine.heicSupported)
                const PillBadge(
                    text: 'HEIC support not installed',
                    color: AppColors.warning),
              if (engine.recycleBinSupported)
                const PillBadge(
                    text: 'Recycle Bin ready',
                    color: AppColors.success,
                    icon: Icons.check_circle)
              else
                const PillBadge(
                    text: 'Recycle Bin unavailable — using app Recovery Bin',
                    color: AppColors.warning),
            ],
          ),
          const SizedBox(height: 14),
          Text('${AppConstants.appName} • Version 1.1.0 (Video Scan)',
              style: theme.textTheme.labelMedium),
          const SizedBox(height: 2),
          SelectableText('Build ${BuildInfo.label}',
              style: theme.textTheme.labelMedium
                  ?.copyWith(fontFamily: 'Consolas')),
        ],
      ),
    );
  }
}
