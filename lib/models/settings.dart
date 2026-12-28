/// Intentionally spartan application settings.
class SpartanSettings {
  const SpartanSettings({
    this.sanitizeLinks = true,
    this.stripExif = true,
  });

  /// Strip tracking parameters (utm_*, fbclid, gclid, yclid, si, igsh, ref, ...)
  /// on both incoming links (tap/copy/share) and outgoing posts.
  final bool sanitizeLinks;

  /// Losslessly strip EXIF/XMP/IPTC metadata from photos before uploading.
  final bool stripExif;

  SpartanSettings copyWith({
    bool? sanitizeLinks,
    bool? stripExif,
  }) {
    return SpartanSettings(
      sanitizeLinks: sanitizeLinks ?? this.sanitizeLinks,
      stripExif: stripExif ?? this.stripExif,
    );
  }

  Map<String, dynamic> toJson() => {
        'sanitizeLinks': sanitizeLinks,
        'stripExif': stripExif,
      };

  factory SpartanSettings.fromJson(Map<String, dynamic> json) {
    return SpartanSettings(
      sanitizeLinks: json['sanitizeLinks'] as bool? ?? true,
      stripExif: json['stripExif'] as bool? ?? true,
    );
  }
}
