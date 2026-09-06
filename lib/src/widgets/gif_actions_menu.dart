import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

import '../theme.dart';

enum _GifAction { saveAs, rename, delete }

class GifActionsMenu extends StatelessWidget {
  const GifActionsMenu({
    this.busy = false,
    this.onSaveAs,
    this.onRename,
    this.onDelete,
    super.key,
  });

  final bool busy;
  final VoidCallback? onSaveAs;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_GifAction>(
      tooltip: 'GIF actions',
      enabled: !busy,
      icon: const Icon(Icons.more_vert_rounded, size: 20),
      color: GifferColors.surfaceRaised,
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xE6171A18),
        foregroundColor: GifferColors.text,
        minimumSize: const Size.square(36),
      ),
      onSelected: (action) {
        switch (action) {
          case _GifAction.saveAs:
            onSaveAs?.call();
          case _GifAction.rename:
            onRename?.call();
          case _GifAction.delete:
            onDelete?.call();
        }
      },
      itemBuilder: (context) => [
        if (onSaveAs != null)
          const PopupMenuItem(
            value: _GifAction.saveAs,
            child: _MenuItem(icon: Icons.save_alt_rounded, label: 'Save As…'),
          ),
        if (onRename != null)
          const PopupMenuItem(
            value: _GifAction.rename,
            child: _MenuItem(icon: Icons.edit_rounded, label: 'Rename'),
          ),
        if (onDelete != null)
          const PopupMenuItem(
            value: _GifAction.delete,
            child: _MenuItem(
              icon: Icons.delete_outline_rounded,
              label: 'Remove',
            ),
          ),
      ],
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 19), const SizedBox(width: 10), Text(label)],
    );
  }
}

@Preview(name: 'GIF actions', size: Size(280, 240))
Widget gifActionsMenuPreview() {
  return MaterialApp(
    theme: buildGifferTheme(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topRight,
        child: GifActionsMenu(
          onSaveAs: () {},
          onRename: () {},
          onDelete: () {},
        ),
      ),
    ),
  );
}
