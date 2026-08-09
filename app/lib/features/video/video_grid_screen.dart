import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../data/models/app_settings.dart';
import '../../engine/video_models.dart';
import '../../state/settings_controller.dart';
import '../../state/video_scan_controller.dart';
import 'video_card.dart';
import 'video_delete_actions.dart';
import 'video_filters.dart';
import 'video_selection.dart';
import 'video_viewer.dart';

/// The tabbed video grid: All / Blurry / Duplicates / Similar / Short / Duration
/// / Large Files. Handles Explorer-style selection, keyboard shortcuts, sorting,
/// per-view filters, and Recycle-Bin deletion.
class VideoGridScreen extends ConsumerStatefulWidget {
  final VideoTab initialTab;
  const VideoGridScreen({super.key, this.initialTab = VideoTab.all});

  @override
  ConsumerState<VideoGridScreen> createState() => _VideoGridScreenState();
}

class _VideoGridScreenState extends ConsumerState<VideoGridScreen> {
  late VideoTab _tab;
  late VideoSortKey _sort;
  late bool _asc;
  DurationBucket? _bucket; // for short/duration tabs
  int _sizeThreshold = 0; // for large-files tab (bytes; 0 = all)
  final VideoSelection _sel = VideoSelection();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _applyTabDefaults(widget.initialTab, initial: true);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Sensible default sort per view (spec): Large Files → size desc, Blurry →
  /// most-blurry first, Duration/Short → by duration, else filename.
  void _applyTabDefaults(VideoTab tab, {bool initial = false}) {
    _tab = tab;
    _bucket = null;
    _sizeThreshold = tab == VideoTab.largeFiles ? 10 * 1024 * 1024 : 0;
    switch (tab) {
      case VideoTab.largeFiles:
        _sort = VideoSortKey.size;
        _asc = false;
        break;
      case VideoTab.blurry:
        _sort = VideoSortKey.blur;
        _asc = true; // lowest score = most blurry first
        break;
      case VideoTab.shortVideos:
      case VideoTab.duration:
        _sort = VideoSortKey.duration;
        _asc = true;
        break;
      default:
        _sort = VideoSortKey.name;
        _asc = true;
    }
    if (!initial) _sel.clear();
  }

  // ---- derived data ------------------------------------------------------
  List<VideoItem> _flatFor(VideoScanResult r) {
    List<VideoItem> base;
    switch (_tab) {
      case VideoTab.all:
        base = r.videos;
        break;
      case VideoTab.blurry:
        base = r.blurryVideos;
        break;
      case VideoTab.shortVideos:
        base = r.videos.where((v) => v.duration > 0 && v.duration < 60).toList();
        if (_bucket != null) base = filterByBucket(base, _bucket!);
        break;
      case VideoTab.duration:
        base = r.videos.where((v) => v.duration > 0).toList();
        if (_bucket != null) base = filterByBucket(base, _bucket!);
        break;
      case VideoTab.largeFiles:
        base = _sizeThreshold > 0 ? filterBySize(r.videos, _sizeThreshold) : r.videos;
        break;
      default:
        base = r.videos;
    }
    return sortVideos(base, _sort, _asc);
  }

  List<VideoItem> _flattenGroups(List<VideoGroup> groups) =>
      [for (final g in groups) ...g.videos];

  // ---- selection / actions ----------------------------------------------
  void _onCardTap(String path, List<String> ordered) {
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    setState(() => _sel.handleClick(path, ordered, ctrl: ctrl, shift: shift));
    _focus.requestFocus();
  }

