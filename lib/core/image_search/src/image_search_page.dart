// Dart imports:
import 'dart:async';
import 'dart:io';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/picker.dart';
import '../../../foundation/url_launcher.dart';
import '../../configs/manage/providers.dart';
import '../../multi_search/widgets.dart';
import '../../multi_search/types.dart';
import '../../posts/listing/types.dart';
import '../../posts/listing/widgets.dart';
import 'image_query.dart';
import 'image_search_session.dart';
import 'link_dialog.dart';
import 'linked_media.dart';
import 'saucenao_key_dialog.dart';

class ImageSearchPage extends ConsumerStatefulWidget {
  const ImageSearchPage({super.key, this.source});

  final ImageSource? source;

  @override
  ConsumerState<ImageSearchPage> createState() => _ImageSearchPageState();
}

class _ImageSearchPageState extends ConsumerState<ImageSearchPage> {
  late var _source = widget.source;

  /// Kept to go back to the other pictures behind the same link.
  late var _link = switch (widget.source) {
    final LinkImageSource link => link,
    _ => null,
  };

  Future<void> _pick() => pickSingleFilePathToastOnError(
    context: context,
    picker: ref.read(appFilePickerProvider),
    onPick: (path) {
      if (!mounted) return;
      setState(() {
        _source = FileImageSource(path);
        _link = null;
      });
    },
  );

  Future<void> _pasteLink() async {
    final link = await showImageLinkDialog(context);
    if (link == null || !mounted) return;

    setState(() => _source = _link = LinkImageSource(link));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.image_search;
    final link = _link;
    // A link with a single picture needs no choice.
    final media = link != null
        ? ref.watch(linkedMediaProvider(link))
        : const AsyncData(<RemoteImageSource>[]);
    final source = switch ((_source, media.valueOrNull)) {
      (LinkImageSource(), [final single]) => single,
      (final source, _) => source,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(t.title),
        actions: [
          if (source is! LinkImageSource &&
              (media.valueOrNull?.length ?? 0) > 1)
            IconButton(
              tooltip: t.other_pictures,
              onPressed: () => setState(() => _source = link),
              icon: const KurumiIcon(KurumiIcons.multiImageFa),
            ),
          if (link != null) _UploadButton(link: link.link),
          IconButton(
            tooltip: t.paste_link,
            onPressed: () => unawaited(_pasteLink()),
            icon: const KurumiIcon(KurumiIcons.link),
          ),
          IconButton(
            tooltip: t.pick,
            onPressed: () => unawaited(_pick()),
            icon: const KurumiIcon(KurumiIcons.image),
          ),
          IconButton(
            tooltip: t.key_title,
            onPressed: () => unawaited(showSauceNaoKeyDialog(context)),
            icon: const KurumiIcon(KurumiIcons.settings),
          ),
        ],
      ),
      body: source == null
          ? _Message(
              text: t.intro,
              action: t.pick,
              onPressed: () => unawaited(_pick()),
              secondAction: t.paste_link,
              onSecondPressed: () => unawaited(_pasteLink()),
            )
          : source is LinkImageSource
          ? media.when(
              data: (media) => _Pictures(
                media: media,
                onSelected: (picked) => setState(() => _source = picked),
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _Message(
                text: error is NoLinkedMediaException
                    ? t.no_linked_media
                    : t.link_failed,
                action: context.t.generic.action.retry,
                onPressed: () => ref.invalidate(linkedMediaProvider(source)),
              ),
            )
          : ref
                .watch(imageSearchSessionProvider(source))
                .when(
                  skipLoadingOnReload: false,
                  data: (session) =>
                      _Results(key: ObjectKey(session), session: session),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => _Message(
                    text: switch (error) {
                      NotAnImageException() => t.not_an_image,
                      FileSystemException() => t.unreadable,
                      _ => t.not_loaded,
                    },
                    action: t.pick,
                    onPressed: () => unawaited(_pick()),
                  ),
                ),
    );
  }
}

/// Lets the user pick one of the pictures behind a link.
class _Pictures extends StatelessWidget {
  const _Pictures({required this.media, required this.onSelected});

