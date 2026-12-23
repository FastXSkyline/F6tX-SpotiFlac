part of 'queue_tab.dart';

class _ImportedSpotifyPlaylist {
  const _ImportedSpotifyPlaylist({
    required this.id,
    required this.name,
    required this.trackCount,
  });

  final String id;
  final String name;
  final int trackCount;
}

extension _QueueTabSpotifyPlaylistImport on _QueueTabState {
  Widget _buildSpotifyPlaylistImportAction(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16 + wideListInset(context),
        12,
        16 + wideListInset(context),
        8,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: _showSpotifyPlaylistImportDialog,
          icon: const Icon(Icons.add_link),
          label: const Text('Import Spotify playlist link'),
        ),
      ),
    );
  }

  Future<void> _showSpotifyPlaylistImportDialog() async {
    final controller = TextEditingController();
    final imported = await showDialog<_ImportedSpotifyPlaylist>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        var isImporting = false;
        String? errorMessage;

        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> importPlaylist() async {
              final link = SpotifyPlaylistLink.normalize(controller.text);
              if (link == null) {
                setDialogState(() {
                  errorMessage =
                      'Enter a Spotify playlist link, not a track or album link.';
                });
                return;
              }

              setDialogState(() {
                isImporting = true;
                errorMessage = null;
              });

              try {
                final extensions = ref.read(extensionProvider);
                if (!extensions.isInitialized) {
                  await ref
                      .read(extensionProvider.notifier)
                      .ensureInitialized();
                }

                await ref.read(trackProvider.notifier).fetchFromUrl(link);
                final result = ref.read(trackProvider);
                if (result.error != null) {
                  if (result.error == 'url_not_recognized') {
                    throw StateError(
                      'No enabled metadata extension recognizes Spotify '
                      'playlist links. Install a compatible metadata provider '
                      'whose source is authorized to supply this data.',
                    );
                  }
                  throw StateError(result.error!);
                }

                final playlistName = result.playlistName?.trim() ?? '';
                if (playlistName.isEmpty || result.tracks.isEmpty) {
                  throw StateError(
                    'The link did not return a readable playlist. Make sure '
                    'it is a public Spotify playlist and try again.',
                  );
                }

                final collections = ref.read(
                  libraryCollectionsProvider.notifier,
                );
                final playlistId = await collections.createPlaylist(
                  playlistName,
                );
                try {
                  await collections.addTracksToPlaylist(
                    playlistId,
                    result.tracks,
                    preserveOccurrences: true,
                  );
                } catch (_) {
                  await collections.deletePlaylist(playlistId);
                  rethrow;
                }

                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(
                    _ImportedSpotifyPlaylist(
                      id: playlistId,
                      name: playlistName,
                      trackCount: result.tracks.length,
                    ),
                  );
                }
              } catch (error) {
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  isImporting = false;
                  errorMessage = error is StateError
                      ? error.message.toString()
                      : dialogContext.friendlyError(error);
                });
              }
            }

            return AlertDialog(
              title: const Text('Import Spotify playlist'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Paste a public Spotify playlist link. SpotiFLAC asks '
                    'an installed metadata extension to resolve its tracks '
                    'and saves them in your local Playlists. No Spotify login '
                    'is performed here. The extension must support this link '
                    'and be authorized to provide its data. This is a one-time '
                    'snapshot, not live sync; importing again creates a new '
                    'local playlist.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    enabled: !isImporting,
                    maxLines: 1,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Spotify playlist link',
                      hintText: 'https://open.spotify.com/playlist/…',
                    ),
                    onSubmitted: (_) => importPlaylist(),
                  ),
                  if (errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      errorMessage!,
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isImporting
                      ? null
                      : () async {
                          final clipboard = await Clipboard.getData(
                            Clipboard.kTextPlain,
                          );
                          final value = clipboard?.text?.trim();
                          if (value != null && value.isNotEmpty) {
                            controller.text = value;
                          }
                        },
                  child: const Text('Paste'),
                ),
                TextButton(
                  onPressed: isImporting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: isImporting ? null : importPlaylist,
                  icon: isImporting
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.playlist_add),
                  label: Text(isImporting ? 'Importing…' : 'Import'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();

    if (!mounted || imported == null) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Added "${imported.name}" with ${imported.trackCount} tracks.',
        ),
      ),
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LibraryTracksFolderScreen(
          mode: LibraryTracksFolderMode.playlist,
          playlistId: imported.id,
        ),
      ),
    );
  }
}
