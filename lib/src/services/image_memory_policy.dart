import 'package:flutter/painting.dart';

const int gifferImageCacheBytes = 32 * 1024 * 1024;
const int gifferImageCacheEntries = 80;

void configureGifferImageCache() {
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSize = gifferImageCacheEntries;
  cache.maximumSizeBytes = gifferImageCacheBytes;
}

void clearGifferImageCache() {
  final cache = PaintingBinding.instance.imageCache;
  cache.clear();
  cache.clearLiveImages();
}
