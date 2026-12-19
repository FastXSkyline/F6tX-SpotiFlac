import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotiflac/constants/app_info.dart';
import 'package:spotiflac/models/theme_settings.dart';
import 'package:spotiflac/providers/theme_provider.dart';
import 'package:spotiflac/screens/equalizer_screen.dart';
import 'package:spotiflac/screens/listening_statistics_screen.dart';
import 'package:spotiflac/screens/settings/about_page.dart';
import 'package:spotiflac/screens/settings/app_settings_page.dart';
import 'package:spotiflac/screens/settings/appearance_settings_page.dart';
import 'package:spotiflac/screens/settings/download_settings_page.dart';
import 'package:spotiflac/screens/settings/extensions_page.dart';
import 'package:spotiflac/screens/settings/library_settings_page.dart';
import 'package:spotiflac/screens/settings/lyrics_settings_page.dart';
import 'package:spotiflac/screens/settings/playback_settings_page.dart';
import 'package:spotiflac/utils/nav_bar_inset.dart';
import 'package:spotiflac/widgets/app_sliver_header.dart';
import 'package:spotiflac/widgets/settings_group.dart';

/// A Vitrine-inspired control center for features that have a real
/// implementation in the standalone SpotiFLAC app.
class ModSettingsPage extends ConsumerWidget {
  const ModSettingsPage({super.key});

