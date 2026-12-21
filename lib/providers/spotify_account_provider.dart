import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotiflac/services/spotify_export_import_service.dart';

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
}

final spotifyExportLibraryProvider =
    FutureProvider.autoDispose<SpotifyExportLibrary?>((ref) {
      return SpotifyExportImportService.loadImportedLibrary();
    });

final spotifyAccountProvider = FutureProvider.autoDispose<SpotifyAccount?>((
  ref,
) async {
  final library = await ref.watch(spotifyExportLibraryProvider.future);
  if (library == null) return null;

  final username = library.username?.trim() ?? '';
  return SpotifyAccount(
    id: username,
    displayName: username.isEmpty ? 'Spotify library' : username,
    imageUrl: '',
    spotifyUrl: '',
  );
});
