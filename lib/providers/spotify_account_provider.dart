import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotiflac/providers/extension_provider.dart';
import 'package:spotiflac/services/platform_bridge.dart';

const spotifyListsExtensionId = 'spoiti-lists';

class SpotifyAccount {
  const SpotifyAccount({
    required this.id,
    required this.displayName,
    required this.imageUrl,
    required this.spotifyUrl,
  });

  final String id;
  final String displayName;
  final String imageUrl;
  final String spotifyUrl;

  factory SpotifyAccount.fromJson(Map<String, dynamic> json) {
    final rawProfile = json['profile'];
    final profile = rawProfile is Map
        ? Map<String, dynamic>.from(rawProfile)
        : json;
    return SpotifyAccount(
      id: (profile['account_id'] ?? profile['id'] ?? '').toString(),
      displayName:
          (profile['display_name'] ??
                  profile['name'] ??
                  profile['id'] ??
                  'Spotify account')
              .toString(),
      imageUrl: (profile['image_url'] ?? profile['avatar_url'] ?? '')
          .toString(),
      spotifyUrl: (profile['spotify_url'] ?? profile['url'] ?? '').toString(),
    );
  }
}

final spotifyAccountProvider = FutureProvider.autoDispose<SpotifyAccount?>((
  ref,
) async {
  final readiness = ref.watch(
    extensionProvider.select(
      (state) => (initialized: state.isInitialized, error: state.error),
    ),
  );
  if (!readiness.initialized) {
    if (readiness.error != null) throw StateError(readiness.error!);
    await ref.read(extensionProvider.notifier).ensureInitialized();
  }

  final extension = ref
      .read(extensionProvider)
      .extensions
      .where((item) => item.id == spotifyListsExtensionId && item.enabled)
      .firstOrNull;
  if (extension == null) return null;

  final result = await PlatformBridge.invokeExtensionAction(
    spotifyListsExtensionId,
    'getSpotifyProfile',
  );
  final nested = result['result'];
  final payload = nested is Map ? Map<String, dynamic>.from(nested) : result;
  if (payload['success'] != true) {
    final error = (payload['error'] ?? 'Spotify is not connected.').toString();
    final normalized = error.toLowerCase();
    if (normalized.contains('not signed in') ||
        normalized.contains('not connected') ||
        normalized.contains('connect to spotify')) {
      return null;
    }
    throw StateError(error);
  }
  return SpotifyAccount.fromJson(payload);
});
