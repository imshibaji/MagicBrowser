part of '../new_tab_page.dart';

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
  final VoidCallback? onOpenEditor;

  const _MediaHubGlassCard({
    required this.onOpenDownloads,
    required this.onOpenConverter,
    this.onOpenEditor,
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
                  label: 'Convert',
                  icon: Icons.high_quality_rounded,
                  onTap: onOpenConverter,
                ),
              ),
              if (onOpenEditor != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _GlassActionButton(
                    label: 'Edit',
                    icon: Icons.content_cut_rounded,
                    onTap: onOpenEditor!,
                  ),
                ),
              ],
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
