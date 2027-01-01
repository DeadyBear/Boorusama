// Dart imports:
import 'dart:async';
import 'dart:collection';
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../images/booru_image.dart';
import '../../developer_options/providers.dart';
import 'title_matcher.dart';

const _kStoreKey = 'character_pictures';
const _kMaxSaved = 1000;
const _kMaxRequests = 2;

/// Characters that are only scrolled past aren't asked for.
const _kDelay = Duration(milliseconds: 300);

/// Addresses of pictures by tag. Saved, so each is only asked for once. Empty
/// if there is no picture, which isn't saved as there may be one later.
final characterPicturesProvider =
    NotifierProvider<CharacterPicturesNotifier, Map<String, String>>(
      CharacterPicturesNotifier.new,
    );

class CharacterPicturesNotifier extends Notifier<Map<String, String>> {
  final _waiting = Queue<String>();
  final _asked = <String>{};
  var _running = 0;
  var _disposed = false;

  @override
  Map<String, String> build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    final saved = ref.watch(miscDataStoreProvider).get(_kStoreKey);
    try {
      return switch (saved == null ? null : jsonDecode(saved)) {
        final Map json => {
          for (final MapEntry(:key, :value) in json.entries)
            if (key is String && value is String) key: value,
        },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  void load(String tag) {
    if (state.containsKey(tag) || !_asked.add(tag)) return;

    // Those on screen now come before those that were.
    _waiting.addFirst(tag);
    unawaited(_next());
  }

  Future<void> _next() async {
    final lookup = ref.read(characterPictureLookupProvider);
    if (lookup == null || _running >= _kMaxRequests || _waiting.isEmpty) return;

    final tag = _waiting.removeFirst();
    _running++;
    try {
      final url = await lookup.find(tag);
      if (!_disposed) await _save(tag, url ?? '');
    } catch (_) {
      // May work when it's shown again.
      _asked.remove(tag);
    } finally {
      _running--;
    }
    if (!_disposed) unawaited(_next());
  }

  Future<void> _save(String tag, String url) {
    state = {...state, tag: url};
    final found = state.entries.where((e) => e.value.isNotEmpty).toList();

    return ref
        .read(miscDataStoreProvider)
        .put(
          _kStoreKey,
          jsonEncode(
            Map.fromEntries(
              found.skip((found.length - _kMaxSaved).clamp(0, found.length)),
            ),
          ),
        );
  }
}

/// A small picture of a character, which is looked for when it's first shown.
class CharacterPicture extends ConsumerStatefulWidget {
  const CharacterPicture({required this.tag, required this.size, super.key});

  final String tag;
  final double size;

  @override
  ConsumerState<CharacterPicture> createState() => _CharacterPictureState();
}

class _CharacterPictureState extends ConsumerState<CharacterPicture> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (ref.read(characterPicturesProvider).containsKey(widget.tag) ||
        !ref.read(automaticMediaLoadingEnabledProvider)) {
      return;
    }
    _timer = Timer(
      _kDelay,
      () => ref.read(characterPicturesProvider.notifier).load(widget.tag),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = ref.watch(
      characterPicturesProvider.select((e) => e[widget.tag] ?? ''),
    );
    final auth = ref.watch(characterPictureLookupProvider)?.auth;

    return SizedBox.square(
      dimension: widget.size,
      child: url.isEmpty || auth == null
          ? KurumiIcon(KurumiIcons.person, size: widget.size * 0.6)
          : BooruImage(
              config: auth,
              imageUrl: url,
              borderRadius: BorderRadius.circular(widget.size / 4),
              fit: BoxFit.cover,
            ),
    );
  }
}
