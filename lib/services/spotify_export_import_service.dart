import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:spotiflac/models/track.dart';

class SpotifyExportPlaylist {
  const SpotifyExportPlaylist({
    required this.id,
    required this.name,
    required this.tracks,
    this.description,
    this.lastModifiedDate,
  });

  final String id;
  final String name;
  final String? description;
  final String? lastModifiedDate;
  final List<Track> tracks;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'last_modified_date': lastModifiedDate,
    'tracks': tracks.map((track) => track.toJson()).toList(growable: false),
  };

  factory SpotifyExportPlaylist.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    return SpotifyExportPlaylist(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Untitled playlist',
      description: json['description']?.toString(),
      lastModifiedDate: json['last_modified_date']?.toString(),
      tracks: rawTracks is List
          ? rawTracks
                .whereType<Map<Object?, Object?>>()
                .map((row) => Track.fromJson(Map<String, dynamic>.from(row)))
                .toList(growable: false)
          : const [],
    );
  }
}

class SpotifyExportCollectionItem {
  const SpotifyExportCollectionItem({
    required this.id,
    required this.name,
    required this.category,
    this.creator = '',
    this.uri = '',
  });

  final String id;
  final String name;
  final String category;
  final String creator;
  final String uri;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'creator': creator,
    'uri': uri,
  };

  factory SpotifyExportCollectionItem.fromJson(Map<String, dynamic> json) {
    return SpotifyExportCollectionItem(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
      creator: json['creator']?.toString() ?? '',
      uri: json['uri']?.toString() ?? '',
    );
  }
}

class SpotifyExportLibrary {
  const SpotifyExportLibrary({
    required this.importedAt,
    required this.playlists,
    required this.savedTracks,
    required this.recentTracks,
    this.username,
    this.savedAlbums = const [],
    this.followedArtists = const [],
    this.savedEpisodes = const [],
    this.followedShows = const [],
    this.audiobooks = const [],
    this.savedAlbumCount = 0,
    this.followedArtistCount = 0,
    this.savedEpisodeCount = 0,
    this.followedShowCount = 0,
    this.audiobookCount = 0,
  });

  final DateTime importedAt;
  final String? username;
  final List<SpotifyExportPlaylist> playlists;
  final List<Track> savedTracks;
  final List<Track> recentTracks;
  final List<SpotifyExportCollectionItem> savedAlbums;
  final List<SpotifyExportCollectionItem> followedArtists;
  final List<SpotifyExportCollectionItem> savedEpisodes;
  final List<SpotifyExportCollectionItem> followedShows;
  final List<SpotifyExportCollectionItem> audiobooks;

  // Legacy totals keep snapshots written by importer v1 readable.
  final int savedAlbumCount;
  final int followedArtistCount;
  final int savedEpisodeCount;
  final int followedShowCount;
  final int audiobookCount;

  int get playlistTrackCount => playlists.fold<int>(
    0,
    (total, playlist) => total + playlist.tracks.length,
  );

  Map<String, dynamic> toJson() => {
    'schema_version': 2,
    'imported_at': importedAt.toIso8601String(),
    'username': username,
    'playlists': playlists.map((playlist) => playlist.toJson()).toList(),
    'saved_tracks': savedTracks.map((track) => track.toJson()).toList(),
    'recent_tracks': recentTracks.map((track) => track.toJson()).toList(),
    'saved_albums': savedAlbums.map((item) => item.toJson()).toList(),
    'followed_artists': followedArtists.map((item) => item.toJson()).toList(),
    'saved_episodes': savedEpisodes.map((item) => item.toJson()).toList(),
    'followed_shows': followedShows.map((item) => item.toJson()).toList(),
    'audiobooks': audiobooks.map((item) => item.toJson()).toList(),
    'saved_album_count': savedAlbums.isNotEmpty
        ? savedAlbums.length
        : savedAlbumCount,
    'followed_artist_count': followedArtists.isNotEmpty
        ? followedArtists.length
        : followedArtistCount,
    'saved_episode_count': savedEpisodes.isNotEmpty
        ? savedEpisodes.length
        : savedEpisodeCount,
    'followed_show_count': followedShows.isNotEmpty
        ? followedShows.length
        : followedShowCount,
    'audiobook_count': audiobooks.isNotEmpty
        ? audiobooks.length
        : audiobookCount,
  };

