// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../images/booru_image.dart';
import 'picture_finder.dart';
import 'tag_picture.dart';

/// Pages without anything to show that are skipped in one go.
const _kMaxEmptyPages = 3;

/// Lets the user choose the picture of a tag from the posts that are found.
Future<void> showPicturePicker(BuildContext context, String tag) =>
    Kurumi.showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PicturePicker(tag: tag),
    );

class PicturePicker extends ConsumerStatefulWidget {
  const PicturePicker({required this.tag, super.key});

  final String tag;

  @override
  ConsumerState<PicturePicker> createState() => _PicturePickerState();
}

class _PicturePickerState extends ConsumerState<PicturePicker> {
  final _pictures = <SitePicture>[];
  BooruConfig? _site;
  var _page = 1;
  var _isLoading = false;
  var _isLast = false;
  var _hasFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _hasFailed = false;
    });

    try {
      final before = _pictures.length;
      for (
        var i = 0;
        i < _kMaxEmptyPages && !_isLast && _pictures.length == before;
        i++
      ) {
        final found = await ref.read(pictureChoicesProvider)(
          widget.tag,
          page: _page,
          site: _site,
        );
        if (!mounted) return;

        _page++;
        _site = found.site;
        _isLast = found.isLast;
        // Posts move to the next page when there are new ones.
        final known = {for (final picture in _pictures) picture.postId};
        _pictures.addAll(found.pictures.where((e) => known.add(e.postId)));
      }
    } catch (_) {
      _hasFailed = true;
    }
    if (mounted) setState(() => _isLoading = false);
  }

  void _choose(SitePicture picture) {
    unawaited(
      ref.read(tagPicturesProvider.notifier).choose(widget.tag, picture),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.pictures;
    final theme = Theme.of(context);
    final auth = _site?.auth;

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Material(
          type: MaterialType.transparency,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        t.choose_title(name: widget.tag.replaceAll('_', ' ')),
                        style: theme.textTheme.titleLarge,
                      ),
                      Text(t.choose_description),
                    ],
                  ),
                ),
              ),
              if (auth != null)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 140,
                          childAspectRatio: 0.75,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                    itemCount: _pictures.length,
                    itemBuilder: (context, index) => Stack(
                      fit: StackFit.expand,
                      children: [
                        BooruImage(
                          key: ValueKey(_pictures[index].postId),
                          config: auth,
                          imageUrl: _pictures[index].url,
                          aspectRatio: null,
                          borderRadius: BorderRadius.circular(8),
                          fit: BoxFit.cover,
                          forceFill: true,
                        ),
                        Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _choose(_pictures[index]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.all(24),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: switch ((_isLoading, _hasFailed, _isLast)) {
                      (true, _, _) => const CircularProgressIndicator(),
                      (_, true, _) => Column(
                        spacing: 12,
                        children: [
                          Text(t.choose_failed, textAlign: TextAlign.center),
                          FilledButton(
                            onPressed: _load,
                            child: Text(context.t.generic.action.retry),
                          ),
                        ],
                      ),
                      (_, _, false) => OutlinedButton(
                        onPressed: _load,
                        child: Text(t.choose_more),
                      ),
                      _ =>
                        _pictures.isEmpty
                            ? Text(t.choose_none, textAlign: TextAlign.center)
                            : const SizedBox.shrink(),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
