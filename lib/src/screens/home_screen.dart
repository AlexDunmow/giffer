import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/giffer_controller.dart';
import '../models/app_config.dart';
import '../models/gif_item.dart';
import '../services/image_memory_policy.dart';
import '../theme.dart';
import '../widgets/gif_grid.dart';

enum _AppView { library, favorites, search }

const _compactPageOrder = [
  _AppView.favorites,
  _AppView.library,
  _AppView.search,
];

enum _LibraryAction { upload, paste, url }

class GifferHomeScreen extends StatefulWidget {
  const GifferHomeScreen({required this.controller, super.key});

  final GifferController controller;

  @override
  State<GifferHomeScreen> createState() => _GifferHomeScreenState();
}

class _GifferHomeScreenState extends State<GifferHomeScreen>
    with WidgetsBindingObserver {
  static const _windowChannel = MethodChannel('dev.giffer/window');

  _AppView _view = _AppView.library;
  final _shortcutFocusNode = FocusNode();
  final _searchTextController = TextEditingController();
  final _librarySearchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _searchScrollController = ScrollController();
  Timer? _debounce;
  String _libraryQuery = '';
  bool _renderMedia = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _windowChannel.setMethodCallHandler(_handleWindowMethod);
    _searchScrollController.addListener(_handleSearchScroll);
  }

  Future<Object?> _handleWindowMethod(MethodCall call) async {
    switch (call.method) {
      case 'prepareToHide':
        _setMediaRendering(false, clearAfterFrame: false);
        await WidgetsBinding.instance.endOfFrame;
        clearGifferImageCache();
        return null;
      case 'restoreAfterShow':
        _setMediaRendering(true);
        return null;
      default:
        throw MissingPluginException('Unknown window method: ${call.method}');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final renderMedia = state == AppLifecycleState.resumed;
    _setMediaRendering(renderMedia);
  }

  void _setMediaRendering(bool renderMedia, {bool clearAfterFrame = true}) {
    if (_renderMedia == renderMedia) return;

    setState(() => _renderMedia = renderMedia);
    if (!renderMedia) {
      _debounce?.cancel();
      widget.controller.suspendTransientWork();
      if (clearAfterFrame) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          clearGifferImageCache();
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _windowChannel.setMethodCallHandler(null);
    _debounce?.cancel();
    _shortcutFocusNode.dispose();
    _searchTextController.dispose();
    _librarySearchController.dispose();
    _searchFocusNode.dispose();
    _searchScrollController
      ..removeListener(_handleSearchScroll)
      ..dispose();
    super.dispose();
  }

  void _handleSearchScroll() {
    if (!_searchScrollController.hasClients) return;
    final position = _searchScrollController.position;
    if (position.pixels > position.maxScrollExtent - 420) {
      widget.controller.loadMore();
    }
  }

  void _showPage(_AppView view) {
    // Kept-alive pages stay mounted, so a focused field on a hidden page would
    // keep the keyboard open and scroll the PageView back to itself.
    _shortcutFocusNode.requestFocus();
    if (view != _view) setState(() => _view = view);
  }

  void _selectView(_AppView view) {
    setState(() => _view = view);
    if (view == _AppView.search) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocusNode.requestFocus();
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => widget.controller.search(value),
    );
  }

  Future<void> _uploadGif() async {
    const gifType = XTypeGroup(
      label: 'GIF',
      extensions: ['gif'],
      mimeTypes: ['image/gif'],
      uniformTypeIdentifiers: ['com.compuserve.gif'],
    );
    final file = await openFile(acceptedTypeGroups: [gifType]);
    if (file == null) return;
    await _runLibraryImport(
      () async => widget.controller.importBytes(
        await file.readAsBytes(),
        fileName: file.name,
      ),
    );
  }

  Future<void> _pasteGif() {
    return _runLibraryImport(widget.controller.importFromClipboard);
  }

  Future<void> _downloadGif() async {
    final textController = TextEditingController();
    final url = await showDialog<Uri>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add from URL'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: TextField(
            controller: textController,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              hintText: 'https://example.com/image.gif',
              prefixIcon: Icon(Icons.link_rounded),
            ),
            onSubmitted: (value) {
              final uri = Uri.tryParse(value.trim());
              if (uri != null) Navigator.pop(context, uri);
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
          FilledButton.icon(
            onPressed: () {
              final uri = Uri.tryParse(textController.text.trim());
              if (uri != null) Navigator.pop(context, uri);
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('DOWNLOAD'),
          ),
        ],
      ),
    );
    textController.dispose();
    if (url == null) return;
    await _runLibraryImport(() => widget.controller.importUrl(url));
  }

  Future<void> _runLibraryImport(Future<void> Function() operation) async {
    try {
      await operation();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('GIF added to library')));
    } on Object catch (error) {
      if (mounted) _showError(_messageFor(error));
    }
  }

  Future<void> _useGif(GifItem item) async {
    try {
      await widget.controller.useGif(item);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_rounded, color: GifferColors.canvas, size: 18),
                SizedBox(width: 9),
                Text('GIF copied and saved'),
              ],
            ),
            duration: Duration(seconds: 2),
          ),
        );
    } on Object catch (error) {
      if (!mounted) return;
      _showError(_messageFor(error));
    }
  }

  Future<void> _saveGifAs(GifItem item) async {
    try {
      final saved = await widget.controller.saveGifAs(item);
      if (!saved || !mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('GIF saved'),
            duration: Duration(seconds: 2),
          ),
        );
    } on Object catch (error) {
      if (mounted) {
        _showError(
          _messageFor(error, fallback: 'That GIF could not be saved.'),
        );
      }
    }
  }

  Future<void> _toggleFavorite(GifItem item) async {
    final adding = !item.isFavorite;
    try {
      await widget.controller.toggleFavorite(item);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              adding ? 'Added to favourites' : 'Removed from favourites',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    } on Object catch (error) {
      if (mounted) _showError(_messageFor(error));
    }
  }

  Future<void> _renameGif(GifItem item) async {
    final textController = TextEditingController(text: item.title);
    final nextName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename GIF'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: TextField(
            controller: textController,
            autofocus: true,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Name',
              prefixIcon: Icon(Icons.edit_rounded),
            ),
            onSubmitted: (value) => Navigator.pop(context, value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, textController.text),
            child: const Text('RENAME'),
          ),
        ],
      ),
    );
    textController.dispose();
    if (nextName == null) return;
    try {
      await widget.controller.renameGif(item, nextName);
    } on Object catch (error) {
      if (mounted) _showError(_messageFor(error));
    }
  }

  Future<void> _deleteGif(GifItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove GIF?'),
        content: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('REMOVE'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.controller.deleteFromLibrary(item);
    } on Object catch (error) {
      if (mounted) _showError(_messageFor(error));
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _messageFor(
    Object error, {
    String fallback = 'That GIF could not be copied.',
  }) {
    if (error is FormatException) return error.message;
    if (error is HttpException) return error.message;
    if (error is UnsupportedError) return error.message ?? 'Not supported.';
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _selectView(_AppView.search),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _selectView(_AppView.library),
      },
      child: Focus(
        focusNode: _shortcutFocusNode,
        autofocus: true,
        child: PopScope(
          canPop: _view == _AppView.library,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _selectView(_AppView.library);
          },
          child: Scaffold(
            body: SafeArea(
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 720;
                      return Column(
                        children: [
                          _TopBar(
                            controller: widget.controller,
                            onSettings: _showSettings,
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: compact
                                ? _SwipePages(
                                    selected: _view,
                                    onPageChanged: _showPage,
                                    children: [
                                      for (final view in _compactPageOrder)
                                        _buildContent(view),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      _SideNavigation(
                                        selected: _view,
                                        onSelected: _selectView,
                                        libraryCount:
                                            widget.controller.library.length,
                                        favoriteCount:
                                            widget.controller.favorites.length,
                                      ),
                                      const VerticalDivider(width: 1),
                                      Expanded(child: _buildContent()),
                                    ],
                                  ),
                          ),
                          if (compact) ...[
                            const Divider(height: 1),
                            _BottomNavigation(
                              selected: _view,
                              onSelected: _selectView,
                            ),
                          ],
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent([_AppView? page]) {
    if (!_renderMedia) {
      return const SizedBox.shrink(key: ValueKey('suspended'));
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: switch (page ?? _view) {
        _AppView.library => _LibraryView(
          key: const ValueKey('library'),
          items: widget.controller.library,
          busyItemIds: widget.controller.busyItemIds,
          onUse: _useGif,
          onSaveAs: widget.controller.canSaveAs ? _saveGifAs : null,
          onToggleFavorite: _toggleFavorite,
          onRename: _renameGif,
          onDelete: _deleteGif,
          onSearch: () => _selectView(_AppView.search),
          onUpload: _uploadGif,
          onPaste: _pasteGif,
          onDownload: _downloadGif,
          importing: widget.controller.importing,
          searchController: _librarySearchController,
          searchQuery: _libraryQuery,
          onSearchChanged: (value) => setState(() => _libraryQuery = value),
        ),
        _AppView.favorites => _FavoritesView(
          key: const ValueKey('favorites'),
          items: widget.controller.favorites,
          busyItemIds: widget.controller.busyItemIds,
          onUse: _useGif,
          onSaveAs: widget.controller.canSaveAs ? _saveGifAs : null,
          onToggleFavorite: _toggleFavorite,
          onRename: _renameGif,
          onDelete: _deleteGif,
          onSearch: () => _selectView(_AppView.search),
        ),
        _AppView.search => _SearchView(
          key: const ValueKey('search'),
          controller: widget.controller,
          textController: _searchTextController,
          focusNode: _searchFocusNode,
          scrollController: _searchScrollController,
          onChanged: _onSearchChanged,
          onUse: _useGif,
          onSaveAs: widget.controller.canSaveAs ? _saveGifAs : null,
          onToggleFavorite: _toggleFavorite,
        ),
      },
    );
  }

  Future<void> _showSettings() async {
    final giphyController = TextEditingController(
      text: widget.controller.config.giphyApiKey,
    );
    var revealGiphy = false;

    final next = await showDialog<AppConfig>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(24, 22, 16, 8),
          title: Row(
            children: [
              const Expanded(child: Text('Search sources')),
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ApiKeyField(
                  label: 'GIPHY API KEY',
                  color: GifferColors.warning,
                  controller: giphyController,
                  obscure: !revealGiphy,
                  onToggleVisibility: () =>
                      setDialogState(() => revealGiphy = !revealGiphy),
                ),
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(24, 10, 24, 22),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('CANCEL'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(
                context,
                AppConfig(giphyApiKey: giphyController.text.trim()),
              ),
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('SAVE'),
            ),
          ],
        ),
      ),
    );
    giphyController.dispose();
    if (next == null) return;

    try {
      await widget.controller.saveConfig(next);
    } on Object {
      if (mounted) _showError('Settings could not be saved.');
    }
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller, required this.onSettings});

  final GifferController controller;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Container(
              width: 27,
              height: 27,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: GifferColors.coral,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'G',
                style: TextStyle(
                  color: GifferColors.canvas,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'GIFFER',
              style: TextStyle(
                color: GifferColors.text,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
            const Spacer(),
            _SourceStatus(
              label: 'GIPHY',
              connected: controller.config.hasGiphy,
              color: GifferColors.warning,
            ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: onSettings,
              tooltip: 'Search source settings',
              icon: const Icon(Icons.tune_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceStatus extends StatelessWidget {
  const _SourceStatus({
    required this.label,
    required this.connected,
    required this.color,
  });

  final String label;
  final bool connected;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: connected ? color : GifferColors.line,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            color: GifferColors.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
        ),
      ],
    );
  }
}

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({
    required this.selected,
    required this.onSelected,
    required this.libraryCount,
    required this.favoriteCount,
  });

  final _AppView selected;
  final ValueChanged<_AppView> onSelected;
  final int libraryCount;
  final int favoriteCount;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 174,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 18, 10, 12),
        child: Column(
          children: [
            _NavigationButton(
              icon: Icons.collections_bookmark_outlined,
              selectedIcon: Icons.collections_bookmark_rounded,
              label: 'My library',
              selected: selected == _AppView.library,
              trailing: '$libraryCount',
              onTap: () => onSelected(_AppView.library),
            ),
            const SizedBox(height: 5),
            _NavigationButton(
              icon: Icons.star_border_rounded,
              selectedIcon: Icons.star_rounded,
              label: 'Favourites',
              selected: selected == _AppView.favorites,
              trailing: '$favoriteCount',
              onTap: () => onSelected(_AppView.favorites),
            ),
            const SizedBox(height: 5),
            _NavigationButton(
              icon: Icons.search_rounded,
              selectedIcon: Icons.search_rounded,
              label: 'Search',
              selected: selected == _AppView.search,
              onTap: () => onSelected(_AppView.search),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavigationButton extends StatelessWidget {
  const _NavigationButton({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? GifferColors.surfaceRaised : Colors.transparent,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: SizedBox(
          height: 45,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  size: 20,
                  color: selected ? GifferColors.coral : GifferColors.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? GifferColors.text : GifferColors.muted,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (trailing != null)
                  Text(
                    trailing!,
                    style: const TextStyle(
                      color: GifferColors.muted,
                      fontSize: 11,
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

class _BottomNavigation extends StatelessWidget {
  const _BottomNavigation({required this.selected, required this.onSelected});

  final _AppView selected;
  final ValueChanged<_AppView> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 60,
      child: Row(
        children: [
          Expanded(
            child: _BottomNavButton(
              icon: Icons.star_rounded,
              label: 'Favourites',
              selected: selected == _AppView.favorites,
              onTap: () => onSelected(_AppView.favorites),
            ),
          ),
          Expanded(
            child: _BottomNavButton(
              icon: Icons.collections_bookmark_rounded,
              label: 'Library',
              selected: selected == _AppView.library,
              onTap: () => onSelected(_AppView.library),
            ),
          ),
          Expanded(
            child: _BottomNavButton(
              icon: Icons.search_rounded,
              label: 'Search',
              selected: selected == _AppView.search,
              onTap: () => onSelected(_AppView.search),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomNavButton extends StatelessWidget {
  const _BottomNavButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 21,
            color: selected ? GifferColors.coral : GifferColors.muted,
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              color: selected ? GifferColors.text : GifferColors.muted,
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _SwipePages extends StatefulWidget {
  const _SwipePages({
    required this.selected,
    required this.onPageChanged,
    required this.children,
  });

  final _AppView selected;
  final ValueChanged<_AppView> onPageChanged;
  final List<Widget> children;

  @override
  State<_SwipePages> createState() => _SwipePagesState();
}

class _SwipePagesState extends State<_SwipePages> {
  late final _controller = PageController(initialPage: _selectedPage);

  int get _selectedPage => _compactPageOrder.indexOf(widget.selected);

  @override
  void didUpdateWidget(_SwipePages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected &&
        _controller.hasClients &&
        _controller.page?.round() != _selectedPage) {
      _controller.jumpToPage(_selectedPage);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView(
      controller: _controller,
      onPageChanged: (index) => widget.onPageChanged(_compactPageOrder[index]),
      children: [
        for (final (index, child) in widget.children.indexed)
          _KeepAlivePage(
            child: TickerMode(enabled: index == _selectedPage, child: child),
          ),
      ],
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _LibraryView extends StatelessWidget {
  const _LibraryView({
    required this.items,
    required this.busyItemIds,
    required this.onUse,
    required this.onSaveAs,
    required this.onToggleFavorite,
    required this.onRename,
    required this.onDelete,
    required this.onSearch,
    required this.onUpload,
    required this.onPaste,
    required this.onDownload,
    required this.importing,
    required this.searchController,
    required this.searchQuery,
    required this.onSearchChanged,
    super.key,
  });

  final List<GifItem> items;
  final Set<String> busyItemIds;
  final ValueChanged<GifItem> onUse;
  final ValueChanged<GifItem>? onSaveAs;
  final ValueChanged<GifItem> onToggleFavorite;
  final ValueChanged<GifItem> onRename;
  final ValueChanged<GifItem> onDelete;
  final VoidCallback onSearch;
  final VoidCallback onUpload;
  final VoidCallback onPaste;
  final VoidCallback onDownload;
  final bool importing;
  final TextEditingController searchController;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;

  @override
  Widget build(BuildContext context) {
    final normalizedQuery = searchQuery.trim().toLowerCase();
    final visibleItems = normalizedQuery.isEmpty
        ? items
        : items
              .where(
                (item) => item.title.toLowerCase().contains(normalizedQuery),
              )
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: 'My library',
          detail: normalizedQuery.isEmpty
              ? '${items.length} ${items.length == 1 ? 'GIF' : 'GIFS'}'
              : '${visibleItems.length} OF ${items.length}',
          action: _LibraryAddMenu(
            importing: importing,
            onSelected: (action) => switch (action) {
              _LibraryAction.upload => onUpload(),
              _LibraryAction.paste => onPaste(),
              _LibraryAction.url => onDownload(),
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: TextField(
            controller: searchController,
            onChanged: onSearchChanged,
            decoration: InputDecoration(
              hintText: 'Search library',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: searchQuery.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        searchController.clear();
                        onSearchChanged('');
                      },
                      tooltip: 'Clear library search',
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? _EmptyLibrary(onSearch: onSearch)
              : visibleItems.isEmpty
              ? const Center(child: Text('No matches'))
              : GifGrid(
                  items: visibleItems,
                  busyItemIds: busyItemIds,
                  onUse: onUse,
                  onSaveAs: onSaveAs,
                  onToggleFavorite: onToggleFavorite,
                  onRename: onRename,
                  onDelete: onDelete,
                ),
        ),
      ],
    );
  }
}

class _FavoritesView extends StatelessWidget {
  const _FavoritesView({
    required this.items,
    required this.busyItemIds,
    required this.onUse,
    required this.onSaveAs,
    required this.onToggleFavorite,
    required this.onRename,
    required this.onDelete,
    required this.onSearch,
    super.key,
  });

  final List<GifItem> items;
  final Set<String> busyItemIds;
  final ValueChanged<GifItem> onUse;
  final ValueChanged<GifItem>? onSaveAs;
  final ValueChanged<GifItem> onToggleFavorite;
  final ValueChanged<GifItem> onRename;
  final ValueChanged<GifItem> onDelete;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: 'Favourites',
          detail: '${items.length} ${items.length == 1 ? 'GIF' : 'GIFS'}',
        ),
        Expanded(
          child: items.isEmpty
              ? _EmptyFavorites(onSearch: onSearch)
              : GifGrid(
                  items: items,
                  busyItemIds: busyItemIds,
                  onUse: onUse,
                  onSaveAs: onSaveAs,
                  onToggleFavorite: onToggleFavorite,
                  onRename: onRename,
                  onDelete: onDelete,
                ),
        ),
      ],
    );
  }
}

class _EmptyFavorites extends StatelessWidget {
  const _EmptyFavorites({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.star_border_rounded,
              color: GifferColors.line,
              size: 54,
            ),
            const SizedBox(height: 18),
            Text(
              'No favourites yet',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onSearch,
              icon: const Icon(Icons.search_rounded, size: 19),
              label: const Text('SEARCH GIFS'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.collections_bookmark_outlined,
              color: GifferColors.line,
              size: 54,
            ),
            const SizedBox(height: 18),
            Text(
              'No saved GIFs',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onSearch,
              icon: const Icon(Icons.search_rounded, size: 19),
              label: const Text('SEARCH GIFS'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchView extends StatelessWidget {
  const _SearchView({
    required this.controller,
    required this.textController,
    required this.focusNode,
    required this.scrollController,
    required this.onChanged,
    required this.onUse,
    required this.onSaveAs,
    required this.onToggleFavorite,
    super.key,
  });

  final GifferController controller;
  final TextEditingController textController;
  final FocusNode focusNode;
  final ScrollController scrollController;
  final ValueChanged<String> onChanged;
  final ValueChanged<GifItem> onUse;
  final ValueChanged<GifItem>? onSaveAs;
  final ValueChanged<GifItem> onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: TextField(
            controller: textController,
            focusNode: focusNode,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search GIFs',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: textController.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        textController.clear();
                        onChanged('');
                      },
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
        ),
        if (controller.searchWarning case final warning?)
          _SearchNotice(message: warning, warning: true),
        Expanded(child: _buildBody(context)),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    if (controller.searching) {
      return const Center(
        child: SizedBox.square(
          dimension: 32,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: GifferColors.coral,
          ),
        ),
      );
    }
    if (controller.searchError case final error?) {
      return _SearchFailure(
        message: error,
        onRetry: () => controller.search(controller.query),
      );
    }
    if (controller.query.isEmpty) {
      return _SearchSuggestions(
        onSelected: (value) {
          textController.text = value;
          textController.selection = TextSelection.collapsed(
            offset: value.length,
          );
          controller.search(value);
        },
      );
    }
    if (controller.searchResults.isEmpty) {
      return const Center(child: Text('No matches'));
    }
    return GifGrid(
      controller: scrollController,
      items: controller.searchResults,
      busyItemIds: controller.busyItemIds,
      onUse: onUse,
      onSaveAs: onSaveAs,
      onToggleFavorite: onToggleFavorite,
      footer: controller.loadingMore
          ? const Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: GifferColors.coral,
                ),
              ),
            )
          : null,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.detail,
    this.action,
  });

  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          Text(
            detail,
            style: const TextStyle(
              color: GifferColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}

class _LibraryAddMenu extends StatelessWidget {
  const _LibraryAddMenu({required this.importing, required this.onSelected});

  final bool importing;
  final ValueChanged<_LibraryAction> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_LibraryAction>(
      enabled: !importing,
      onSelected: onSelected,
      tooltip: 'Add to library',
      icon: importing
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: GifferColors.coral,
              ),
            )
          : const Icon(Icons.add_rounded),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: _LibraryAction.upload,
          child: _MenuItem(
            icon: Icons.upload_file_rounded,
            label: 'Upload GIF',
          ),
        ),
        PopupMenuItem(
          value: _LibraryAction.paste,
          child: _MenuItem(icon: Icons.content_paste_rounded, label: 'Paste'),
        ),
        PopupMenuItem(
          value: _LibraryAction.url,
          child: _MenuItem(icon: Icons.link_rounded, label: 'From URL'),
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

class _SearchSuggestions extends StatelessWidget {
  const _SearchSuggestions({required this.onSelected});

  final ValueChanged<String> onSelected;

  static const suggestions = ['Celebration', 'Thank you', 'Nope', 'Applause'];

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final suggestion in suggestions)
              OutlinedButton(
                onPressed: () => onSelected(suggestion),
                child: Text(suggestion.toUpperCase()),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchFailure extends StatelessWidget {
  const _SearchFailure({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_outlined,
              color: GifferColors.muted,
              size: 42,
            ),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            IconButton.filled(
              onPressed: onRetry,
              tooltip: 'Retry search',
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchNotice extends StatelessWidget {
  const _SearchNotice({required this.message, required this.warning});

  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: GifferColors.surfaceRaised,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      child: Row(
        children: [
          Icon(
            warning ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
            size: 17,
            color: warning ? GifferColors.warning : GifferColors.mint,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _ApiKeyField extends StatelessWidget {
  const _ApiKeyField({
    required this.label,
    required this.color,
    required this.controller,
    required this.obscure,
    required this.onToggleVisibility,
  });

  final String label;
  final Color color;
  final TextEditingController controller;
  final bool obscure;
  final VoidCallback onToggleVisibility;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                color: GifferColors.muted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: obscure,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            suffixIcon: IconButton(
              onPressed: onToggleVisibility,
              tooltip: obscure ? 'Show API key' : 'Hide API key',
              icon: Icon(
                obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
