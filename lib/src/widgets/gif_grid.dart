import 'dart:io';

import 'package:flutter/material.dart';

import '../models/gif_item.dart';
import '../theme.dart';
import 'gif_actions_menu.dart';

class GifGrid extends StatelessWidget {
  const GifGrid({
    required this.items,
    required this.busyItemIds,
    required this.onUse,
    required this.onToggleFavorite,
    this.onSaveAs,
    this.onRename,
    this.onDelete,
    this.controller,
    this.footer,
    super.key,
  });

  final List<GifItem> items;
  final Set<String> busyItemIds;
  final ValueChanged<GifItem> onUse;
  final ValueChanged<GifItem> onToggleFavorite;
  final ValueChanged<GifItem>? onSaveAs;
  final ValueChanged<GifItem>? onRename;
  final ValueChanged<GifItem>? onDelete;
  final ScrollController? controller;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final itemCount = items.length + (footer == null ? 0 : 1);
    return GridView.builder(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 250,
        mainAxisExtent: 184,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index >= items.length) return footer!;
        final item = items[index];
        return _GifTile(
          key: ValueKey(item.id),
          item: item,
          busy: busyItemIds.contains(item.id),
          onUse: () => onUse(item),
          onToggleFavorite: () => onToggleFavorite(item),
          onSaveAs: onSaveAs == null ? null : () => onSaveAs!(item),
          onRename: onRename == null ? null : () => onRename!(item),
          onDelete: onDelete == null ? null : () => onDelete!(item),
        );
      },
    );
  }
}

class _GifTile extends StatefulWidget {
  const _GifTile({
    required this.item,
    required this.busy,
    required this.onUse,
    required this.onToggleFavorite,
    required super.key,
    this.onSaveAs,
    this.onRename,
    this.onDelete,
  });

  final GifItem item;
  final bool busy;
  final VoidCallback onUse;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onSaveAs;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  State<_GifTile> createState() => _GifTileState();
}

class _GifTileState extends State<_GifTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 720;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        label: 'Copy ${widget.item.title}',
        child: Material(
          color: const Color(0xFF090A09),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
            side: BorderSide(
              color: _hovered ? GifferColors.coral : GifferColors.line,
              width: _hovered ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.busy ? null : widget.onUse,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _GifImage(item: widget.item),
                if (widget.item.provider == GifProvider.giphy)
                  Positioned(left: 8, top: 8, child: const _ProviderBadge()),
                Positioned(
                  right: 4,
                  top: 4,
                  child: AnimatedOpacity(
                    opacity: widget.item.isFavorite || _hovered || compact
                        ? 1
                        : 0,
                    duration: const Duration(milliseconds: 120),
                    child: IconButton(
                      onPressed: widget.busy ? null : widget.onToggleFavorite,
                      tooltip: widget.item.isFavorite
                          ? 'Remove from favourites'
                          : 'Add to favourites',
                      icon: Icon(
                        widget.item.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        size: 20,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xE6171A18),
                        foregroundColor: widget.item.isFavorite
                            ? GifferColors.warning
                            : GifferColors.text,
                        disabledForegroundColor: GifferColors.muted,
                        minimumSize: const Size.square(36),
                      ),
                    ),
                  ),
                ),
                if (widget.onSaveAs != null ||
                    widget.onRename != null ||
                    widget.onDelete != null)
                  Positioned(
                    right: 4,
                    top: 44,
                    child: AnimatedOpacity(
                      opacity: _hovered || compact ? 1 : 0,
                      duration: const Duration(milliseconds: 120),
                      child: GifActionsMenu(
                        busy: widget.busy,
                        onSaveAs: widget.onSaveAs,
                        onRename: widget.onRename,
                        onDelete: widget.onDelete,
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AnimatedOpacity(
                    opacity: _hovered && !widget.busy ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: Container(
                      height: 39,
                      color: const Color(0xE6171A18),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.copy_rounded,
                            size: 17,
                            color: GifferColors.coral,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              widget.item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.busy)
                  const ColoredBox(
                    color: Color(0xB3101211),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 28,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: GifferColors.coral,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GifImage extends StatelessWidget {
  static const int _maximumDecodeWidth = 512;

  const _GifImage({required this.item});

  final GifItem item;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final physicalWidth =
            (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context))
                .ceil()
                .clamp(1, _maximumDecodeWidth);
        final localPath = item.localPath;
        if (localPath != null) {
          return Image.file(
            File(localPath),
            fit: BoxFit.contain,
            cacheWidth: physicalWidth,
            errorBuilder: _errorBuilder,
          );
        }

        return Image.network(
          item.previewUrl.toString(),
          fit: BoxFit.contain,
          cacheWidth: physicalWidth,
          filterQuality: FilterQuality.medium,
          loadingBuilder: (context, child, event) {
            if (event == null) return child;
            return const Center(
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: GifferColors.muted,
                ),
              ),
            );
          },
          errorBuilder: _errorBuilder,
        );
      },
    );
  }

  Widget _errorBuilder(BuildContext context, Object error, StackTrace? stack) {
    return const Center(
      child: Icon(Icons.broken_image_outlined, color: GifferColors.muted),
    );
  }
}

class _ProviderBadge extends StatelessWidget {
  const _ProviderBadge();

  @override
  Widget build(BuildContext context) {
    const color = GifferColors.warning;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xE6171A18),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          'GIPHY',
          style: TextStyle(
            color: color,
            fontSize: 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}
