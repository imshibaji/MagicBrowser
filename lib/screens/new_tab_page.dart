import 'dart:ui';

import 'package:flutter/material.dart';

import '../config/app_meta.dart';
import '../services/browser_storage_service.dart';

part 'new_tab/new_tab_widgets.dart';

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
  final VoidCallback? onOpenEditor;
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
    this.onOpenEditor,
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
                                onOpenEditor: onOpenEditor,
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
                              onOpenEditor: onOpenEditor,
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
