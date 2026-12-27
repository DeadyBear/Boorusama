// Package imports:
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/display.dart';
import '../../../../foundation/html.dart';
import '../../../configs/config/providers.dart';
import '../../../posts/listing/providers.dart';
import '../../../search/local/types.dart';
import '../../../search/local/widgets.dart';
import '../providers/suggestion_provider.dart';

class BookmarkSearchBar extends StatelessWidget {
  const BookmarkSearchBar({
    required this.controller,
    required this.postController,
    super.key,
  });

  final TextEditingController controller;
  final PostGridController postController;

  @override
  Widget build(BuildContext context) => LocalSearchBar(
    controller: controller,
    onSearch: postController.refresh,
    suggestionsBuilder: (context, _) => _Overlay(
      controller: controller,
      onTap: (tag) {
        controller.text = completeLastTag(controller.text, tag.tag);
        postController.refresh();
      },
    ),
  );
}

class _Overlay extends ConsumerStatefulWidget {
  const _Overlay({
    required this.controller,
    required this.onTap,
  });

  final TextEditingController controller;
  final ValueChanged<TagWithColor> onTap;

  @override
  ConsumerState<_Overlay> createState() => _OverlayState();
}

class _OverlayState extends ConsumerState<_Overlay> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSuggestions();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    _loadSuggestions();
  }

  void _loadSuggestions() {
    final config = ref.readConfigAuth;
    ref
        .read(tagSuggestionsProvider.notifier)
        .loadSuggestions(config, widget.controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Kurumi.themeOf(context).colorScheme;

    return switch (ref.watch(tagSuggestionsProvider)) {
      AsyncData(:final value) when value.suggestions.isNotEmpty =>
        ListView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          itemCount: value.suggestions.length,
          itemBuilder: (context, index) {
            final tag = value.suggestions[index];

            return _SuggestionItem(
              tagWithColor: tag,
              controller: widget.controller,
              onTap: () {
                widget.onTap(tag);
              },
            );
          },
        ),
      _ => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        child: Text(
          context.t.generic.no_content,
          style: TextStyle(
            color: colorScheme.hintColor,
          ),
        ),
      ),
    };
  }
}

class _SuggestionItem extends ConsumerWidget {
  const _SuggestionItem({
    required this.tagWithColor,
    required this.controller,
    required this.onTap,
  });

  final TagWithColor tagWithColor;
  final VoidCallback onTap;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tag = tagWithColor.tag;
    final color = tagWithColor.color;
    final count = tagWithColor.count;

    return Material(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
      ),
      color: Colors.transparent,
      child: InkWell(
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        onTap: onTap,
        child: IgnorePointer(
          child: Container(
            constraints: const BoxConstraints(
              minHeight: 36,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: 4,
            ),
            margin: EdgeInsets.symmetric(
              horizontal: 4,
              vertical: kPreferredLayout.isMobile ? 4 : 0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: controller,
                    builder: (_, value, _) {
                      final lastTag = lastTagOf(value.text);

                      return AppHtml(
                        style: {
                          'p': Style(
                            fontSize: FontSize.medium,
                            color: color,
                            margin: Margins.zero,
                          ),
                          'b': Style(
                            fontWeight: FontWeight.w900,
                          ),
                        },
                        data: lastTag.isEmpty
                            ? '<p>$tag</p>'
                            : '<p>${tag.replaceAll(lastTag, '<b>$lastTag</b>')}</p>',
                      );
                    },
                  ),
                ),
                Text(
                  count.toString(),
                  style: TextStyle(
                    color: Kurumi.themeOf(context).colorScheme.hintColor,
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
