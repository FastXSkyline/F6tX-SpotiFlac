import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotiflac/models/settings.dart';
import 'package:spotiflac/providers/explore_provider.dart';
import 'package:spotiflac/providers/settings_provider.dart';
import 'package:spotiflac/providers/spotify_account_provider.dart';
import 'package:spotiflac/services/spotify_export_import_service.dart';
import 'package:spotiflac/screens/settings/spotify_live_account_panel.dart';
import 'package:spotiflac/widgets/app_sliver_header.dart';
import 'package:spotiflac/widgets/spotify_profile_avatar.dart';
import 'package:url_launcher/url_launcher.dart';

class SpotifyAccountPage extends ConsumerStatefulWidget {
  const SpotifyAccountPage({super.key});

  @override
  ConsumerState<SpotifyAccountPage> createState() => _SpotifyAccountPageState();
}

class _SpotifyAccountPageState extends ConsumerState<SpotifyAccountPage> {
  bool _isImporting = false;
  String? _importError;

  Future<void> _openSpotifyPrivacySettings() async {
    await launchUrl(
      Uri.parse(SpotifyExportImportService.privacySettingsUrl),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _importSpotifyData() async {
    if (_isImporting) return;
    setState(() {
      _isImporting = true;
      _importError = null;
    });
    try {
      final library = await SpotifyExportImportService.pickAndImport();
      if (library == null || !mounted) return;

      ref.invalidate(spotifyExportLibraryProvider);
      ref.invalidate(spotifyAccountProvider);
      ref
          .read(settingsProvider.notifier)
          .setHomeFeedProvider(SpotifyExportImportService.homeFeedProviderId);
      await ref.read(exploreProvider.notifier).refresh();

      if (mounted) {
        final count = library.playlists.length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Imported $count playlists, ${library.savedTracks.length} liked songs, ${library.savedAlbums.length} albums and ${library.followedArtists.length} followed artists.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _importError = error.toString());
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _openImportedCollection(SpotifyExportCollectionItem item) async {
    final value = item.uri.trim();
    Uri? target;
    if (value.startsWith('https://') || value.startsWith('http://')) {
      target = Uri.tryParse(value);
    } else {
      final resourceId = RegExp(
        r'^spotify:[a-z]+:([A-Za-z0-9]+)$',
      ).firstMatch(value)?.group(1);
      final id =
          resourceId ??
          (RegExp(r'^[A-Za-z0-9]+$').hasMatch(item.id) ? item.id : null);
      if (id != null) {
        target = Uri.parse('https://open.spotify.com/${item.category}/$id');
      }
    }
    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This export item has no Spotify link.')),
      );
      return;
    }
    final opened = await launchUrl(
      target,
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this Spotify item.')),
      );
    }
  }

  Future<void> _removeImport() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove imported Spotify data?'),
        content: const Text(
          'This removes the Spotify export stored by SpotiFLAC. Your downloaded audio files are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove data'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await SpotifyExportImportService.removeImportedLibrary();
    ref.invalidate(spotifyExportLibraryProvider);
    ref.invalidate(spotifyAccountProvider);
    ref
        .read(settingsProvider.notifier)
        .setHomeFeedProvider(AppSettings.homeFeedProviderOff);
    ref.read(exploreProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(spotifyExportLibraryProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const AppSliverHeader.page(title: 'Spotify account'),
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 4),
            sliver: SliverToBoxAdapter(child: SpotifyLiveAccountPanel()),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
            sliver: SliverToBoxAdapter(
              child: library.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => _ImportPanel(
                  icon: Icons.error_outline,
                  title: 'Could not read imported Spotify data',
                  message: error.toString(),
                  actionLabel: 'Choose export ZIP',
                  isLoading: _isImporting,
                  onImport: _importSpotifyData,
                  onOpenPrivacy: _openSpotifyPrivacySettings,
                  error: _importError,
                ),
                data: (data) {
                  if (data == null) {
                    return _ImportPanel(
                      icon: Icons.library_music_outlined,
                      title: 'Import your Spotify library',
                      message:
                          'Download Account Data and Extended Streaming History from Spotify. Select both ZIP files together here so SpotiFLAC can combine your library and recent listening records. No Premium subscription, Spotify login, or API key is required.',
                      actionLabel: 'Choose Spotify export ZIP',
                      isLoading: _isImporting,
                      onImport: _importSpotifyData,
                      onOpenPrivacy: _openSpotifyPrivacySettings,
                      error: _importError,
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Column(
                          children: [
                            const SpotifyProfileAvatar(size: 104),
                            const SizedBox(height: 14),
                            Text(
                              data.username?.trim().isNotEmpty == true
                                  ? data.username!
                                  : 'Spotify library',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Spotify data imported',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Imported ${data.importedAt.toLocal().toString().split('.').first}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        'Your Spotify library',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _LibraryMetric(
                            label: 'Playlists',
                            value: data.playlists.length,
                          ),
                          _LibraryMetric(
                            label: 'Playlist tracks',
                            value: data.playlistTrackCount,
                          ),
                          _LibraryMetric(
                            label: 'Liked songs',
                            value: data.savedTracks.length,
                          ),
                          _LibraryMetric(
                            label: 'Recently played',
                            value: data.recentTracks.length,
                          ),
                          _LibraryMetric(
                            label: 'Saved albums',
                            value: data.savedAlbumCount,
                          ),
                          _LibraryMetric(
                            label: 'Followed artists',
                            value: data.followedArtistCount,
                          ),
                          _LibraryMetric(
                            label: 'Saved episodes',
                            value: data.savedEpisodeCount,
                          ),
                          _LibraryMetric(
                            label: 'Followed shows',
                            value: data.followedShowCount,
                          ),
                          _LibraryMetric(
                            label: 'Audiobooks',
                            value: data.audiobookCount,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      if (data.savedAlbums.isNotEmpty)
                        _SpotifyExportCollectionList(
                          title: 'Saved albums',
                          icon: Icons.album_outlined,
                          items: data.savedAlbums,
                          onOpen: _openImportedCollection,
                        ),
                      if (data.followedArtists.isNotEmpty)
                        _SpotifyExportCollectionList(
                          title: 'Followed artists',
                          icon: Icons.person_outline,
                          items: data.followedArtists,
                          onOpen: _openImportedCollection,
                        ),
                      if (data.savedEpisodes.isNotEmpty)
                        _SpotifyExportCollectionList(
                          title: 'Saved episodes',
                          icon: Icons.podcasts,
                          items: data.savedEpisodes,
                          onOpen: _openImportedCollection,
                        ),
                      if (data.followedShows.isNotEmpty)
                        _SpotifyExportCollectionList(
                          title: 'Followed shows',
                          icon: Icons.podcasts,
                          items: data.followedShows,
                          onOpen: _openImportedCollection,
                        ),
                      if (data.audiobooks.isNotEmpty)
                        _SpotifyExportCollectionList(
                          title: 'Audiobooks',
                          icon: Icons.menu_book_outlined,
                          items: data.audiobooks,
                          onOpen: _openImportedCollection,
                        ),
                      const SizedBox(height: 22),
                      FilledButton.icon(
                        onPressed: _isImporting ? null : _importSpotifyData,
                        icon: _isImporting
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.file_upload_outlined),
                        label: Text(
                          _isImporting
                              ? 'Importing…'
                              : 'Import / replace Spotify export ZIPs',
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _isImporting
                            ? null
                            : _openSpotifyPrivacySettings,
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Open Spotify data settings'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _isImporting ? null : _removeImport,
                        child: Text(
                          'Remove imported data',
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                      if (_importError != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _importError!,
                          style: TextStyle(color: scheme.error),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        'Select Account Data and Extended Streaming History ZIPs together to include your library and recent listening records. Home shows playlists, liked songs, recent listening, saved albums, followed artists, podcast episodes, shows and audiobooks found in those files. This is a local snapshot, not live sync; Spotify does not include full profile artwork. Imported tracks can be searched and downloaded using your configured SpotiFLAC providers.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImportPanel extends StatelessWidget {
  const _ImportPanel({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.isLoading,
    required this.onImport,
    required this.onOpenPrivacy,
    this.error,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final bool isLoading;
  final VoidCallback onImport;
  final VoidCallback onOpenPrivacy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(icon, size: 52, color: scheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: isLoading ? null : onImport,
              icon: isLoading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.folder_open_outlined),
              label: Text(isLoading ? 'Importing…' : actionLabel),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: isLoading ? null : onOpenPrivacy,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Get data from Spotify'),
            ),
            if (error != null) ...[
              const SizedBox(height: 14),
              Text(error!, style: TextStyle(color: scheme.error)),
            ],
          ],
        ),
      ),
    );
  }
}

class _SpotifyExportCollectionList extends StatelessWidget {
  const _SpotifyExportCollectionList({
    required this.title,
    required this.icon,
    required this.items,
    required this.onOpen,
  });

  final String title;
  final IconData icon;
  final List<SpotifyExportCollectionItem> items;
  final ValueChanged<SpotifyExportCollectionItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text('${items.length} items'),
          children: [
            for (final item in items)
              ListTile(
                dense: true,
                title: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: item.creator.isEmpty
                    ? null
                    : Text(
                        item.creator,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: Icon(
                  Icons.open_in_new,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                onTap: () => onOpen(item),
              ),
          ],
        ),
      ),
    );
  }
}

class _LibraryMetric extends StatelessWidget {
  const _LibraryMetric({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 112),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value.toString(),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