  void _openViewer(List<VideoItem> playlist, int index) {
    if (playlist.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => VideoViewerScreen(playlist: playlist, startIndex: index),
    ));
  }

  Future<void> _deleteSelected(List<String> ordered, Set<String> valid) async {
    final paths = ordered.where(_sel.contains).toList();
    if (paths.isEmpty) return;
    await performVideoDelete(context, ref, paths);
    setState(() => _sel.prune(valid));
  }

  void _selectAll(List<String> ordered) {
    setState(() => _sel.selectAll(ordered));
    _focus.requestFocus();
  }

  // ---- build -------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final result =
        ref.watch(videoScanControllerProvider.select((s) => s.result));
    final thumbSize =
        ref.watch(settingsProvider.select((s) => s.videoThumbSize));

    if (result == null) {
      return Center(
        child: FilledButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Back'),
        ),
      );
    }

    final bool grouped = _tab.isGrouped;
    final List<VideoGroup> groups = _tab == VideoTab.duplicates
        ? result.duplicateGroups
        : _tab == VideoTab.similar
            ? result.similarGroups
            : const [];
    final List<VideoItem> flat = grouped ? _flattenGroups(groups) : _flatFor(result);
    final List<String> ordered = flat.map((v) => v.path).toList();
    final Set<String> valid = ordered.toSet();
    _sel.prune(valid);
    final bool allSelected =
        ordered.isNotEmpty && _sel.length == ordered.length;

    final int selectedBytes = flat
        .where((v) => _sel.contains(v.path))
        .fold(0, (s, v) => s + v.sizeBytes);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () =>
            _selectAll(ordered),
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true): () =>
            _selectAll(ordered),
        const SingleActivator(LogicalKeyboardKey.delete): () =>
            _deleteSelected(ordered, valid),
        const SingleActivator(LogicalKeyboardKey.backspace): () =>
            _deleteSelected(ordered, valid),
        const SingleActivator(LogicalKeyboardKey.enter): () {
          final first = ordered.indexWhere(_sel.contains);
          _openViewer(flat, first < 0 ? 0 : first);
        },
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            setState(_sel.clear),
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: Column(
          children: [
            _Header(
              tab: _tab,
              count: grouped ? groups.length : flat.length,
              countNoun: grouped ? 'groups' : 'videos',
              sort: _sort,
              asc: _asc,
              thumbSize: thumbSize,
              allSelected: allSelected,
              onTabChanged: (t) => setState(() => _applyTabDefaults(t)),
              onSort: (k, a) => setState(() {
                _sort = k;
                _asc = a;
              }),
              onThumbSize: (s) =>
                  ref.read(settingsProvider.notifier).setVideoThumbSize(s),
              onToggleSelectAll: () =>
                  setState(() => _sel.toggleSelectAll(ordered)),
            ),
            _FilterBar(
              tab: _tab,
              bucket: _bucket,
              sizeThreshold: _sizeThreshold,
              onBucket: (b) => setState(() => _bucket = b),
              onSize: (bytes) => setState(() => _sizeThreshold = bytes),
              onCustomSize: () => _promptCustomSize(),
            ),
            const Divider(height: 1),
            Expanded(
              child: flat.isEmpty
                  ? _emptyState()
                  : GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => setState(_sel.clear),
                      child: grouped
                          ? _GroupedList(
                              groups: groups,
                              flat: flat,
                              selection: _sel,
                              ordered: ordered,
                              thumbWidth: thumbSize.tileWidth,
                              onTap: _onCardTap,
                              onOpen: (path) =>
                                  _openViewer(flat, ordered.indexOf(path)),
                            )
                          : _FlatGrid(
                              videos: flat,
                              selection: _sel,
                              ordered: ordered,
                              thumbWidth: thumbSize.tileWidth,
                              onTap: _onCardTap,
                              onOpen: (path) =>
                                  _openViewer(flat, ordered.indexOf(path)),
                            ),
                    ),
            ),
            _Footer(
              selectedCount: _sel.length,
              selectedBytes: selectedBytes,
              onDelete: () => _deleteSelected(ordered, valid),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() => EmptyState(
        icon: _tab.icon,
        title: 'Nothing here',
        message: switch (_tab) {
          VideoTab.duplicates => 'No exact duplicate videos were found.',
          VideoTab.similar => 'No look-alike video groups were found.',
          VideoTab.blurry => 'No blurry videos were found.',
          _ => 'No videos match this view.',
        },
      );

  Future<void> _promptCustomSize() async {
    final controller = TextEditingController();
    final mb = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Custom size threshold'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Minimum size (MB)',
            hintText: 'e.g. 250',
          ),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, int.tryParse(controller.text) ?? 0),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (mb != null && mb > 0) {
      setState(() => _sizeThreshold = mb * 1024 * 1024);
    }
  }
}

