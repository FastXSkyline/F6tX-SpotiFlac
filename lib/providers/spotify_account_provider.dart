import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:spotiflac/models/track.dart';
import 'package:spotiflac/services/platform_bridge.dart';
import 'package:spotiflac/services/spotify_export_import_service.dart';

const spotifyListsExtensionId = 'spoiti-lists';
const spotifyAccountSessionKey = 'spotify_account_sp_dc_v1';
const _spotifySessionStorage = FlutterSecureStorage();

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

class SpotifyLiveAccount {
  const SpotifyLiveAccount({
    required this.id,
    required this.displayName,
    required this.imageUrl,
    required this.spotifyUrl,
    required this.product,
  });

  final String id;
  final String displayName;
  final String imageUrl;
  final String spotifyUrl;
  final String product;

  factory SpotifyLiveAccount.fromJson(Map<String, dynamic> json) {
    return SpotifyLiveAccount(
      id: json['id']?.toString() ?? '',
      displayName: json['display_name']?.toString() ?? 'Spotify account',
      imageUrl: json['image_url']?.toString() ?? '',
      spotifyUrl: json['spotify_url']?.toString() ?? '',
      product: json['product']?.toString() ?? '',
    );
  }
}

class SpotifyLivePlaylist {
  const SpotifyLivePlaylist({
    required this.id,
    required this.name,
    required this.imageUrl,
    required this.owner,
    required this.trackCount,
  });

  final String id;
  final String name;
  final String imageUrl;
  final String owner;
  final int trackCount;

  factory SpotifyLivePlaylist.fromJson(Map<String, dynamic> json) {
    return SpotifyLivePlaylist(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Playlist',
      imageUrl: json['image_url']?.toString() ?? '',
      owner: json['owner']?.toString() ?? '',
      trackCount: (json['track_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class SpotifyLiveLikedSongs {
  const SpotifyLiveLikedSongs({required this.tracks, required this.total});

  final List<Track> tracks;
  final int total;
}

void _requireSpotifySuccess(Map<String, dynamic> response, String operation) {
  if (response['success'] == true) return;
  final error = response['error']?.toString().trim();
  throw StateError(
    error == null || error.isEmpty ? 'Spotify $operation failed.' : error,
  );
}

Map<String, dynamic> _spotifyData(Map<String, dynamic> response) {
  final data = response['data'];
  if (data is Map<Object?, Object?>) return Map<String, dynamic>.from(data);
  throw const FormatException('Spotify returned an invalid account response.');
}

List<Track> _tracksFromPage(Map<String, dynamic> data) {
  final items = data['items'];
  if (items is! List) return const [];
  return items
      .whereType<Map<Object?, Object?>>()
      .map(
        (item) => Track.fromBackendMap(
          Map<String, dynamic>.from(item),
          source: 'spotify-account',
        ),
      )
      .toList(growable: false);
}

Future<List<Track>> _fetchAllSpotifyTrackPages({
  required Future<Map<String, dynamic>> Function(int offset) fetchPage,
}) async {
  const pageSize = 100;
  var offset = 0;
  final tracks = <Track>[];
  while (true) {
    final response = await fetchPage(offset);
    _requireSpotifySuccess(response, 'library request');
    final data = _spotifyData(response);
    tracks.addAll(_tracksFromPage(data));
    if (data['has_more'] != true) break;
    final nextOffset =
        (data['next_offset'] as num?)?.toInt() ?? offset + pageSize;
    if (nextOffset <= offset) break;
    offset = nextOffset;
  }
  return tracks;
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

final spotifyLiveAccountProvider =
    FutureProvider.autoDispose<SpotifyLiveAccount?>((ref) async {
      final spDc = await _spotifySessionStorage.read(
        key: spotifyAccountSessionKey,
      );
      if (spDc == null || spDc.trim().isEmpty) return null;

      final response = await PlatformBridge.spotifyAccountRestore(spDc);
      _requireSpotifySuccess(response, 'account restore');
      return SpotifyLiveAccount.fromJson(_spotifyData(response));
    });

final spotifyLivePlaylistsProvider =
    FutureProvider.autoDispose<List<SpotifyLivePlaylist>>((ref) async {
      final account = await ref.watch(spotifyLiveAccountProvider.future);
      if (account == null) return const [];

      const pageSize = 50;
      var offset = 0;
      final playlists = <SpotifyLivePlaylist>[];
      while (true) {
        final response = await PlatformBridge.spotifyAccountPlaylists(
          limit: pageSize,
          offset: offset,
        );
        _requireSpotifySuccess(response, 'playlist request');
        final data = _spotifyData(response);
        final items = data['items'];
        if (items is List) {
          playlists.addAll(
            items
                .whereType<Map>()
                .map(
                  (item) => SpotifyLivePlaylist.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .where((playlist) => playlist.id.isNotEmpty),
          );
        }
        if (data['has_more'] != true) break;
        final nextOffset =
            (data['next_offset'] as num?)?.toInt() ?? offset + pageSize;
        if (nextOffset <= offset) break;
        offset = nextOffset;
      }
      return playlists;
    });

final spotifyLiveLikedSongsProvider =
    FutureProvider.autoDispose<SpotifyLiveLikedSongs?>((ref) async {
      final account = await ref.watch(spotifyLiveAccountProvider.future);
      if (account == null) return null;

      const pageSize = 50;
      final response = await PlatformBridge.spotifyAccountLikedTracks(
        limit: pageSize,
        offset: 0,
      );
      _requireSpotifySuccess(response, 'liked songs request');
      final data = _spotifyData(response);
      return SpotifyLiveLikedSongs(
        tracks: _tracksFromPage(data),
        total: (data['total'] as num?)?.toInt() ?? 0,
      );
    });

Future<List<Track>> fetchAllSpotifyLiveLikedTracks() {
  return _fetchAllSpotifyTrackPages(
    fetchPage: (offset) =>
        PlatformBridge.spotifyAccountLikedTracks(limit: 50, offset: offset),
  );
}

Future<List<Track>> fetchSpotifyLivePlaylistTracks(String playlistId) {
  return _fetchAllSpotifyTrackPages(
    fetchPage: (offset) => PlatformBridge.spotifyAccountPlaylistTracks(
      id: playlistId,
      limit: 100,
      offset: offset,
    ),
  );
}
