import 'package:flutter_test/flutter_test.dart';
import 'package:spotiflac/services/spotify_playlist_link.dart';

void main() {
  group('SpotifyPlaylistLink.normalize', () {
    test('accepts a Spotify playlist URL and retains its share query', () {
      const link =
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc123';

      expect(SpotifyPlaylistLink.normalize('  $link  '), link);
    });

    test('accepts a Spotify playlist URI', () {
      const link = 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M';

      expect(SpotifyPlaylistLink.normalize(link), link);
    });

    test('accepts a legacy user playlist URI', () {
      const link = 'spotify:user:some-user:playlist:37i9dQZF1DXcBWIGoYBM5M';

      expect(SpotifyPlaylistLink.normalize(link), link);
    });

    test('rejects Spotify short links that the URL handler cannot resolve', () {
      expect(
        SpotifyPlaylistLink.normalize('https://spotify.link/AbCdEf123'),
        isNull,
      );
    });

    test('rejects track, album, non-Spotify, and malformed links', () {
      expect(
        SpotifyPlaylistLink.normalize(
          'https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC',
        ),
        isNull,
      );
      expect(
        SpotifyPlaylistLink.normalize(
          'https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy',
        ),
        isNull,
      );
      expect(
        SpotifyPlaylistLink.normalize('https://example.com/playlist/abc'),
        isNull,
      );
      expect(SpotifyPlaylistLink.normalize('not a link'), isNull);
    });
  });
}