  final List<RemoteImageSource> media;
  final ValueChanged<RemoteImageSource> onSelected;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(context.t.image_search.choose_picture),
      ),
      Expanded(
        child: GridView.extent(
          maxCrossAxisExtent: 240,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (final (i, picture) in media.indexed)
              Material(
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(8),
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: InkWell(
                  onTap: () => onSelected(picture),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(child: Text('${i + 1}')),
                      if (picture.thumbnailUrl case final url?)
                        Ink.image(
                          image: NetworkImage(url),
                          fit: BoxFit.cover,
                          onImageError: (_, _) {},
                        ),
                      if (picture.isVideo)
                        const Center(
                          child: KurumiIcon(KurumiIcons.video, size: 40),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// Uploads a shared link to Danbooru, in the browser.
class _UploadButton extends ConsumerWidget {
  const _UploadButton({required this.link});

  final Uri link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasDanbooru = ref
        .watch(booruConfigProvider)
        .any((e) => Uri.tryParse(e.url)?.host == 'danbooru.donmai.us');
    if (!hasDanbooru) return const SizedBox.shrink();

    return IconButton(
      tooltip: context.t.image_search.upload,
      icon: const KurumiIcon(KurumiIcons.upload),
      onPressed: () => unawaited(
        launchExternalUrlString(
          Uri.https('danbooru.donmai.us', '/uploads/new', {
            'url': link.toString(),
          }).toString(),
          launcher: ref.read(externalUrlLauncherProvider),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    required this.action,
    required this.onPressed,
    this.secondAction,
    this.onSecondPressed,
  });

  final String text;
  final String action;
  final VoidCallback onPressed;
  final String? secondAction;
  final VoidCallback? onSecondPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(text, textAlign: TextAlign.center),
          FilledButton(onPressed: onPressed, child: Text(action)),
          if (secondAction case final action?)
            OutlinedButton(onPressed: onSecondPressed, child: Text(action)),
        ],
      ),
    ),
  );
}

class _Results extends StatelessWidget {
  const _Results({required this.session, super.key});

  final ImageSearchSession session;

  @override
  Widget build(BuildContext context) => PostScope<MultiSearchPost>(
    pageMode: PageMode.infinite,
    fetcher: session.fetch,
    // The user is looking for this image, so nothing is held back.
    hiddenPostIdsFetcher: () => const [],
    blacklistedTagsFetcher: () async => const {},
    bookmarkedUrlsResolver: (_) => const {},
    builder: (context, controller) => PostGrid<MultiSearchPost>(
      controller: controller,
      multiSelectActions: MultiSearchSelectionActions(controller: controller),
      header: _Header(session: session),
      itemBuilder: (context, index, scrollController, _) => Stack(
        fit: StackFit.passthrough,
        children: [
          MultiSearchGridItem(
            index: index,
            controller: controller,
            scrollController: scrollController,
          ),
          Positioned(
            left: 4,
            bottom: 4,
            child: IgnorePointer(
              child: _SimilarityBadge(
                similarity: session.similarityOf(controller.posts[index]),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SimilarityBadge extends StatelessWidget {
  const _SimilarityBadge({required this.similarity});

  final double? similarity;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.extendedColorScheme.surfaceContainerOverlayDim,
      borderRadius: const BorderRadius.all(Radius.circular(6)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        switch (similarity) {
          null => context.t.image_search.exact,
          final value => '${value.round()}%',
        },
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: context.extendedColorScheme.onSurfaceContainerOverlayDim,
        ),
      ),
    ),
  );
}

class _Header extends ConsumerWidget {
  const _Header({required this.session});

  final ImageSearchSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.image_search;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: switch (session.query.images) {
                  [final image, ...] => Image.memory(
                    image,
                    width: 96,
                    height: 96,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const SizedBox(width: 96, height: 96),
                  ),
                  [] => const SizedBox(
                    width: 96,
                    height: 96,
                    child: KurumiIcon(KurumiIcons.video, size: 40),
                  ),
                },
              ),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: session.reports,
                  builder: (context, reports, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      for (final MapEntry(key: name, value: report)
                          in reports.entries)
                        Text(
                          '$name: ${_describe(context, name, report)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      if (reports[kSauceNaoName]?.status
                          case ImageSearchStatus.notSetUp ||
                              ImageSearchStatus.refused)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () =>
                              unawaited(showSauceNaoKeyDialog(context)),
                          child: Text(t.add_key),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          ValueListenableBuilder(
            valueListenable: session.links,
            builder: (context, links, _) => links.isEmpty
                ? const SizedBox.shrink()
                : ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(t.other_sources(n: links.length)),
                    children: [
                      for (final link in links)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            [
                              ?link.title,
                              ?link.author,
                            ].join(' · ').ifEmpty(link.url),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${link.similarity.round()}% · '
                            '${Uri.tryParse(link.url)?.host ?? link.url}',
                          ),
                          onTap: () => unawaited(
                            launchExternalUrlString(
                              link.url,
                              launcher: ref.read(externalUrlLauncherProvider),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  String _describe(
    BuildContext context,
    String name,
    ImageSearchReport report,
  ) {
    final t = context.t.image_search;
    final isSauceNao = name == kSauceNaoName;

    return switch (report.status) {
      ImageSearchStatus.searching => t.searching,
      ImageSearchStatus.done => t.found(n: report.count),
      ImageSearchStatus.notSetUp => isSauceNao ? t.needs_key : t.needs_login,
      ImageSearchStatus.refused => isSauceNao ? t.wrong_key : t.wrong_login,
      ImageSearchStatus.limitReached => t.limit_reached,
      ImageSearchStatus.unreadable => t.no_frames,
      ImageSearchStatus.failed => t.failed,
    };
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
