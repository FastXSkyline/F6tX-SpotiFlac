import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotiflac/providers/spotify_account_provider.dart';
import 'package:spotiflac/widgets/cached_cover_image.dart';

class SpotifyProfileAvatar extends ConsumerWidget {
  const SpotifyProfileAvatar({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(spotifyAccountProvider).value;
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.primaryContainer,
      child: Center(
        child: account?.displayName.isNotEmpty == true
            ? Text(
                account!.displayName.characters.first.toUpperCase(),
                style: TextStyle(
                  color: scheme.onPrimaryContainer,
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w700,
                ),
              )
            : Icon(
                Icons.person_outline,
                color: scheme.onPrimaryContainer,
                size: size * 0.56,
              ),
      ),
    );
    final imageUrl = account?.imageUrl.trim() ?? '';
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: imageUrl.isEmpty
            ? fallback
            : CachedCoverImage(
                imageUrl: imageUrl,
                width: size,
                height: size,
                errorWidget: (_, _, _) => fallback,
                placeholder: (_, _) => fallback,
              ),
      ),
    );
  }
}
