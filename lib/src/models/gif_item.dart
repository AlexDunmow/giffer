import 'dart:io';

enum GifProvider { library, tenor, giphy }

class GifItem {
  const GifItem({
    required this.id,
    required this.title,
    required this.provider,
    required this.previewUrl,
    required this.originalUrl,
    this.width,
    this.height,
    this.localPath,
    this.modifiedAt,
    this.isFavorite = false,
  });

  final String id;
  final String title;
  final GifProvider provider;
  final Uri? previewUrl;
  final Uri? originalUrl;
  final int? width;
  final int? height;
  final String? localPath;
  final DateTime? modifiedAt;
  final bool isFavorite;

  bool get isLocal => localPath != null;
  File? get localFile => localPath == null ? null : File(localPath!);

  GifItem copyWith({
    String? localPath,
    DateTime? modifiedAt,
    bool? isFavorite,
  }) {
    return GifItem(
      id: id,
      title: title,
      provider: provider,
      previewUrl: previewUrl,
      originalUrl: originalUrl,
      width: width,
      height: height,
      localPath: localPath ?? this.localPath,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  String get providerLabel => switch (provider) {
    GifProvider.library => 'LIBRARY',
    GifProvider.tenor => 'WEB',
    GifProvider.giphy => 'GIPHY',
  };
}
