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

class SpotifyExportLibrary {
  const SpotifyExportLibrary({
    required this.importedAt,
    required this.playlists,
    required this.savedTracks,
    required this.recentTracks,
    this.username,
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
    'schema_version': 1,
    'imported_at': importedAt.toIso8601String(),
    'username': username,
    'playlists': playlists.map((playlist) => playlist.toJson()).toList(),
    'saved_tracks': savedTracks.map((track) => track.toJson()).toList(),
    'recent_tracks': recentTracks.map((track) => track.toJson()).toList(),
    'saved_album_count': savedAlbumCount,
    'followed_artist_count': followedArtistCount,
    'saved_episode_count': savedEpisodeCount,
    'followed_show_count': followedShowCount,
    'audiobook_count': audiobookCount,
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

    final rawPlaylists = json['playlists'];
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
      savedAlbumCount: _intValue(json['saved_album_count']),
      followedArtistCount: _intValue(json['followed_artist_count']),
      savedEpisodeCount: _intValue(json['saved_episode_count']),
      followedShowCount: _intValue(json['followed_show_count']),
      audiobookCount: _intValue(json['audiobook_count']),
    );
  }

  static int _intValue(Object? value) =>
      value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
}

class SpotifyExportImportService {
  SpotifyExportImportService._();

  static const homeFeedProviderId = 'spotify-export';
  static const privacySettingsUrl = 'https://www.spotify.com/account/privacy/';
  static const _storedFileName = 'spotify_export_library.json';

  static Future<SpotifyExportLibrary?> pickAndImport() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('The selected ZIP file is empty.');
    }

    final library = parseZipBytes(bytes);
    if (library.playlists.isEmpty &&
        library.savedTracks.isEmpty &&
        library.recentTracks.isEmpty &&
        library.savedAlbumCount == 0 &&
        library.followedArtistCount == 0 &&
        library.savedEpisodeCount == 0 &&
        library.followedShowCount == 0 &&
        library.audiobookCount == 0) {
      throw const FormatException(
        'No Spotify playlists or library items were found. Choose the Account Data ZIP downloaded from Spotify.',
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
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, String>{};
    for (final entry in archive.files) {
      if (!entry.isFile || entry.name.endsWith('/')) continue;
      final name = entry.name.split('/').last;
      if (!name.toLowerCase().endsWith('.json')) continue;
      files[name] = utf8.decode(entry.content, allowMalformed: true);
    }
    if (files.isEmpty) {
      throw const FormatException(
        'The ZIP does not contain readable Spotify JSON files.',
      );
    }
    return parseJsonFiles(files, importedAt: importedAt);
  }

  @visibleForTesting
  static SpotifyExportLibrary parseJsonFiles(
    Map<String, String> files, {
    DateTime? importedAt,
  }) {
    final playlists = <SpotifyExportPlaylist>[];
    final savedTracks = <Track>[];
    final history = <({DateTime? date, Track track})>[];
    String? username;
    var savedAlbumCount = 0;
    var followedArtistCount = 0;
    var savedEpisodeCount = 0;
    var followedShowCount = 0;
    var audiobookCount = 0;
    var playlistIndex = 0;

    for (final entry in files.entries) {
      final fileName = entry.key.split('/').last.toLowerCase();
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
            final localTrack = _map(_value(item, const ['localTrack']));
            final data = trackData.isNotEmpty ? trackData : localTrack;
            if (data.isEmpty) continue;
            final track = _trackFromExport(
              name: _text(data, const ['trackName', 'track', 'name']),
              artist: _text(data, const ['artistName', 'artist', 'artists']),
              album: _text(data, const ['albumName', 'album']),
              uri: _text(data, const ['trackUri', 'spotifyTrackUri', 'uri']),
              fallbackSeed: '$name:$playlistIndex:${tracks.length}',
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
        savedAlbumCount = _list(_value(root, const ['albums'])).length;
        followedArtistCount = _list(_value(root, const ['artists'])).length;
        savedEpisodeCount = _list(_value(root, const ['episodes'])).length;
        followedShowCount = _list(_value(root, const ['shows'])).length;
        audiobookCount = _list(_value(root, const ['audiobooks'])).length;
      } else if (fileName == 'userdata.json') {
        final root = _map(decoded);
        username = _optionalText(root, const ['username', 'userName']);
      } else if (fileName.startsWith('streaminghistory') ||
          fileName.startsWith('streaming_history') ||
          fileName.startsWith('endsong')) {
        if (decoded is! List) continue;
        for (final rawPlay in decoded) {
          final row = _map(rawPlay);
          if (row.isEmpty) continue;
          final track = _trackFromExport(
            name: _text(row, const ['trackName', 'track_name']),
            artist: _text(row, const ['artistName', 'artist_name']),
            album: _text(row, const ['albumName', 'album_name']),
            uri: _text(row, const [
              'spotifyTrackUri',
              'trackUri',
              'spotify_track_uri',
            ]),
            fallbackSeed: 'history:${history.length}',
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

    if (playlists.isEmpty && savedTracks.isEmpty && recentTracks.isEmpty) {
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
      savedAlbumCount: savedAlbumCount,
      followedArtistCount: followedArtistCount,
      savedEpisodeCount: savedEpisodeCount,
      followedShowCount: followedShowCount,
      audiobookCount: audiobookCount,
    );
  }

  static Track? _trackFromExport({
    required String name,
    required String artist,
    required String album,
    required String uri,
    required String fallbackSeed,
  }) {
    if (name.trim().isEmpty) return null;
    final spotifyId = _spotifyTrackId(uri);
    return Track(
      id:
          spotifyId ??
          'spotify-export:${_stableHash('$fallbackSeed:$name:$artist')}',
      name: name.trim(),
      artistName: artist.trim().isEmpty ? 'Unknown Artist' : artist.trim(),
      albumName: album.trim(),
      duration: 0,
      source: null,
    );
  }

  static String? _spotifyTrackId(String uri) {
    final value = uri.trim();
    final uriMatch = RegExp(
      r'^spotify:track:([A-Za-z0-9]+)$',
    ).firstMatch(value);
    if (uriMatch != null) return uriMatch.group(1);
    final urlMatch = RegExp(
      r'open\.spotify\.com/track/([A-Za-z0-9]+)',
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
