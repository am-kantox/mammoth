import 'package:material_ui/material_ui.dart';

import '../core/html_text_parser.dart';
import '../l10n/app_localizations.dart';
import '../services/translation_service.dart';
import '../theme/mammoth_theme.dart';

/// Opens a language picker dialog allowing the user to translate a toot into
/// any supported language (even if the toot is already in the default language).
Future<String?> showTranslationLanguagePicker(
  BuildContext context, {
  String? currentCode,
}) {
  final l10n = AppLocalizations.of(context);
  final palette = MammothPalette.of(context);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.translateToTitle),
      content: SizedBox(
        width: 320,
        height: 360,
        child: ListView.builder(
          itemCount: kTranslationLanguages.length,
          itemBuilder: (context, index) {
            final lang = kTranslationLanguages[index];
            final selected =
                currentCode != null &&
                lang.code.toLowerCase() == currentCode.toLowerCase();
            return ListTile(
              dense: true,
              key: Key('translate_lang_${lang.code}'),
              title: Text(
                lang.nativeName,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              subtitle: Text(
                '${lang.englishName} (${lang.code})',
                style: TextStyle(fontSize: 11.5, color: palette.textSecondary),
              ),
              trailing: selected
                  ? Icon(Icons.check_rounded, size: 18, color: palette.accent)
                  : null,
              onTap: () => Navigator.of(dialogContext).pop(lang.code),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    ),
  );
}

/// Inline translation block displayed beneath a toot's body when a translation
/// is in progress, succeeded, or failed.
class PostTranslationPanel extends StatelessWidget {
  const PostTranslationPanel({
    super.key,
    required this.state,
    required this.sanitizeLinks,
    required this.onChangeLanguage,
    required this.onDismiss,
    this.onOpenUrl,
    this.fontSize = 14.0,
  });

  final StatusTranslationState state;
  final bool sanitizeLinks;
  final VoidCallback onChangeLanguage;
  final VoidCallback onDismiss;
  final void Function(String url)? onOpenUrl;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    final targetLang = languageByCode(state.targetLang ?? 'en');

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.translate_rounded, size: 14, color: palette.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: onChangeLanguage,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              state.loading
                                  ? l10n.translatingTo(targetLang.nativeName)
                                  : l10n.translatedTo(targetLang.nativeName),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.accent,
                              ),
                            ),
                            Icon(
                              Icons.arrow_drop_down_rounded,
                              size: 16,
                              color: palette.accent,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (state.result != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: palette.border),
                        ),
                        child: Text(
                          state.result!.isLocal
                              ? '${l10n.localLabel} · ${state.result!.provider}'
                              : state.result!.provider,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    l10n.original,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (state.loading)
            const LinearProgressIndicator(minHeight: 2)
          else if (state.error != null)
            Text(
              state.error!,
              style: const TextStyle(fontSize: 12.5, color: Colors.redAccent),
            )
          else if (state.result != null)
            _buildTranslatedBody(palette, state.result!),
        ],
      ),
    );
  }

  Widget _buildTranslatedBody(
    MammothPalette palette,
    TranslationResult result,
  ) {
    final baseStyle = TextStyle(
      color: palette.textPrimary,
      fontSize: fontSize,
      height: 1.38,
    );
    if (result.isHtml) {
      final linkStyle = baseStyle.copyWith(
        color: palette.accent,
        decoration: TextDecoration.underline,
        decorationColor: palette.accent.withValues(alpha: 0.5),
      );
      final spans = parseActivityPubHtml(
        html: result.translatedText,
        baseStyle: baseStyle,
        linkStyle: linkStyle,
        sanitizeLinks: sanitizeLinks,
        onLinkTap: onOpenUrl,
      );
      return Text.rich(TextSpan(children: spans));
    }
    return SelectableText(result.translatedText, style: baseStyle);
  }
}