// --------------------------------------------------------------------------- //
// Header
// --------------------------------------------------------------------------- //
class _Header extends StatelessWidget {
  final VideoTab tab;
  final int count;
  final String countNoun;
  final VideoSortKey sort;
  final bool asc;
  final VideoThumbSize thumbSize;
  final bool allSelected;
  final ValueChanged<VideoTab> onTabChanged;
  final void Function(VideoSortKey, bool) onSort;
  final ValueChanged<VideoThumbSize> onThumbSize;
  final VoidCallback onToggleSelectAll;

  const _Header({
    required this.tab,
    required this.count,
    required this.countNoun,
    required this.sort,
    required this.asc,
    required this.thumbSize,
    required this.allSelected,
    required this.onTabChanged,
    required this.onSort,
    required this.onThumbSize,
    required this.onToggleSelectAll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text('${tab.label} • ${Formatters.count(count)} $countNoun',
                    style: theme.textTheme.titleLarge),
              ),
              // Thumbnail size.
              PopupMenuButton<VideoThumbSize>(
                tooltip: 'Thumbnail size',
                icon: const Icon(Icons.grid_view),
                initialValue: thumbSize,
                onSelected: onThumbSize,
                itemBuilder: (_) => [
                  for (final s in VideoThumbSize.values)
                    PopupMenuItem(value: s, child: Text(s.label)),
                ],
              ),
              // Sort.
              PopupMenuButton<String>(
                tooltip: 'Sort',
                icon: const Icon(Icons.sort),
                onSelected: (v) {
                  if (v == '__dir') {
                    onSort(sort, !asc);
                  } else {
                    onSort(VideoSortKey.values.byName(v), asc);
                  }
                },
                itemBuilder: (_) => [
                  for (final k in VideoSortKey.values)
                    CheckedPopupMenuItem(
                      value: k.name,
                      checked: k == sort,
                      child: Text(k.label),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: '__dir',
                    child: Row(
                      children: [
                        Icon(asc ? Icons.arrow_upward : Icons.arrow_downward,
                            size: 16),
                        const SizedBox(width: 8),
                        Text(asc ? 'Ascending' : 'Descending'),
                      ],
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: onToggleSelectAll,
                icon: Icon(allSelected ? Icons.remove_done : Icons.done_all,
                    size: 18),
                label: Text(allSelected ? 'Clear' : 'Select all'),
              ),
            ],
          ),
        ),
        // Tab chips.
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final t in VideoTab.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: Icon(t.icon,
                        size: 16,
                        color: t == tab ? Colors.white : theme.iconTheme.color),
                    label: Text(t.label),
                    selected: t == tab,
                    labelStyle: TextStyle(
                        color: t == tab ? Colors.white : null,
                        fontWeight: FontWeight.w600),
                    selectedColor: AppColors.accent,
                    onSelected: (_) => onTabChanged(t),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------------------- //
// Filter bar (duration buckets / size thresholds)
// --------------------------------------------------------------------------- //
class _FilterBar extends StatelessWidget {
  final VideoTab tab;
  final DurationBucket? bucket;
  final int sizeThreshold;
  final ValueChanged<DurationBucket?> onBucket;
  final ValueChanged<int> onSize;
  final VoidCallback onCustomSize;

  const _FilterBar({
    required this.tab,
    required this.bucket,
    required this.sizeThreshold,
    required this.onBucket,
    required this.onSize,
    required this.onCustomSize,
  });

  @override
  Widget build(BuildContext context) {
    if (tab == VideoTab.shortVideos || tab == VideoTab.duration) {
      final buckets =
          tab == VideoTab.shortVideos ? shortDurationBuckets : longDurationBuckets;
      return _ChipRow(children: [
        _chip(context, 'All', bucket == null, () => onBucket(null)),
        for (final b in buckets)
          _chip(context, b.label, bucket == b, () => onBucket(b)),
      ]);
    }
    if (tab == VideoTab.largeFiles) {
      return _ChipRow(children: [
        _chip(context, 'All sizes', sizeThreshold == 0, () => onSize(0)),
        for (final s in sizeThresholds)
          _chip(context, s.label, sizeThreshold == s.bytes, () => onSize(s.bytes)),
        _chip(context, 'Custom…', false, onCustomSize),
      ]);
    }
    return const SizedBox.shrink();
  }

  Widget _chip(
      BuildContext context, String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _ChipRow extends StatelessWidget {
  final List<Widget> children;
  const _ChipRow({required this.children});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: children,
      ),
    );
  }
}

// --------------------------------------------------------------------------- //
// Grids
// --------------------------------------------------------------------------- //
class _FlatGrid extends StatelessWidget {
  final List<VideoItem> videos;
  final VideoSelection selection;
  final List<String> ordered;
  final double thumbWidth;
  final void Function(String path, List<String> ordered) onTap;
  final ValueChanged<String> onOpen;

