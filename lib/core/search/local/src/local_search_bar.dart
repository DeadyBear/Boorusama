// Dart imports:
import 'dart:math';

// Package imports:
import 'package:anchor_ui/anchor_ui.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/platform.dart';
import '../../search/widgets.dart';

/// A search bar for things that are on the device already.
class LocalSearchBar extends StatefulWidget {
  const LocalSearchBar({
    required this.controller,
    required this.onSearch,
    required this.suggestionsBuilder,
    this.hintText,
    super.key,
  });

  final TextEditingController controller;
  final VoidCallback onSearch;

  /// Shown below the bar while it has focus. Call `close` to hide it.
  final Widget Function(BuildContext context, VoidCallback close)
  suggestionsBuilder;
  final String? hintText;

  @override
  State<LocalSearchBar> createState() => _LocalSearchBarState();
}

class _LocalSearchBarState extends State<LocalSearchBar> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Flexible(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          constraints: const BoxConstraints(maxWidth: 600),
          child: AnchorPopover(
            triggerMode: AnchorTriggerMode.focus(focusNode: _focusNode),
            spacing: 4,
            arrowShape: const NoArrow(),
            backdropBuilder: (context) => isMobilePlatform()
                ? Container(color: Colors.black54)
                : const SizedBox.shrink(),
            placement: Placement.bottom,
            overlayBuilder: (context) => Container(
              constraints: BoxConstraints(
                maxWidth:
                    AnchorData.of(context).geometry.childBounds?.width ??
                    double.infinity,
                maxHeight: min(300, MediaQuery.heightOf(context) * 0.4),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Kurumi.themeOf(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: widget.suggestionsBuilder(context, _focusNode.unfocus),
              ),
            ),
            child: ValueListenableBuilder(
              valueListenable: widget.controller,
              builder: (context, value, _) => BooruSearchBar(
                focus: _focusNode,
                controller: widget.controller,
                hintText: widget.hintText,
                leading: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: KurumiIcon(KurumiIcons.search),
                ),
                trailing: value.text.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InkWell(
                          customBorder: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const KurumiIcon(KurumiIcons.clear),
                          onTap: () {
                            widget.controller.clear();
                            widget.onSearch();
                          },
                        ),
                      )
                    : const SizedBox.shrink(),
                onSubmitted: (_) => widget.onSearch(),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