  factory SpotifyExportLibrary.fromJson(Map<String, dynamic> json) {
    List<Track> readTracks(String key) {
      final raw = json[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map((row) => Track.fromJson(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    }

    List<SpotifyExportCollectionItem> readItems(String key) {
      final raw = json[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(
            (row) => SpotifyExportCollectionItem.fromJson(
              Map<String, dynamic>.from(row),
            ),
          )
          .where((item) => item.name.isNotEmpty)
          .toList(growable: false);
    }

    final rawPlaylists = json['playlists'];
    final savedAlbums = readItems('saved_albums');
    final followedArtists = readItems('followed_artists');
    final savedEpisodes = readItems('saved_episodes');
    final followedShows = readItems('followed_shows');
    final audiobooks = readItems('audiobooks');

    return SpotifyExportLibrary(
      importedAt:
          DateTime.tryParse(json['imported_at']?.toString() ?? '') ??
          DateTime.now(),
      username: json['username']?.toString(),
      playlists: rawPlaylists is List
          ? rawPlaylists
                .whereType<Map<Object?, Object?>>()
                .map(
                  (row) => SpotifyExportPlaylist.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
                )
                .toList(growable: false)
          : const [],
      savedTracks: readTracks('saved_tracks'),
      recentTracks: readTracks('recent_tracks'),
      savedAlbums: savedAlbums,
      followedArtists: followedArtists,
      savedEpisodes: savedEpisodes,
      followedShows: followedShows,
      audiobooks: audiobooks,
      savedAlbumCount: _intValue(
        json['saved_album_count'],
        fallback: savedAlbums.length,
      ),
      followedArtistCount: _intValue(
        json['followed_artist_count'],
        fallback: followedArtists.length,
      ),
      savedEpisodeCount: _intValue(
        json['saved_episode_count'],
        fallback: savedEpisodes.length,
      ),
      followedShowCount: _intValue(
        json['followed_show_count'],
        fallback: followedShows.length,
      ),
      audiobookCount: _intValue(
        json['audiobook_count'],
        fallback: audiobooks.length,
      ),
    );
  }

  static int _intValue(Object? value, {int fallback = 0}) => value is num
      ? value.toInt()
      : int.tryParse(value?.toString() ?? '') ?? fallback;
}

// Imports one or more Spotify Account Data ZIPs locally without OAuth or Web API access.
class SpotifyExportImportService {
  SpotifyExportImportService._();

  static const homeFeedProviderId = 'spotify-export';
  static const privacySettingsUrl = 'https://www.spotify.com/account/privacy/';
  static const _storedFileName = 'spotify_export_library.json';

  static Future<SpotifyExportLibrary?> pickAndImport() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    if (picked.isEmpty) return null;

    final files = <String, String>{};
    for (var archiveIndex = 0; archiveIndex < picked.length; archiveIndex++) {
      final selectedFile = picked[archiveIndex];
      final bytes = await selectedFile.readAsBytes();
      if (bytes.isEmpty) {
        throw FormatException(
          'The selected ZIP file "' + selectedFile.name + '" is empty.',
        );
      }

      final archiveFiles = _extractJsonFiles(bytes);
      if (archiveFiles.isEmpty) {
        throw FormatException(
          'The selected ZIP file "' +
              selectedFile.name +
              '" does not contain readable Spotify JSON files.',
        );
      }

      for (final entry in archiveFiles.entries) {
        files['archive-' + archiveIndex.toString() + '/' + entry.key] =
            entry.value;
      }
    }

    final library = parseJsonFiles(files);
    if (library.playlists.isEmpty &&
        library.savedTracks.isEmpty &&
        library.recentTracks.isEmpty &&
        library.savedAlbumCount == 0 &&
        library.followedArtistCount == 0 &&
        library.savedEpisodeCount == 0 &&
        library.followedShowCount == 0 &&
        library.audiobookCount == 0) {
      throw const FormatException(
        'No Spotify playlists or library items were found. Choose the Account Data or Extended Streaming History ZIP downloaded from Spotify.',
      );
    }

    await saveImportedLibrary(library);
    return library;
  }

  static Future<File> _storedFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/$_storedFileName');
  }

  static Future<SpotifyExportLibrary?> loadImportedLibrary() async {
    final file = await _storedFile();
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return SpotifyExportLibrary.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      return null;
    }
  }

  static Future<void> saveImportedLibrary(SpotifyExportLibrary library) async {
    final file = await _storedFile();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(library.toJson()), flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  static Future<void> removeImportedLibrary() async {
    final file = await _storedFile();
    final temporary = File('${file.path}.tmp');
    if (await temporary.exists()) await temporary.delete();
    if (await file.exists()) await file.delete();
  }

  @visibleForTesting
  static SpotifyExportLibrary parseZipBytes(
    Uint8List bytes, {
    DateTime? importedAt,
  }) {
    final files = _extractJsonFiles(bytes);
    if (files.isEmpty) {
      throw const FormatException(
        'The ZIP does not contain readable Spotify JSON files.',
      );
    }
    return parseJsonFiles(files, importedAt: importedAt);
  }

  static Map<String, String> _extractJsonFiles(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, String>{};
    for (final entry in archive.files) {
      if (!entry.isFile || entry.name.endsWith('/')) continue;
      if (!entry.name.toLowerCase().endsWith('.json')) continue;
      files[entry.name] = utf8.decode(entry.content, allowMalformed: true);
    }
    return files;
  }

  @visibleForTesting
  static SpotifyExportLibrary parseJsonFiles(
    Map<String, String> files, {
    DateTime? importedAt,
  }) {
    final playlists = <SpotifyExportPlaylist>[];
    final savedTracks = <Track>[];
    final savedAlbums = <SpotifyExportCollectionItem>[];
    final followedArtists = <SpotifyExportCollectionItem>[];
    final savedEpisodes = <SpotifyExportCollectionItem>[];
    final followedShows = <SpotifyExportCollectionItem>[];
    final audiobooks = <SpotifyExportCollectionItem>[];
    final history = <({DateTime? date, Track track})>[];
    String? username;
    var playlistIndex = 0;

    for (final entry in files.entries) {
      final fileName = entry.key.split(RegExp(r'[/\\]')).last.toLowerCase();
      final Object? decoded;
      try {
        decoded = jsonDecode(entry.value);
      } on FormatException {
        continue;
      }

      if (fileName.startsWith('playlist') && fileName.endsWith('.json')) {
        final root = _map(decoded);
        final rawPlaylists = decoded is List
            ? decoded
            : _list(_value(root, const ['playlists']));
        for (final rawPlaylist in rawPlaylists) {
          final playlist = _map(rawPlaylist);
          if (playlist.isEmpty) continue;
          final name = _text(playlist, const ['name', 'playlistName']);
          if (name.isEmpty) continue;
          final rawItems = _list(_value(playlist, const ['items', 'tracks']));
          final tracks = <Track>[];
          for (final rawItem in rawItems) {
            final item = _map(rawItem);
            final trackData = _map(_value(item, const ['track']));
            final episodeData = _map(_value(item, const ['episode']));
            final localTrack = _map(_value(item, const ['localTrack']));
            final isEpisode = episodeData.isNotEmpty;
            final data = trackData.isNotEmpty
                ? trackData
                : isEpisode
                ? episodeData
                : localTrack;
            if (data.isEmpty) continue;

            final track = _trackFromExport(
              name: _text(data, const [
                'trackName',
                'episodeName',
                'track',
                'episode',
                'name',
                'title',
              ]),
              artist: _text(data, const [
                'artistName',
                'artist',
                'artists',
                'showName',
                'show',
                'publisher',
              ]),
              album: _text(data, const [
                'albumName',
                'album',
                'showName',
                'show',
              ]),
              uri: _text(data, const [
                'trackUri',
                'episodeUri',
                'spotifyTrackUri',
                'uri',
              ]),
              fallbackSeed: '$name:$playlistIndex:${tracks.length}',
              itemType: isEpisode ? 'episode' : 'track',
            );
            if (track != null) tracks.add(track);
          }

          final uri = _text(playlist, const [
            'playlistUri',
            'spotifyUri',
            'uri',
          ]);
          final id = uri.isNotEmpty
              ? uri
              : 'spotify-export-playlist-${_stableHash('$name:$playlistIndex')}';
          playlists.add(
            SpotifyExportPlaylist(
              id: id,
              name: name,
              description: _optionalText(playlist, const [
                'description',
                'playlistDescription',
              ]),
              lastModifiedDate: _optionalText(playlist, const [
                'lastModifiedDate',
                'last_modified_date',
              ]),
              tracks: tracks,
            ),
          );
          playlistIndex++;
        }
      } else if (fileName == 'yourlibrary.json') {
        final root = _map(decoded);
        for (final rawTrack in _list(_value(root, const ['tracks']))) {
          final row = _map(rawTrack);
          if (row.isEmpty) continue;
          final track = _trackFromExport(
            name: _text(row, const ['track', 'trackName', 'name']),
            artist: _text(row, const ['artist', 'artistName', 'artists']),
            album: _text(row, const ['album', 'albumName']),
            uri: _text(row, const ['uri', 'trackUri', 'spotifyTrackUri']),
            fallbackSeed: 'liked:${savedTracks.length}',
          );
          if (track != null) savedTracks.add(track);
        }

        savedAlbums.addAll(
          _collectionItems(
            _value(root, const ['albums']),
            category: 'album',
            nameKeys: const ['album', 'name', 'title'],
            creatorKeys: const [
              'artist',
              'artists',
              'albumArtist',
              'album_artist',
            ],
            uriKeys: const ['uri', 'albumUri', 'spotifyAlbumUri'],
          ),
        );
        followedArtists.addAll(
          _collectionItems(
            _value(root, const ['artists']),
            category: 'artist',
            nameKeys: const ['name', 'artist', 'artistName'],
            creatorKeys: const ['genre', 'genres'],
            uriKeys: const ['uri', 'artistUri', 'spotifyArtistUri'],
          ),
        );
        savedEpisodes.addAll(
          _collectionItems(
            _value(root, const ['episodes']),
            category: 'episode',
            nameKeys: const ['episode', 'episodeName', 'name', 'title'],
            creatorKeys: const ['show', 'showName', 'publisher', 'creator'],
            uriKeys: const ['uri', 'episodeUri', 'spotifyEpisodeUri'],
          ),
        );
        followedShows.addAll(
          _collectionItems(
            _value(root, const ['shows']),
            category: 'show',
            nameKeys: const ['name', 'show', 'title'],
            creatorKeys: const ['publisher', 'creator', 'author'],
            uriKeys: const ['uri', 'showUri', 'spotifyShowUri'],
          ),
        );
        audiobooks.addAll(
          _collectionItems(
            _value(root, const ['audiobooks']),
            category: 'audiobook',
            nameKeys: const ['name', 'audiobook', 'title'],
            creatorKeys: const ['author', 'authors', 'narrator', 'creator'],
            uriKeys: const ['uri', 'audiobookUri', 'spotifyAudiobookUri'],
          ),
        );
      } else if (fileName == 'userdata.json' || fileName == 'identity.json') {
        final root = _map(decoded);
        final nested = _map(
          _value(root, const ['identity', 'profile', 'user']),
        );
        username ??= _optionalText(root, const [
          'username',
          'userName',
          'displayName',
          'display_name',
          'name',
        ]);
        username ??= _optionalText(nested, const [
          'username',
          'userName',
          'displayName',
          'display_name',
          'name',
        ]);
      } else if (fileName.startsWith('streaminghistory') ||
          fileName.startsWith('streaming_history') ||
          fileName.startsWith('endsong')) {
        if (decoded is! List) continue;
        for (final rawPlay in decoded) {
          final row = _map(rawPlay);
          if (row.isEmpty) continue;

          final episodeUri = _text(row, const [
            'spotify_episode_uri',
            'episodeUri',
            'spotifyEpisodeUri',
          ]);
          final episodeName = _text(row, const [
            'episode_name',
            'episodeName',
            'master_metadata_episode_name',
          ]);
          final isEpisode = episodeUri.isNotEmpty || episodeName.isNotEmpty;

          final track = _trackFromExport(
            name: _text(row, const [
              'trackName',
              'track_name',
              'master_metadata_track_name',
              'episode_name',
              'episodeName',
              'master_metadata_episode_name',
            ]),
            artist: _text(row, const [
              'artistName',
              'artist_name',
              'master_metadata_album_artist_name',
              'episode_show_name',
              'showName',
              'master_metadata_show_name',
            ]),
            album: _text(row, const [
              'albumName',
              'album_name',
              'master_metadata_album_album_name',
              'episode_show_name',
              'showName',
            ]),
            uri: episodeUri.isNotEmpty
                ? episodeUri
                : _text(row, const [
                    'spotifyTrackUri',
                    'trackUri',
                    'spotify_track_uri',
                  ]),
            fallbackSeed: 'history:${history.length}',
            itemType: isEpisode ? 'episode' : 'track',
          );
          if (track == null) continue;
          final date = DateTime.tryParse(
            _text(row, const ['endTime', 'ts', 'end_time']),
          );
          history.add((date: date, track: track));
        }
      }
    }

    history.sort((a, b) {
      if (a.date == null && b.date == null) return 0;
      if (a.date == null) return 1;
      if (b.date == null) return -1;
      return b.date!.compareTo(a.date!);
    });
    final seenRecent = <String>{};
    final recentTracks = <Track>[];
    for (final play in history) {
      if (seenRecent.add(play.track.id)) {
        recentTracks.add(play.track);
        if (recentTracks.length == 30) break;
      }
    }

    if (playlists.isEmpty &&
        savedTracks.isEmpty &&
        recentTracks.isEmpty &&
        savedAlbums.isEmpty &&
        followedArtists.isEmpty &&
        savedEpisodes.isEmpty &&
        followedShows.isEmpty &&
        audiobooks.isEmpty) {
      throw const FormatException(
        'No supported Spotify library data was found in the selected ZIP.',
      );
    }

    return SpotifyExportLibrary(
      importedAt: importedAt ?? DateTime.now(),
      username: username,
      playlists: playlists,
      savedTracks: savedTracks,
      recentTracks: recentTracks,
      savedAlbums: savedAlbums,
      followedArtists: followedArtists,
      savedEpisodes: savedEpisodes,
      followedShows: followedShows,
      audiobooks: audiobooks,
      savedAlbumCount: savedAlbums.length,
      followedArtistCount: followedArtists.length,
      savedEpisodeCount: savedEpisodes.length,
      followedShowCount: followedShows.length,
      audiobookCount: audiobooks.length,
    );
  }

  static List<SpotifyExportCollectionItem> _collectionItems(
    Object? rawItems, {
    required String category,
    required List<String> nameKeys,
    required List<String> creatorKeys,
    required List<String> uriKeys,
  }) {
    final result = <SpotifyExportCollectionItem>[];
    final items = _list(rawItems);
    for (var index = 0; index < items.length; index++) {
      final row = _map(items[index]);
      if (row.isEmpty) continue;
      final name = _displayText(_value(row, nameKeys), const [
        'name',
        'title',
        'album',
        'artist',
        'episode',
        'show',
        'audiobook',
      ]);
      if (name.isEmpty) continue;
      final creator = _displayText(_value(row, creatorKeys), const [
        'name',
        'title',
        'artist',
        'publisher',
        'author',
        'show',
      ]);
      final uri = _text(row, uriKeys);
      final resourceId = _spotifyResourceId(uri, category);
      result.add(
        SpotifyExportCollectionItem(
          id:
              resourceId ??
              'spotify-export-$category-${_stableHash('$name:$creator:$index')}',
          name: name,
          category: category,
          creator: creator,
          uri: uri,
        ),
      );
    }
    return result;
  }

  static String _displayText(Object? value, List<String> nestedKeys) {
    if (value == null) return '';
    if (value is Map) return _text(_map(value), nestedKeys);
    if (value is List) {
      return value
          .map(
            (item) => item is Map
                ? _text(_map(item), nestedKeys)
                : item.toString().trim(),
          )
          .where((item) => item.isNotEmpty)
          .join(', ');
    }
    return value.toString().trim();
  }

  static Track? _trackFromExport({
    required String name,
    required String artist,
    required String album,
    required String uri,
    required String fallbackSeed,
    String itemType = 'track',
  }) {
    if (name.trim().isEmpty) return null;
    final resourceType = itemType == 'episode' ? 'episode' : 'track';
    final spotifyId = _spotifyResourceId(uri, resourceType);
    return Track(
      id:
          spotifyId ??
          'spotify-export-${_stableHash('$fallbackSeed:$name:$artist')}',
      name: name.trim(),
      artistName: artist.trim().isEmpty ? 'Unknown Artist' : artist.trim(),
      albumName: album.trim(),
      duration: 0,
      source: null,
      itemType: itemType,
    );
  }

  static String? _spotifyResourceId(String uri, String category) {
    final value = uri.trim();
    final prefix = 'spotify:$category:';
    if (value.startsWith(prefix)) {
      final id = value.substring(prefix.length);
      if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(id)) return id;
    }
    final urlMatch = RegExp(
      'open\\.spotify\\.com/(?:intl-[^/]+/)?' +
          RegExp.escape(category) +
          r'/([A-Za-z0-9]+)',
      caseSensitive: false,
    ).firstMatch(value);
    return urlMatch?.group(1);
  }

  static int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(value.toLowerCase())) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map) return const {};
    return Map<String, dynamic>.fromEntries(
      value.entries.map((entry) => MapEntry(entry.key.toString(), entry.value)),
    );
  }

  static List<dynamic> _list(Object? value) => value is List ? value : const [];

  static Object? _value(Map<String, dynamic> source, List<String> names) {
    for (final name in names) {
      for (final entry in source.entries) {
        if (entry.key.toLowerCase() == name.toLowerCase()) {
          return entry.value;
        }
      }
    }
    return null;
  }

  static String _text(Map<String, dynamic> source, List<String> names) {
    final value = _value(source, names);
    if (value == null) return '';
    if (value is List) return value.map((item) => item.toString()).join(', ');
    return value.toString().trim();
  }

  static String? _optionalText(
    Map<String, dynamic> source,
    List<String> names,
  ) {
    final value = _text(source, names);
    return value.isEmpty ? null : value;
  }
}
