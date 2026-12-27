// Dart imports:
import 'dart:async';
import 'dart:math';

// Package imports:
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

/// A setting to point out on its page. Each one is only shown once.
class SettingHighlight {
  const SettingHighlight({required this.destinationId, required this.title});

  final String destinationId;

  /// The text the setting shows.
  final String title;
}

class SettingHighlightScope extends InheritedWidget {
  const SettingHighlightScope({
    required this.highlight,
    required super.child,
    super.key,
  });

  final SettingHighlight? highlight;

  static SettingHighlight? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SettingHighlightScope>()
      ?.highlight;

  @override
  bool updateShouldNotify(SettingHighlightScope oldWidget) =>
      !identical(highlight, oldWidget.highlight);
}

/// Scrolls the list from [builder] to the highlighted setting and flashes it.
class SettingHighlighter extends StatefulWidget {
  const SettingHighlighter({required this.builder, super.key});

  final Widget Function(ScrollController controller) builder;

  @override
  State<SettingHighlighter> createState() => _SettingHighlighterState();
}

class _SettingHighlighterState extends State<SettingHighlighter> {
  final _controller = ScrollController();
  final _listKey = GlobalKey();
  SettingHighlight? _highlight;
  Rect? _rect;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final highlight = SettingHighlightScope.of(context);
    if (identical(highlight, _highlight)) return;

    _highlight = highlight;
    _rect = null;
    if (highlight != null) unawaited(_reveal(highlight));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _reveal(SettingHighlight highlight) async {
    bool isCurrent() => mounted && identical(highlight, _highlight);

    // Settings further down aren't built until they are scrolled to.
    while (true) {
      await WidgetsBinding.instance.endOfFrame;
      if (!isCurrent() || !_controller.hasClients) return;

      if (_find(highlight.title) case final setting?) {
        await Scrollable.ensureVisible(setting, alignment: 0.3);
        await WidgetsBinding.instance.endOfFrame;
        if (!isCurrent() || !setting.mounted) return;
        setState(() => _rect = _rowOf(setting));
        return;
      }

      final position = _controller.position;
      if (position.pixels >= position.maxScrollExtent) {
        // Not every setting is there on every device.
        position.jumpTo(0);
        return;
      }
      position.jumpTo(
        min(
          position.pixels + position.viewportDimension * 0.8,
          position.maxScrollExtent,
        ),
      );
    }
  }

  Element? _find(String title) {
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget case Text(:final data) when data == title) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    (_listKey.currentContext as Element?)?.visitChildren(visit);
    return found;
  }

  /// The whole row that [setting] is the title of.
  Rect? _rowOf(Element setting) {
    final list = _listKey.currentContext?.findRenderObject();
    if (list is! RenderBox) return null;

    Rect? rectOf(Element element) => switch (element.renderObject) {
      final RenderBox box when box.hasSize =>
        box.localToGlobal(Offset.zero, ancestor: list) & box.size,
      _ => null,
    };

    var rect = rectOf(setting);
    setting.visitAncestorElements((element) {
      final next = rectOf(element);
      if (next == null || next.height > 160) return false;
      rect = next;
      return next.width < list.size.width * 0.85;
    });

    return rect;
  }

  @override
  Widget build(BuildContext context) => Stack(
    key: _listKey,
    fit: StackFit.passthrough,
    children: [
      widget.builder(_controller),
      if (_rect case final rect?)
        Positioned.fromRect(
          rect: rect,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(_highlight),
              tween: Tween(begin: 1, end: 0),
              duration: const Duration(seconds: 2),
              curve: Curves.easeIn,
              onEnd: () => setState(() => _rect = null),
              builder: (context, value, _) => DecoratedBox(
                decoration: BoxDecoration(
                  color: Kurumi.themeOf(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.25 * value),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
