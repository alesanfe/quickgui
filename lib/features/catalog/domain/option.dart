class Option {
  Option(this.option, this.downloader, {this.detail});

  final String option;
  final String downloader;

  /// Per-edition curator metadata emitted by `quickget --list-json`
  /// as the row's `Detail` object (today: OS Museum machines carry
  /// name/version/release_date/provided_by/boot_script/… decoded from
  /// the embedded -info snapshot). Null for OSes/editions without
  /// declared detail — the picker then renders exactly as before.
  final Map<String, Object?>? detail;
}
