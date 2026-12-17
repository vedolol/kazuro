import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../application/lyrics_controller.dart';
import '../core/constants/app_constants.dart';
import 'ui.dart';

/// Searchable list of lyric translation languages. Names are shown in their
/// own language and in English, and the search matches both ("Polski" and
/// "Polish").
class TranslationLanguageDialog extends StatefulWidget {
  final String selected;
  final bool showTranslation;

  const TranslationLanguageDialog({
    super.key,
    required this.selected,
    required this.showTranslation,
  });

  static Future<String?> show(
    BuildContext context, {
    required String selected,
    required bool showTranslation,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => TranslationLanguageDialog(
        selected: selected,
        showTranslation: showTranslation,
      ),
    );
  }

  @override
  State<TranslationLanguageDialog> createState() =>
      _TranslationLanguageDialogState();
}

class _TranslationLanguageDialogState extends State<TranslationLanguageDialog> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 60).clamp(280.0, 430.0);
    final height = (MediaQuery.sizeOf(context).height * 0.72).clamp(
      300.0,
      540.0,
    );
    final languages = searchTranslationLanguages(_search.text);

    return AppearanceDialog(
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.languages,
                    size: 19,
                    color: AppConstants.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Translate lyrics to',
                      style: TextStyle(
                        fontSize: AppFont.title,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                  ),
                  IconAction(
                    icon: LucideIcons.x,
                    size: 16,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _search,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: AppFont.body,
                  color: AppConstants.textPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search languages, e.g. Polski or Polish',
                  hintStyle: const TextStyle(
                    fontSize: AppFont.caption,
                    color: AppConstants.textTertiary,
                  ),
                  prefixIcon: const Icon(
                    LucideIcons.search,
                    size: 17,
                    color: AppConstants.textTertiary,
                  ),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(
                            LucideIcons.x,
                            size: 16,
                            color: AppConstants.textTertiary,
                          ),
                          tooltip: 'Clear',
                          onPressed: () {
                            _search.clear();
                            setState(() {});
                          },
                        ),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 10),
                itemCount: languages.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        LucideIcons.languages,
                        size: 18,
                        color: widget.showTranslation
                            ? AppConstants.textTertiary
                            : AppConstants.textPrimary,
                      ),
                      title: const Text(
                        'No translation',
                        style: TextStyle(
                          fontSize: AppFont.body,
                          color: AppConstants.textSecondary,
                        ),
                      ),
                      trailing: widget.showTranslation
                          ? null
                          : const Icon(
                              LucideIcons.check,
                              size: 17,
                              color: AppConstants.textPrimary,
                            ),
                      onTap: () => Navigator.of(context).pop('__off__'),
                    );
                  }
                  final entry = languages[index - 1];
                  final english =
                      lyricTranslationLanguageEnglish[entry.key] ?? '';
                  final selected =
                      widget.showTranslation && widget.selected == entry.key;
                  final showEnglish =
                      english.isNotEmpty &&
                      english.toLowerCase() != entry.value.toLowerCase();
                  return ListTile(
                    dense: true,
                    title: Text(
                      entry.value,
                      style: TextStyle(
                        fontSize: AppFont.body,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                    subtitle: showEnglish
                        ? Text(
                            english,
                            style: const TextStyle(
                              fontSize: AppFont.small,
                              color: AppConstants.textTertiary,
                            ),
                          )
                        : null,
                    trailing: selected
                        ? const Icon(
                            LucideIcons.check,
                            size: 17,
                            color: AppConstants.textPrimary,
                          )
                        : null,
                    onTap: () => Navigator.of(context).pop(entry.key),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
