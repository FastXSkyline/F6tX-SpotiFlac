/// Validation and normalization for Spotify playlist share links.
///
/// This intentionally does not authenticate with Spotify. The app's enabled
/// metadata extension resolves the link and returns the playlist's tracks.
class SpotifyPlaylistLink {
  SpotifyPlaylistLink._();

  static final RegExp _spotifyPlaylistUri = RegExp(
    r'^spotify:(?:playlist:[A-Za-z0-9]+|user:[^:]+:playlist:[A-Za-z0-9]+)$',
    caseSensitive: false,
  );

  /// Returns a trimmed, supported playlist URI or URL, otherwise null.
  ///
  /// Regular playlist URLs and Spotify URIs are validated by their playlist
  /// resource type. Spotify short links are accepted and left for the URL
  /// handler to resolve.
  static String? normalize(String input) {
    final value = input.trim();
    if (value.isEmpty) return null;

    if (_spotifyPlaylistUri.hasMatch(value)) return value;

    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }

    final host = uri.host.toLowerCase();
    if (host == 'spotify.link' || host == 'www.spotify.link') {
      return uri.pathSegments.any((segment) => segment.isNotEmpty)
          ? uri.toString()
          : null;
    }

    const spotifyHosts = {
      'open.spotify.com',
      'spotify.com',
      'www.spotify.com',
      'play.spotify.com',
    };
    if (!spotifyHosts.contains(host)) return null;

    final segments = uri.pathSegments;
    final playlistIndex = segments.indexOf('playlist');
    if (playlistIndex < 0 ||
        playlistIndex + 1 >= segments.length ||
        segments[playlistIndex + 1].isEmpty) {
      return null;
    }

    return uri.toString();
  }
}
