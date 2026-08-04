import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../constants/app_constants.dart';
import '../theme/app_colors.dart';

/// A frameless-window scaffold with a custom Windows 11-style title bar:
/// draggable region, app identity on the left, custom min/max/close controls,
/// and a slot for actions (e.g. the theme toggle).
class WindowScaffold extends StatelessWidget {
  final Widget child;
  final List<Widget> actions;

  const WindowScaffold({super.key, required this.child, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _TitleBar(actions: actions),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _TitleBar extends StatelessWidget {
  final List<Widget> actions;
  const _TitleBar({required this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Expanded(
            child: DragToMoveArea(
              child: Container(
                color: Colors.transparent,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.accent, Color(0xFF60A5FA)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.auto_awesome,
                          size: 13, color: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      AppConstants.appName,
                      style: theme.textTheme.labelLarge,
                    ),
                  ],
                ),
              ),
            ),
          ),
          ...actions,
          const SizedBox(width: 4),
          const _WindowButtons(),
        ],
      ),
    );
  }
}

class _WindowButtons extends StatelessWidget {
  const _WindowButtons();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _WinButton(
          icon: Icons.remove,
          onPressed: () => windowManager.minimize(),
        ),
        _WinButton(
          icon: Icons.crop_square,
          iconSize: 13,
          onPressed: () async {
            if (await windowManager.isMaximized()) {
              windowManager.unmaximize();
            } else {
              windowManager.maximize();
            }
          },
        ),
        _WinButton(
          icon: Icons.close,
          isClose: true,
          onPressed: () => windowManager.close(),
        ),
      ],
    );
  }
}

class _WinButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final bool isClose;
  final double iconSize;

  const _WinButton({
    required this.icon,
    required this.onPressed,
    this.isClose = false,
    this.iconSize = 16,
  });

  @override
  State<_WinButton> createState() => _WinButtonState();
}

class _WinButtonState extends State<_WinButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color hoverColor = widget.isClose
        ? AppColors.danger
        : theme.colorScheme.surfaceContainerHighest;
    final Color iconColor = _hover && widget.isClose
        ? Colors.white
        : theme.iconTheme.color ?? Colors.grey;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 46,
          height: 44,
          color: _hover ? hoverColor : Colors.transparent,
          child: Icon(widget.icon, size: widget.iconSize, color: iconColor),
        ),
      ),
    );
  }
}
