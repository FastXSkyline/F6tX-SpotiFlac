import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:spotiflac/models/track.dart';
import 'package:spotiflac/providers/library_collections_provider.dart';
import 'package:spotiflac/providers/spotify_account_provider.dart';
import 'package:spotiflac/screens/library_tracks_folder_screen.dart';
import 'package:spotiflac/services/platform_bridge.dart';

class SpotifyLiveAccountPanel extends ConsumerStatefulWidget {
  const SpotifyLiveAccountPanel({super.key});

  @override
  ConsumerState<SpotifyLiveAccountPanel> createState() =>
      _SpotifyLiveAccountPanelState();
}

class _SpotifyLiveAccountPanelState
    extends ConsumerState<SpotifyLiveAccountPanel> {
  static const _storage = FlutterSecureStorage();

  bool _busy = false;

  Future<void> _connect() async {
    if (_busy) return;
    if (!Platform.isIOS) {
      _message('Spotify sign-in is currently available in the iOS app.');
      return;
    }

    setState(() => _busy = true);
    try {
      final cookie = await PlatformBridge.openSpotifyLogin();
      if (!mounted || cookie == null || cookie.trim().isEmpty) return;

      // Save the Spotify session before the API profile request. If Spotify
      // rate-limits that request (HTTP 429), the browser login remains available
      // for a later retry and the user does not need to re-enter Gmail credentials.
      // Store only in the OS secure store (Keychain on iOS), never preferences,
      // export archives, or diagnostics.
      await _storage.write(key: spotifyAccountSessionKey, value: cookie);

      final result = await PlatformBridge.spotifyAccountLogin(cookie);
      _requireSuccess(result, 'sign in');
      ref.invalidate(spotifyLiveAccountProvider);
      ref.invalidate(spotifyLivePlaylistsProvider);
      ref.invalidate(spotifyLiveLikedSongsProvider);
      _message('Spotify account connected.');
    } catch (error) {
      _message('Spotify sign-in failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      Object? logoutError;
      try {
        await PlatformBridge.spotifyAccountLogout();
      } catch (error) {
        logoutError = error;
      }
      try {
        await _storage.delete(key: spotifyAccountSessionKey);
      } catch (error) {
        logoutError ??= error;
      }

      ref.invalidate(spotifyLiveAccountProvider);
      ref.invalidate(spotifyLivePlaylistsProvider);
      ref.invalidate(spotifyLiveLikedSongsProvider);
      if (logoutError != null) {
        throw StateError('Spotify session cleanup failed: $logoutError');
      }
      _message('Spotify account disconnected.');
    } catch (error) {
      _message('Could not fully disconnect Spotify: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importLikedSongs() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final tracks = await fetchAllSpotifyLiveLikedTracks();
      await _saveAsLocalPlaylist('Liked Songs', tracks);
    } catch (error) {
      _message('Could not import liked songs: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPlaylist(SpotifyLivePlaylist playlist) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final tracks = await fetchSpotifyLivePlaylistTracks(playlist.id);
      await _saveAsLocalPlaylist(playlist.name, tracks);
    } catch (error) {
      _message('Could not import "${playlist.name}": $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveAsLocalPlaylist(String name, List<Track> tracks) async {
    if (tracks.isEmpty) {
      throw StateError('Spotify returned no tracks for this collection.');
    }
    final collections = ref.read(libraryCollectionsProvider.notifier);
    final playlistId = await collections.createPlaylist(name);
    try {
      await collections.addTracksToPlaylist(
        playlistId,
        tracks,
        preserveOccurrences: true,
      );
    } catch (_) {
      await collections.deletePlaylist(playlistId);
      rethrow;
    }

    if (!mounted) return;
    _message('Added "${name}" with ${tracks.length} tracks.');
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LibraryTracksFolderScreen(
          mode: LibraryTracksFolderMode.playlist,
          playlistId: playlistId,
        ),
      ),
    );
  }

  void _requireSuccess(Map<String, dynamic> response, String operation) {
    if (response['success'] == true) return;
    final error = response['error']?.toString().trim();
    throw StateError(
      error == null || error.isEmpty ? 'Spotify could not $operation.' : error,
    );
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(spotifyLiveAccountProvider);
    final playlists = ref.watch(spotifyLivePlaylistsProvider);
    final likedSongs = ref.watch(spotifyLiveLikedSongsProvider);
    final colors = Theme.of(context).colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: account.when(
          loading: () => const _LiveLoading(),
          error: (error, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Live Spotify account',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Could not restore the session: $error',
                style: TextStyle(color: colors.error),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _connect,
                icon: const Icon(Icons.login),
                label: const Text('Reconnect Spotify'),
              ),
            ],
          ),
          data: (profile) {
            if (profile == null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Connect your Spotify account',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Sign in on Spotify to show your liked songs and playlists. Premium is not required. SpotiFLAC will still use its own providers for audio playback and downloads.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _busy ? null : _connect,
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login),
                    label: Text(_busy ? 'Connecting…' : 'Connect with Spotify'),
                  ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (profile.imageUrl.isNotEmpty)
                      CircleAvatar(
                        radius: 25,
                        backgroundImage: NetworkImage(profile.imageUrl),
                      )
                    else
                      const CircleAvatar(
                        radius: 25,
                        child: Icon(Icons.person_outline),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            profile.product.trim().isEmpty
                                ? 'Spotify connected'
                                : 'Spotify connected • ${profile.product.toUpperCase()}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh Spotify library',
                      onPressed: _busy
                          ? null
                          : () {
                              ref.invalidate(spotifyLiveAccountProvider);
                              ref.invalidate(spotifyLivePlaylistsProvider);
                              ref.invalidate(spotifyLiveLikedSongsProvider);
                              _message('Refreshing Spotify library.');
                            },
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: 'Disconnect Spotify',
                      onPressed: _busy ? null : _disconnect,
                      icon: const Icon(Icons.logout),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  'Liked songs',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                likedSongs.when(
                  loading: () => const _LiveLoading(),
                  error: (error, _) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Could not load liked songs: $error',
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                  data: (liked) {
                    if (liked == null) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${liked.total} liked songs',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        for (final track in liked.tracks.take(6))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.music_note_outlined),
                            title: Text(
                              track.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              track.artistName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        FilledButton.tonalIcon(
                          onPressed: _busy ? null : _importLikedSongs,
                          icon: const Icon(Icons.playlist_add),
                          label: Text(
                            _busy
                                ? 'Importing…'
                                : 'Import all liked songs to SpotiFLAC',
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),
                Text(
                  'Your playlists',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                playlists.when(
                  loading: () => const _LiveLoading(),
                  error: (error, _) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Could not load playlists: $error',
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return Text(
                        'No playlists were returned by Spotify.',
                        style: Theme.of(context).textTheme.bodySmall,
                      );
                    }
                    return Column(
                      children: [
                        for (final playlist in items)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            onTap: _busy
                                ? null
                                : () => _importPlaylist(playlist),
                            leading: playlist.imageUrl.isEmpty
                                ? const CircleAvatar(
                                    child: Icon(Icons.queue_music),
                                  )
                                : CircleAvatar(
                                    backgroundImage: NetworkImage(
                                      playlist.imageUrl,
                                    ),
                                  ),
                            title: Text(
                              playlist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                if (playlist.owner.isNotEmpty) playlist.owner,
                                if (playlist.trackCount > 0)
                                  '${playlist.trackCount} tracks',
                              ].join(' • '),
                            ),
                            trailing: IconButton(
                              tooltip: 'Import into SpotiFLAC',
                              onPressed: _busy
                                  ? null
                                  : () => _importPlaylist(playlist),
                              icon: const Icon(Icons.playlist_add),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'Imported collections are local snapshots. Refresh the account to check for playlist changes; imported tracks can then be played and downloaded with SpotiFLAC’s existing system.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LiveLoading extends StatelessWidget {
  const _LiveLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(12),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}
