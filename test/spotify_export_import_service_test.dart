import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotiflac/services/spotify_export_import_service.dart';

void main() {
  group('SpotifyExportImportService', () {
    test(
      'parses playlist, liked songs, profile name, and listening history',
      () {
        final importedAt = DateTime.utc(2026, 12, 21);
        final library = SpotifyExportImportService.parseJsonFiles({
          'Account Data/Playlist1.json': jsonEncode({
            'playlists': [
              {
                'name': 'Road Trip',
                'playlistUri': 'spotify:playlist:playlist123',
                'description': 'Drive music',
                'lastModifiedDate': '2026-12-01',
                'items': [
                  {
                    'track': {
                      'trackName': 'Track One',
                      'artistName': 'Artist One',
                      'albumName': 'Album One',
                      'trackUri': 'spotify:track:track123',
                    },
                    'episode': null,
                    'localTrack': null,
                  },
                ],
              },
            ],
          }),
          'Account Data/YourLibrary.json': jsonEncode({
            'tracks': [
              {
                'artist': 'Artist Two',
                'album': 'Album Two',
                'track': 'Liked Track',
                'uri': 'spotify:track:track456',
              },
            ],
            'albums': [
              {
                'artist': 'Artist Two',
                'album': 'Album Two',
                'uri': 'spotify:album:album1',
              },
            ],
            'artists': [
              {'name': 'Artist One', 'uri': 'spotify:artist:artist1'},
            ],
            'episodes': [
              {'episode': 'Episode One', 'uri': 'spotify:episode:episode1'},
            ],
            'shows': [
              {'name': 'Show One', 'uri': 'spotify:show:show1'},
            ],
            'audiobooks': [
              {'name': 'Book One', 'uri': 'spotify:audiobook:book1'},
            ],
          }),
          'Account Data/Userdata.json': jsonEncode({
            'username': 'spotify-user',
            'email': 'not-read-or-stored@example.com',
          }),
          'Account Data/StreamingHistory_music_0.json': jsonEncode([
            {
              'endTime': '2026-12-20 12:00',
              'artistName': 'Recent Artist',
              'trackName': 'Recent Track',
              'albumName': 'Recent Album',
              'spotifyTrackUri': 'spotify:track:recent123',
              'msPlayed': 180000,
            },
          ]),
        }, importedAt: importedAt);

        expect(library.importedAt, importedAt);
        expect(library.username, 'spotify-user');
        expect(library.playlists, hasLength(1));
        expect(library.playlists.single.name, 'Road Trip');
        expect(library.playlists.single.description, 'Drive music');
        expect(library.playlists.single.tracks.single.id, 'track123');
        expect(library.savedTracks.single.id, 'track456');
        expect(library.savedTracks.single.name, 'Liked Track');
        expect(library.recentTracks.single.id, 'recent123');
        expect(library.savedAlbumCount, 1);
        expect(library.followedArtistCount, 1);
        expect(library.savedEpisodeCount, 1);
        expect(library.followedShowCount, 1);
        expect(library.audiobookCount, 1);

        final restored = SpotifyExportLibrary.fromJson(library.toJson());
        expect(restored.playlistTrackCount, 1);
        expect(restored.savedTracks.single.name, 'Liked Track');
        expect(restored.username, 'spotify-user');
      },
    );

    test('rejects JSON without supported Spotify library records', () {
      expect(
        () => SpotifyExportImportService.parseJsonFiles({
          'Userdata.json': jsonEncode({'username': 'spotify-user'}),
        }),
        throwsFormatException,
      );
    });
  });
}
