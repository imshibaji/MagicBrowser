import 'dart:ui';

import 'package:flutter/material.dart';

import '../config/app_meta.dart';
import '../services/browser_storage_service.dart';

class NewTabPage extends StatelessWidget {
  final bool isIncognito;
  final bool isDesktop;
  final int totalBlockedAds;
  final bool adBlockEnabled;
  final List<BookmarkItem> bookmarks;
  final ValueChanged<String> onSearchOrNavigate;
  final VoidCallback onAddShortcut;
  final VoidCallback onToggleShields;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenConverter;
  final VoidCallback onOpenIncognito;
  final VoidCallback onOpenSettings;

  const NewTabPage({
    super.key,
    required this.isIncognito,
    required this.isDesktop,
    required this.totalBlockedAds,
    required this.adBlockEnabled,
    required this.bookmarks,
    required this.onSearchOrNavigate,
    required this.onAddShortcut,
    required this.onToggleShields,
    required this.onOpenDownloads,
    required this.onOpenConverter,
    required this.onOpenIncognito,
    required this.onOpenSettings,
  });

  static const List<Map<String, String>> _defaultShortcuts = [
    {'title': 'YouTube', 'url': 'https://www.youtube.com'},
    {'title': 'GitHub', 'url': 'https://github.com'},
    {'title': 'Brave Search', 'url': 'https://search.brave.com'},
  ];