  static const String _buildCommit = String.fromEnvironment(
    'GIT_COMMIT',
    defaultValue: 'not injected',
  );

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  Widget _entry(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    Widget? page,
    bool showDivider = true,
  }) {
    return _ModFeatureRow(
      title: title,
      subtitle: subtitle,
      icon: icon,
      color: color,
      enabled: page != null,
      showDivider: showDivider,
      onTap: page == null ? null : () => _open(context, page),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeSettings = ref.watch(themeProvider);
    final buildInfo =
        'SpotiFLAC ${AppInfo.displayVersion}\nGit commit: $_buildCommit';

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: 'Mod Settings'),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: 'BUILD'),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                _ModFeatureRow(
                  title: 'Installed build',
                  subtitle: '${AppInfo.displayVersion} · $_buildCommit',
                  icon: Icons.numbers,
                  color: Colors.blueGrey,
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: buildInfo));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Build information copied')),
                    );
                  },
                  showDivider: false,
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: 'LOOK'),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                SettingsSwitchItem(
                  icon: Icons.auto_awesome,
                  title: 'Redesigned UI',
                  subtitle:
                      'Use the Spotify-inspired interface throughout SpotiFLAC',
                  value: themeSettings.style == AppThemeStyle.vitrine,
                  onChanged: (enabled) {
                    final notifier = ref.read(themeProvider.notifier);
                    unawaited(
                      notifier.setStyle(
                        enabled
                            ? AppThemeStyle.vitrine
                            : AppThemeStyle.material,
                      ),
                    );
                    if (enabled) {
                      unawaited(notifier.setThemeMode(ThemeMode.dark));
                    }
                  },
                ),
                _entry(
                  context,
                  title: 'Appearance',
                  subtitle: 'Spotify-inspired dark look, accent and Liquid Glass',
                  icon: Icons.palette,
                  color: Colors.purple,
                  page: const AppearanceSettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Tab bar',
                  subtitle:
                      'Separate tab ordering and custom-tab controls are not implemented yet',
                  icon: Icons.view_carousel,
                  color: Colors.grey,
                  page: null,
                  showDivider: false,
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: 'SCREENS'),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                _entry(
                  context,
                  title: 'Home',
                  subtitle:
                      'Home feed content comes from SpotiFLAC providers; no separate Vitrine Home settings page exists.',
                  icon: Icons.home,
                  color: Colors.brown,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'Home & Library',
                  subtitle: 'Local library, folders and collection behavior',
                  icon: Icons.home,
                  color: Colors.brown,
                  page: const LibrarySettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Player',
                  subtitle: 'Playback, AutoMix, haptics and audio controls',
                  icon: Icons.play_arrow,
                  color: Colors.pink,
                  page: const PlaybackSettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Lyrics',
                  subtitle: 'Lyrics display, providers, translation and timing',
                  icon: Icons.format_quote,
                  color: Colors.orange,
                  page: const LyricsSettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Albums',
                  subtitle:
                      'SpotiFLAC has no separate album customization page yet.',
                  icon: Icons.album,
                  color: Colors.green,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'Artists',
                  subtitle:
                      'SpotiFLAC has no separate artist customization page yet.',
                  icon: Icons.mic,
                  color: Colors.cyan,
                  page: null,
                  showDivider: false,
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: 'FEATURES'),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                _entry(
                  context,
                  title: 'Karaoke',
                  subtitle:
                      'Vitrine hooks Spotify Sing; SpotiFLAC currently provides synced lyrics, not the same Sing engine',
                  icon: Icons.mic,
                  color: Colors.deepPurple,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'Spatial voice',
                  subtitle:
                      'Requires Spotify-specific audio-session integration',
                  icon: Icons.surround_sound,
                  color: Colors.indigo,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'Audio effects',
                  subtitle: 'Equalizer and playback processing',
                  icon: Icons.equalizer,
                  color: Colors.red,
                  page: const EqualizerScreen(),
                ),
                _entry(
                  context,
                  title: 'AutoMix',
                  subtitle: 'Beat-aware transitions and automatic playback',
                  icon: Icons.call_merge,
                  color: Colors.pink,
                  page: const PlaybackSettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Downloads',
                  subtitle: 'Download quality, providers and queue behavior',
                  icon: Icons.download,
                  color: Colors.green,
                  page: const DownloadSettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Live Activity',
                  subtitle:
                      'SpotiFLAC has an iOS player widget; Vitrine Live Activity is a different Spotify integration',
                  icon: Icons.phone_iphone,
                  color: Colors.orange,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'AirPods gestures',
                  subtitle:
                      'Spotify-specific gesture hooks are not available in the standalone player',
                  icon: Icons.headphones,
                  color: Colors.cyan,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'Listening stats',
                  subtitle: 'Listening history, summaries and Rewind',
                  icon: Icons.bar_chart,
                  color: Colors.blue,
                  page: const ListeningStatisticsScreen(),
                  showDivider: false,
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: 'DEVICE & SYSTEM'),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                _entry(
                  context,
                  title: 'Lock screen',
                  subtitle:
                      'iOS lock-screen media controls work natively; there is no separate Vitrine-style page.',
                  icon: Icons.lock,
                  color: Colors.lightBlue,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'Vibrations',
                  subtitle: 'Music Haptics and playback feedback',
                  icon: Icons.waves,
                  color: Colors.green,
                  page: const PlaybackSettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Premium, ads & privacy',
                  subtitle:
                      'Spotify Premium and ad-removal hooks do not apply to this standalone app',
                  icon: Icons.shield,
                  color: Colors.blue,
                  page: null,
                  showDivider: false,
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: 'ADVANCED'),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                _entry(
                  context,
                  title: 'Labs',
                  subtitle:
                      'No Vitrine-compatible Labs panel exists in SpotiFLAC yet',
                  icon: Icons.science,
                  color: Colors.green,
                  page: null,
                ),
                _entry(
                  context,
                  title: 'All flags',
                  subtitle:
                      'Spotify remote-config flags are not part of this app',
                  icon: Icons.flag,
                  color: Colors.orange,
                  page: null,
                  showDivider: false,
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: 'APP'),
          ),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                _entry(
                  context,
                  title: 'Extensions',
                  subtitle: 'Download, lyrics and metadata providers',
                  icon: Icons.extension,
                  color: Colors.teal,
                  page: const ExtensionsPage(),
                ),
                _entry(
                  context,
                  title: 'App settings',
                  subtitle: 'Updates, data, logging and diagnostics',
                  icon: Icons.tune,
                  color: Colors.blueGrey,
                  page: const AppSettingsPage(),
                ),
                _entry(
                  context,
                  title: 'Mod',
                  subtitle:
                      'SpotiFLAC version, licenses and project information',
                  icon: Icons.info,
                  color: Colors.grey,
                  page: const AboutPage(),
                  showDivider: false,
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}

class _ModFeatureRow extends StatelessWidget {
  const _ModFeatureRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.enabled = true,
    this.onTap,
    this.showDivider = true,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool enabled;
  final VoidCallback? onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = enabled ? scheme.onSurface : scheme.onSurfaceVariant;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: enabled,
          enabled: enabled,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Icon(icon, size: 19, color: Colors.white),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                              color: foreground,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (enabled)
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            indent: 64,
            endIndent: 16,
            color: scheme.outlineVariant.withValues(alpha: 0.65),
          ),
      ],
    );
  }
}