  const _FlatGrid({
    required this.videos,
    required this.selection,
    required this.ordered,
    required this.thumbWidth,
    required this.onTap,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: thumbWidth,
        mainAxisExtent: thumbWidth * 9 / 16 + 66,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: videos.length,
      itemBuilder: (context, i) {
        final v = videos[i];
        return VideoCard(
          item: v,
          selected: selection.contains(v.path),
          onTap: () => onTap(v.path, ordered),
          onOpen: () => onOpen(v.path),
        );
      },
    );
  }
}

class _GroupedList extends StatelessWidget {
  final List<VideoGroup> groups;
  final List<VideoItem> flat;
  final VideoSelection selection;
  final List<String> ordered;
  final double thumbWidth;
  final void Function(String path, List<String> ordered) onTap;
  final ValueChanged<String> onOpen;

  const _GroupedList({
    required this.groups,
    required this.flat,
    required this.selection,
    required this.ordered,
    required this.thumbWidth,
    required this.onTap,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: groups.length,
      itemBuilder: (context, gi) {
        final g = groups[gi];
        final bool similar = g.kind == 'similar';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: gi == 0 ? 0 : 22, bottom: 10),
              child: Row(
                children: [
                  Text(
                    '${similar ? 'Similar' : 'Duplicate'} group ${gi + 1}',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${g.videos.length} videos • recover ${Formatters.bytes(g.recoverableBytes)}',
                    style: theme.textTheme.labelMedium,
                  ),
                ],
              ),
            ),
            if (similar && g.reasons.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    const PillBadge(
                        text: 'Recommended to keep',
                        color: AppColors.success,
                        icon: Icons.star),
                    for (final r in g.reasons)
                      PillBadge(text: r, color: AppColors.accent),
                  ],
                ),
              ),
            GridView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: thumbWidth,
                mainAxisExtent: thumbWidth * 9 / 16 + 66,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemCount: g.videos.length,
              itemBuilder: (context, i) {
                final v = g.videos[i];
                final bool isKeeper = v.path == g.keepPath;
                return Stack(
                  children: [
                    VideoCard(
                      item: v,
                      selected: selection.contains(v.path),
                      onTap: () => onTap(v.path, ordered),
                      onOpen: () => onOpen(v.path),
                    ),
                    if (isKeeper)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.success,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.star, size: 12, color: Colors.white),
                            SizedBox(width: 3),
                            Text('Keep',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                  ],
                );
              },
            ),
            const Divider(height: 30),
          ],
        );
      },
    );
  }
}

// --------------------------------------------------------------------------- //
// Footer
// --------------------------------------------------------------------------- //
class _Footer extends StatelessWidget {
  final int selectedCount;
  final int selectedBytes;
  final VoidCallback onDelete;

  const _Footer({
    required this.selectedCount,
    required this.selectedBytes,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool has = selectedCount > 0;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.colorScheme.outline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      child: Row(
        children: [
          Icon(has ? Icons.check_circle : Icons.info_outline,
              size: 18, color: has ? AppColors.accent : theme.iconTheme.color),
          const SizedBox(width: 8),
          Text(
            has
                ? '$selectedCount selected • ${Formatters.bytes(selectedBytes)}'
                : 'Click to select • Ctrl/Shift-click for multi-select • double-click to open',
            style: theme.textTheme.bodyLarge,
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: has ? onDelete : null,
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: Text(has ? 'Delete Selected ($selectedCount)' : 'Delete Selected'),
          ),
        ],
      ),
    );
  }
}