  String _formatBandwidth(int blocked) {
    final mb = blocked * 0.045;
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)} GB';
    return '${mb.toStringAsFixed(1)} MB';
  }

  String _formatTimeSaved(int blocked) {
    final seconds = (blocked * 0.05).round();
    if (seconds >= 60) {
      final mins = (seconds / 60).round();
      return '$mins min';
    }
    return '${seconds}s';
  }

  @override
  Widget build(BuildContext context) {
    final shortcuts = bookmarks.isNotEmpty
        ? bookmarks.take(isDesktop ? 5 : 4).toList()
        : _defaultShortcuts
            .map((e) => BookmarkItem(title: e['title']!, url: e['url']!))
            .toList();

    return Stack(
      fit: StackFit.expand,
      children: [
        // Background scenic wallpaper (or moody dark theme for Incognito)
        if (isIncognito)
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF1A1426),
                  Color(0xFF281E3B),
                  Color(0xFF14101E),
                ],
              ),
            ),
          )
        else ...[
          Image.asset(
            'assets/images/ntp_wallpaper.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF2C5364), Color(0xFF203A43), Color(0xFF0F2027)],
                ),
              ),
            ),
          ),
          // Soft bottom scrim so frosted stats cards stay ultra-readable
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.12),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.45),
                ],
              ),
            ),
          ),
        ],

        // Foreground NTP content
        SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: isDesktop ? 36 : 16,
                  vertical: isDesktop ? 28 : 20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - (isDesktop ? 56 : 40))
                        .clamp(0.0, double.infinity),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Top / Upper Center: Incognito badge, Shortcuts, Floating Search Bar
                      Column(
                        children: [
                          SizedBox(height: isDesktop ? 42 : 24),
                          if (isIncognito) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.deepPurple.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: Colors.deepPurpleAccent
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.privacy_tip,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Private Tab • History & cookies not saved',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 28),
                          ],

                          // Shortcuts row (Top Sites)
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: isDesktop ? 22 : 16,
                            runSpacing: 14,
                            children: [
                              ...shortcuts.map(
                                (item) => _ShortcutTile(
                                  title: item.title,
                                  url: item.url,
                                  onTap: () => onSearchOrNavigate(item.url),
                                ),
                              ),
                              _AddShortcutTile(onTap: onAddShortcut),
                            ],
                          ),

                          SizedBox(height: isDesktop ? 32 : 24),

                          // Floating White Rounded Search Pill (Brave NTP style)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: _FloatingSearchBar(
                              isIncognito: isIncognito,
                              onSubmitted: onSearchOrNavigate,
                            ),
                          ),
                        ],
                      ),

                      SizedBox(height: isDesktop ? 48 : 32),

                      // Bottom Frosted Dark Glass Dashboard Cards
                      if (isDesktop)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              flex: 3,
                              child: _StatsGlassCard(
                                blockedAds: totalBlockedAds,
                                bandwidthText: _formatBandwidth(totalBlockedAds),
                                timeSavedText: _formatTimeSaved(totalBlockedAds),
                                adBlockEnabled: adBlockEnabled,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              flex: 3,
                              child: _MediaHubGlassCard(
                                onOpenDownloads: onOpenDownloads,
                                onOpenConverter: onOpenConverter,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              flex: 3,
                              child: _PrivacyShieldGlassCard(
                                adBlockEnabled: adBlockEnabled,
                                onToggleShields: onToggleShields,
                                onOpenIncognito: onOpenIncognito,
                                onOpenSettings: onOpenSettings,
                              ),
                            ),
                          ],
                        )
                      else
                        Column(
                          children: [
                            _StatsGlassCard(
                              blockedAds: totalBlockedAds,
                              bandwidthText: _formatBandwidth(totalBlockedAds),
                              timeSavedText: _formatTimeSaved(totalBlockedAds),
                              adBlockEnabled: adBlockEnabled,
                            ),
                            const SizedBox(height: 10),
                            _MediaHubGlassCard(
                              onOpenDownloads: onOpenDownloads,
                              onOpenConverter: onOpenConverter,
                            ),
                            const SizedBox(height: 10),
                            _PrivacyShieldGlassCard(
                              adBlockEnabled: adBlockEnabled,
                              onToggleShields: onToggleShields,
                              onOpenIncognito: onOpenIncognito,
                              onOpenSettings: onOpenSettings,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FloatingSearchBar extends StatefulWidget {
  final bool isIncognito;
  final ValueChanged<String> onSubmitted;

  const _FloatingSearchBar({
    required this.isIncognito,
    required this.onSubmitted,
  });

  @override
  State<_FloatingSearchBar> createState() => _FloatingSearchBarState();
}

class _FloatingSearchBarState extends State<_FloatingSearchBar> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _controller.text.trim();
    if (val.isNotEmpty) {
      widget.onSubmitted(val);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: widget.isIncognito
            ? const Color(0xFF2D2442).withValues(alpha: 0.94)
            : Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset(
              'assets/icon/magic_browser_icon.png',
              width: 22,
              height: 22,
              errorBuilder: (_, __, ___) => Icon(
                Icons.shield,
                size: 20,
                color: widget.isIncognito
                    ? Colors.deepPurpleAccent
                    : const Color(0xFFFF5500),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submit(),
              style: TextStyle(
                fontSize: 14.5,
                color: widget.isIncognito ? Colors.white : Colors.black87,
              ),
              decoration: InputDecoration(
                hintText: widget.isIncognito
                    ? 'Search privately...'
                    : 'Ask anything, find anything...',
                hintStyle: TextStyle(
                  color: widget.isIncognito
                      ? Colors.white60
                      : Colors.black45,
                  fontSize: 14.5,
                ),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Search',
            icon: Icon(
              Icons.search,
              size: 20,
              color: widget.isIncognito ? Colors.white70 : Colors.black54,
            ),
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  final String title;
  final String url;
  final VoidCallback onTap;

  const _ShortcutTile({
    required this.title,
    required this.url,
    required this.onTap,
  });

  Color _accentForUrl(String u) {
    final lower = u.toLowerCase();
    if (lower.contains('youtube')) return const Color(0xFFFF0000);
    if (lower.contains('github')) return const Color(0xFF24292F);
    if (lower.contains('brave')) return const Color(0xFFFF5500);
    if (lower.contains('google')) return const Color(0xFF4285F4);
    return const Color(0xFF5C6BC0);
  }

  IconData _iconForUrl(String u) {
    final lower = u.toLowerCase();
    if (lower.contains('youtube')) return Icons.play_arrow_rounded;
    if (lower.contains('github')) return Icons.code_rounded;
    if (lower.contains('brave')) return Icons.shield_rounded;
    if (lower.contains('google')) return Icons.search_rounded;
    return Icons.public_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final label = title.trim().isEmpty ? 'Site' : title.trim();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Icon(
                    _iconForUrl(url),
                    color: _accentForUrl(url),
                    size: 28,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                shadows: [
                  Shadow(
                    color: Colors.black54,
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddShortcutTile extends StatelessWidget {
  final VoidCallback onTap;

  const _AddShortcutTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Add site',
              maxLines: 1,
              style: TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                shadows: [
                  Shadow(color: Colors.black54, blurRadius: 6),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  final Widget child;

  const _GlassCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF14161A).withValues(alpha: 0.68),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _StatsGlassCard extends StatelessWidget {
  final int blockedAds;
  final String bandwidthText;
  final String timeSavedText;
  final bool adBlockEnabled;

  const _StatsGlassCard({
    required this.blockedAds,
    required this.bandwidthText,
    required this.timeSavedText,
    required this.adBlockEnabled,
  });

  @override
  Widget build(BuildContext context) {
    return _GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text(
                'STATS',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                ),
              ),
              const Spacer(),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: adBlockEnabled ? Colors.greenAccent : Colors.grey,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _StatMetric(
                value: '$blockedAds',
                label: 'Trackers & ads\nblocked',
                valueColor: const Color(0xFFFF7A59),
              ),
              _StatMetric(
                value: bandwidthText,
                label: 'Bandwidth\nsaved',
                valueColor: const Color(0xFF9EA7FF),
              ),
              _StatMetric(
                value: timeSavedText,
                label: 'Time\nsaved',
                valueColor: Colors.white,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatMetric extends StatelessWidget {
  final String value;
  final String label;
  final Color valueColor;

  const _StatMetric({
    required this.value,
    required this.label,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white60,
            fontSize: 10.5,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}

class _MediaHubGlassCard extends StatelessWidget {
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenConverter;

  const _MediaHubGlassCard({
    required this.onOpenDownloads,
    required this.onOpenConverter,
  });

  @override
  Widget build(BuildContext context) {
    return _GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'MEDIA & DOWNLOADS',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFFFF5500),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.video_library_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Download & convert videos up to 4K',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _GlassActionButton(
                  label: 'Downloads',
                  icon: Icons.download_rounded,
                  onTap: onOpenDownloads,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _GlassActionButton(
                  label: '4K Converter',
                  icon: Icons.high_quality_rounded,
                  onTap: onOpenConverter,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PrivacyShieldGlassCard extends StatelessWidget {
  final bool adBlockEnabled;
  final VoidCallback onToggleShields;
  final VoidCallback onOpenIncognito;
  final VoidCallback onOpenSettings;

  const _PrivacyShieldGlassCard({
    required this.adBlockEnabled,
    required this.onToggleShields,
    required this.onOpenIncognito,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    return _GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text(
                'MAGIC SHIELD',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                ),
              ),
              const Spacer(),
              Text(
                AppMeta.fullVersion,
                style: const TextStyle(color: Colors.white38, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  adBlockEnabled
                      ? 'Ads, trackers & popups blocked across tabs.'
                      : 'Shields paused. Tap to restore protection.',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Switch.adaptive(
                value: adBlockEnabled,
                onChanged: (_) => onToggleShields(),
                activeTrackColor: const Color(0xFFFF5500),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _GlassActionButton(
                  label: 'Private Tab',
                  icon: Icons.privacy_tip_outlined,
                  onTap: onOpenIncognito,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _GlassActionButton(
                  label: 'Settings',
                  icon: Icons.settings_outlined,
                  onTap: onOpenSettings,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GlassActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _GlassActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: Colors.white),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
