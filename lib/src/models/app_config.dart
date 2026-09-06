class AppConfig {
  const AppConfig({this.giphyApiKey = ''});

  final String giphyApiKey;

  bool get hasGiphy => giphyApiKey.trim().isNotEmpty;

  AppConfig copyWith({String? giphyApiKey}) {
    return AppConfig(giphyApiKey: giphyApiKey ?? this.giphyApiKey);
  }

  Map<String, Object?> toJson() => {'giphyApiKey': giphyApiKey};

  factory AppConfig.fromJson(Map<String, Object?> json) {
    return AppConfig(giphyApiKey: json['giphyApiKey'] as String? ?? '');
  }
}
