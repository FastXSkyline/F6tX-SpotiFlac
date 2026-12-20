import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotiflac/providers/extension_provider.dart';
import 'package:spotiflac/providers/explore_provider.dart';
import 'package:spotiflac/providers/settings_provider.dart';
import 'package:spotiflac/providers/spotify_account_provider.dart';
import 'package:spotiflac/screens/settings/extensions_page.dart';
import 'package:spotiflac/screens/settings/extension_detail_page.dart';
import 'package:spotiflac/services/platform_bridge.dart';
import 'package:spotiflac/widgets/app_sliver_header.dart';
import 'package:spotiflac/widgets/spotify_profile_avatar.dart';

class SpotifyAccountPage extends ConsumerWidget {
  const SpotifyAccountPage({super.key});

  Future<void> _openSpotiListsSettings(
    BuildContext context,
    WidgetRef ref,
  ) async {
    if (!ref.read(extensionProvider).isInitialized) {
      try {
        await ref.read(extensionProvider.notifier).ensureInitialized();
      } catch (_) {}
    }
    if (!context.mounted) return;
    final installed = ref
        .read(extensionProvider)
        .extensions
        .any((item) => item.id == spotifyListsExtensionId);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => installed
            ? const ExtensionDetailPage(extensionId: spotifyListsExtensionId)
            : const ExtensionsPage(),
      ),
    );
  }

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Disconnect Spotify?'),
        content: const Text(
          'This removes the Spotify connection stored by SpotiLists. Your downloaded files stay on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await PlatformBridge.invokeExtensionAction(
        spotifyListsExtensionId,
        'disconnectSpotify',
      );
      ref.invalidate(spotifyAccountProvider);
      ref.read(exploreProvider.notifier).clear();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Spotify disconnected.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not disconnect Spotify: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(spotifyAccountProvider);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const AppSliverHeader.page(title: 'Spotify account'),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 36),
            sliver: SliverToBoxAdapter(
              child: account.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => _AccountMessage(
                  icon: Icons.error_outline,
                  title: 'Could not load your Spotify account',
                  message: error.toString(),
                  actionLabel: 'Try again',
                  onAction: () => ref.invalidate(spotifyAccountProvider),
                ),
                data: (profile) => profile == null
                    ? _AccountMessage(
                        icon: Icons.music_note_outlined,
                        title: 'Connect your Spotify account',
                        message:
                            'Connect Spotify through SpotiLists to show your real profile, playlists and saved tracks here.',
                        actionLabel: 'Connect Spotify',
                        onAction: () => _openSpotiListsSettings(context, ref),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Column(
                              children: [
                                const SpotifyProfileAvatar(size: 116),
                                const SizedBox(height: 18),
                                Text(
                                  profile.displayName,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                if (profile.id.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Spotify ID: ${profile.id}',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.check_circle,
                                      size: 16,
                                      color: Colors.green,
                                    ),
                                    SizedBox(width: 6),
                                    Text('Connected to Spotify'),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 32),
                          _AccountAction(
                            icon: Icons.home_outlined,
                            title: 'Use Spotify on Home',
                            subtitle:
                                'Show your Spotify playlists and liked songs on the Home tab.',
                            onPressed: () async {
                              ref
                                  .read(settingsProvider.notifier)
                                  .setHomeFeedProvider(spotifyListsExtensionId);
                              await ref
                                  .read(exploreProvider.notifier)
                                  .refresh();
                            },
                          ),
                          const SizedBox(height: 10),
                          _AccountAction(
                            icon: Icons.refresh,
                            title: 'Refresh Spotify data',
                            subtitle:
                                'Reload your profile, playlists and liked songs.',
                            onPressed: () async {
                              ref.invalidate(spotifyAccountProvider);
                              await ref
                                  .read(exploreProvider.notifier)
                                  .refresh();
                            },
                          ),
                          const SizedBox(height: 10),
                          _AccountAction(
                            icon: Icons.settings_outlined,
                            title: 'Connection settings',
                            subtitle:
                                'Manage your Client ID and Spotify permissions.',
                            onPressed: () =>
                                _openSpotiListsSettings(context, ref),
                          ),
                          const SizedBox(height: 10),
                          _AccountAction(
                            icon: Icons.logout,
                            title: 'Disconnect Spotify',
                            subtitle:
                                'Remove the Spotify connection from this app.',
                            destructive: true,
                            onPressed: () => _disconnect(context, ref),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountMessage extends StatelessWidget {
  const _AccountMessage({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.open_in_new),
              label: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountAction extends StatelessWidget {
  const _AccountAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(
          icon,
          color: destructive ? scheme.error : scheme.primary,
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onPressed,
      ),
    );
  }
}
