import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/motion/motion.dart';
import '../../../core/theme/app_look.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/widgets/fade_slide_in.dart';
import '../../../core/widgets/logo_mark.dart';
import '../../account/models/user_profile.dart';
import '../../account/screens/change_password_screen.dart';
import '../../account/screens/delete_account_screen.dart';
import '../../account/screens/profile_screen.dart';
import '../../account/services/profile_store.dart';
import '../../account/widgets/avatar_image.dart';
import '../../applock/widgets/app_lock_settings_tile.dart';
import '../../auth/services/auth_service.dart';
import '../../backup/screens/backup_screen.dart';
import '../../consent/services/consent_service.dart';
import '../../exercises/screens/exercise_progress_screen.dart';
import '../../consent/widgets/consent_sheet.dart';
import '../../insights/screens/pattern_tracker_screen.dart';
import '../../learn/learn_screen.dart';
import '../../reminders/widgets/reminder_settings_tile.dart';
import '../../safety/support_info.dart';
import '../../widget/widget_bridge.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, required this.onSignedOut});

  final VoidCallback onSignedOut;

  Future<void> _signOut() async {
    ConsentService.instance.clear();
    ProfileStore.instance.clear();
    await WidgetBridge.instance.clear();
    await AuthService.instance.logout();
    onSignedOut();
  }

  /// A bottom sheet with a title and some content.
  void _showSheet(BuildContext context, String title, List<Widget> children) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              Text(title, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        ),
      ),
    );
  }

  Widget _para(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(t, style: const TextStyle(height: 1.4)),
      );

  void _privacy(BuildContext context) => _showSheet(context, 'Privacy summary', [
        _para('Your journal text stays on this phone, in an encrypted database.'),
        _para('The MindPal server keeps your account, sign-in tokens, consent '
            'records and simple counts. It does not keep your journal text.'),
        _para('If you turn on backup, your data is encrypted on this phone before it '
            'is uploaded. The server stores a file it cannot read. Only your '
            'passphrase or recovery key opens it, and MindPal cannot reset them.'),
        _para('With Cloud AI, the entry you choose to reflect on is sent to an AI '
            'service to write the reflection. A safety check runs on your phone '
            'first, and you can withdraw permission at any time.'),
        _para('On this phone mode keeps the entry on the phone and does not use '
            'the cloud.'),
        _para('If you delete your account, your server data is removed within 7 '
            'days and the journal on this phone is erased straight away.'),
        _para('MindPal is a self-help reflection tool. It is not therapy, a '
            'diagnosis, or an emergency service.'),
      ]);

  void _about(BuildContext context) => _showSheet(context, 'About MindPal', [
        const Center(child: LogoMark(size: 76)),
        const SizedBox(height: 12),
        Center(
          child: Text('MindPal',
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800)),
        ),
        Center(
          child: Text(
            'Your calm space for daily reflection',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 16),
        _para('MindPal is an AI-assisted mood journal. It helps you write down '
            'how your day felt, notice unhelpful thinking patterns, and try a '
            'kinder point of view with gentle CBT-style reflections.'),
        const _AboutHeading('What you can do'),
        const _AboutFeature(Symbols.edit_note_rounded, 'Write a daily journal and track your mood'),
        const _AboutFeature(Symbols.psychology_alt_rounded, 'Get a CBT-style reflection on your thoughts'),
        const _AboutFeature(Symbols.self_improvement_rounded, 'Try guided exercises, from breathing to thought sorting'),
        const _AboutFeature(Symbols.insights_rounded, 'Search your history and see mood patterns over time'),
        const _AboutFeature(Symbols.lock_rounded, 'Keep entries private, encrypted on your phone'),
        const _AboutHeading('Important'),
        _para('MindPal is a self-help tool. It is not therapy, a diagnosis or '
            'medical advice. If you are struggling, please talk to someone you '
            'trust or a mental health service.'),
        const _AboutHeading('Built at'),
        const _AboutLogoCard(
          asset: 'assets/brand/ptut_logo.png',
          title: 'Punjab Tianjin University of Technology',
          body: 'Lahore, Pakistan. Final-year project, BS Software '
              'Engineering Technology.',
        ),
        const SizedBox(height: 10),
        const _AboutLogoCard(
          asset: 'assets/brand/astc_logo.png',
          title: 'Academic Support & Training Center (ASTC)',
          body: 'ASTC offers hands-on technical training and modern project '
              'labs at PTUT, where students build practical skills, write real '
              'code and gain job-ready experience.',
        ),
        const _AboutHeading('Project team'),
        const _AboutFact('Developer', 'Syeda Malaika Fatima (24-ST-063)'),
        const _AboutFact('Advisor', 'Dr. Zaigham Mushtaq'),
        const _AboutFact('Project ID', 'PTUT-PRJ-056'),
      ]);

  void _help(BuildContext context) => _showSheet(context, 'Help & support', [
        _para('If you are struggling, you deserve support from a real person. '
            'Please talk to someone you trust, or contact a mental health '
            'service.'),
        for (final h in kHelplines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Symbols.favorite_rounded),
                title: Text(h.name),
                subtitle: SelectableText(h.number,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        _para('If you are in immediate danger, contact your local emergency '
            'services right away.'),
      ]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final current = ref.watch(themeControllerProvider);
    final themeName = current == ThemeChoice.system
        ? 'System'
        : AppPalette.all.firstWhere((p) => p.id == current.name,
            orElse: () => AppPalette.lavenderDream).name;

    void open(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, AppTokens.space24),
        children: [
          const FadeSlideIn(child: _ProfileHeader()),
          const _SectionLabel('Preferences'),
          _MenuGroup(children: [
            _MenuRow(
              icon: Symbols.palette_rounded,
              title: 'Appearance',
              subtitle: '$themeName theme, motion',
              onTap: () => open(const _AppearancePage()),
            ),
            _MenuRow(
              icon: Symbols.notifications_rounded,
              title: 'Notifications',
              subtitle: 'Daily reminder and daily thought',
              onTap: () => open(const _NotificationsPage()),
            ),
          ]),
          const _SectionLabel('Privacy and security'),
          _MenuGroup(children: [
            _MenuRow(
              icon: Symbols.lock_rounded,
              title: 'App lock and AI consent',
              subtitle: 'PIN, fingerprint, and AI permission',
              onTap: () => open(const _PrivacyPage()),
            ),
            _MenuRow(
              icon: Symbols.cloud_sync_rounded,
              title: 'Backup and restore',
              subtitle: 'Keep your journal safe on a new phone',
              onTap: () => open(const BackupScreen()),
            ),
            _MenuRow(
              icon: Symbols.privacy_tip_rounded,
              title: 'Privacy summary',
              subtitle: 'What stays on your phone',
              onTap: () => _privacy(context),
            ),
          ]),
          const _SectionLabel('Explore'),
          _MenuGroup(children: [
            _MenuRow(
              icon: Symbols.menu_book_rounded,
              title: 'Learn',
              subtitle: 'Short reads on mindfulness, offline',
              onTap: () => open(const LearnScreen()),
            ),
            _MenuRow(
              icon: Symbols.pattern_rounded,
              title: 'Thinking patterns',
              subtitle: 'Patterns that show up in your reflections',
              onTap: () => open(const PatternTrackerScreen()),
            ),
            _MenuRow(
              icon: Symbols.self_improvement_rounded,
              title: 'Exercise answers',
              subtitle: 'What you wrote in exercises',
              onTap: () => open(const ExerciseProgressScreen()),
            ),
          ]),
          const _SectionLabel('Help'),
          _MenuGroup(children: [
            _MenuRow(
              icon: Symbols.help_rounded,
              title: 'Help and support',
              onTap: () => _help(context),
            ),
            _MenuRow(
              icon: Symbols.info_rounded,
              title: 'About MindPal',
              onTap: () => _about(context),
            ),
          ]),
          const _SectionLabel('Account'),
          _MenuGroup(children: [
            _MenuRow(
              icon: Symbols.password_rounded,
              title: 'Change password',
              onTap: () => open(const ChangePasswordScreen()),
            ),
            _MenuRow(
              icon: Symbols.logout_rounded,
              title: 'Sign out',
              onTap: _signOut,
            ),
          ]),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: Icon(Symbols.delete_forever_rounded, color: scheme.error),
              title: Text('Delete account', style: TextStyle(color: scheme.error)),
              subtitle: const Text('Remove your account and all your data'),
              onTap: () => open(DeleteAccountScreen(onSignedOut: onSignedOut)),
            ),
          ),
        ],
      ),
    );
  }
}

/// A card holding several rows with thin dividers between them.
class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 64,
                color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.25),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One row of a menu group: icon in a soft circle, a title, an optional
/// one-line hint and a chevron.
class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.title, required this.onTap, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: 20, color: scheme.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (subtitle != null)
                    Text(subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            Icon(Symbols.chevron_right_rounded, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// A page opened from the Settings menu: a title and a list of content.
class _SubPage extends StatelessWidget {
  const _SubPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, AppTokens.space24),
        children: children,
      ),
    );
  }
}

class _AppearancePage extends ConsumerWidget {
  const _AppearancePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final current = ref.watch(themeControllerProvider);
    final controller = ref.read(themeControllerProvider.notifier);

    final options = <_ThemeOption>[
      for (final p in AppPalette.all)
        _ThemeOption(
          choice: ThemeChoice.values.firstWhere((c) => c.name == p.id),
          label: p.name,
          palettes: [p],
        ),
      _ThemeOption(
        choice: ThemeChoice.system,
        label: 'System',
        palettes: [AppPalette.lavenderDream, AppPalette.midnightLavender],
      ),
    ];

    return _SubPage(
      title: 'Appearance',
      children: [
        const _SectionLabel('Theme'),
        for (final o in options)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ThemeTile(
              option: o,
              selected: current == o.choice,
              onTap: () => controller.select(o.choice),
            ),
          ),
        const _SectionLabel('Motion'),
        ValueListenableBuilder<bool>(
          valueListenable: reduceMotionSetting,
          builder: (context, reduced, _) => Card(
            child: SwitchListTile(
              secondary: const Icon(Symbols.slow_motion_video_rounded),
              title: const Text('Reduce motion'),
              subtitle: Text('Fewer animations. Also follows your phone setting.',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              value: reduced,
              onChanged: (v) => Motion.setReduced(v),
            ),
          ),
        ),
      ],
    );
  }
}

class _NotificationsPage extends StatelessWidget {
  const _NotificationsPage();

  @override
  Widget build(BuildContext context) =>
      const _SubPage(title: 'Notifications', children: [ReminderSettingsTile()]);
}

class _PrivacyPage extends StatelessWidget {
  const _PrivacyPage();

  @override
  Widget build(BuildContext context) => const _SubPage(
        title: 'App lock and AI consent',
        children: [
          _SectionLabel('App lock'),
          AppLockSettingsTile(),
          _SectionLabel('AI reflections'),
          _AiConsentTile(),
        ],
      );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }
}

/// Avatar, name and email at the top of Settings; opens the profile.
class _ProfileHeader extends StatefulWidget {
  const _ProfileHeader();

  @override
  State<_ProfileHeader> createState() => _ProfileHeaderState();
}

class _ProfileHeaderState extends State<_ProfileHeader> {
  @override
  void initState() {
    super.initState();
    ProfileStore.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileStore.instance.profile,
      builder: (context, p, _) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
            ProfileStore.instance.refresh();
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (p == null)
                  Container(
                    width: 60,
                    height: 60,
                    decoration:
                        BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
                    child: Icon(Symbols.account_circle_rounded, color: scheme.primary),
                  )
                else
                  AvatarImage(avatarId: p.avatarId, size: 60),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p?.displayName.isNotEmpty == true ? p!.displayName : 'Your profile',
                        style: text.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (p != null)
                        Text(
                          p.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                        ),
                      const SizedBox(height: 2),
                      Text('View profile',
                          style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary)),
                    ],
                  ),
                ),
                Icon(Symbols.chevron_right_rounded, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AiConsentTile extends StatefulWidget {
  const _AiConsentTile();

  @override
  State<_AiConsentTile> createState() => _AiConsentTileState();
}

class _AiConsentTileState extends State<_AiConsentTile> {
  bool? _granted; // null = loading
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final g = await ConsentService.instance.isGranted(refresh: true);
      if (!mounted) return;
      setState(() => _granted = g);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    try {
      if (on) {
        final agreed = await showConsentSheet(context);
        if (agreed) {
          await ConsentService.instance.grant();
          if (mounted) setState(() => _granted = true);
        }
      } else {
        await ConsentService.instance.revoke();
        if (mounted) setState(() => _granted = false);
      }
    } on AuthException catch (e) {
      if (mounted) _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Card(
      child: _error != null
          ? ListTile(
              leading: const Icon(Symbols.refresh_rounded),
              title: const Text('AI reflections'),
              subtitle: Text('$_error Tap to try again.'),
              onTap: _load,
            )
          : SwitchListTile(
              secondary: const Icon(Symbols.shield_lock_rounded),
              title: const Text('AI processing consent'),
              subtitle: Text(
                _granted == true
                    ? 'Entries you reflect on are sent securely to an AI '
                          'service. Turn off to withdraw permission.'
                    : 'Off. Entries are not sent anywhere.',
                style: TextStyle(color: muted),
              ),
              value: _granted ?? false,
              onChanged: (_granted == null || _busy) ? null : _toggle,
            ),
    );
  }
}

class _ThemeOption {
  const _ThemeOption({required this.choice, required this.label, required this.palettes});

  /// The look that goes with the theme (System shows the light one).
  AppLook get look => AppLook.forPalette(palettes.first.id);

  /// What the tile says under the name.
  String get description => choice == ThemeChoice.system
      ? 'Follows your phone: ${look.name} by day, ${AppLook.night.name} at night'
      : '${look.name}. ${look.tagline}';

  final ThemeChoice choice;
  final String label;

  /// One palette for a theme, two (light and dark) for System.
  final List<AppPalette> palettes;
}

/// A tiny drawing of one look in one palette: the background, a card with the
/// look's corners and outline, a button, and the shape of the navigation bar.
class _MiniPreview extends StatelessWidget {
  const _MiniPreview(this.p, this.look);

  final AppPalette p;
  final AppLook look;

  @override
  Widget build(BuildContext context) {
    final cardRadius = (look.cardRadius * 0.45).clamp(2.0, 12.0);
    final BoxDecoration card = switch (look.cardStyle) {
      CardStyle.soft => BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(cardRadius),
          boxShadow: [BoxShadow(color: p.primary.withValues(alpha: 0.25), blurRadius: 6)],
        ),
      CardStyle.paper => BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(cardRadius),
          border: Border.all(color: p.text, width: 1),
        ),
      CardStyle.flat => BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(cardRadius),
          border: Border.all(color: p.text.withValues(alpha: 0.2)),
        ),
      CardStyle.glow => BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(cardRadius),
          border: Border.all(color: p.primary.withValues(alpha: 0.6)),
          boxShadow: [BoxShadow(color: p.primary.withValues(alpha: 0.4), blurRadius: 8)],
        ),
    };
    final btnRadius = look.buttonRadius == null ? 99.0 : (look.buttonRadius! * 0.6);
    final BoxDecoration nav = switch (look.nav) {
      NavStyle.floating => BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [BoxShadow(color: p.primary.withValues(alpha: 0.3), blurRadius: 4)],
        ),
      NavStyle.tabs => BoxDecoration(color: p.surface, border: Border(top: BorderSide(color: p.text))),
      NavStyle.line => BoxDecoration(
          color: p.surface,
          border: Border(top: BorderSide(color: p.text.withValues(alpha: 0.2))),
        ),
      NavStyle.glow => BoxDecoration(
          color: p.surface,
          border: Border(top: BorderSide(color: p.primary.withValues(alpha: 0.6))),
        ),
    };
    final floating = look.nav == NavStyle.floating;

    return Container(
      color: p.background,
      padding: EdgeInsets.fromLTRB(6, 6, 6, floating ? 5 : 0),
      child: Column(
        children: [
          Expanded(
            child: Container(
              decoration: card,
              padding: const EdgeInsets.all(5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 4,
                    decoration: BoxDecoration(
                        color: p.text.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(2)),
                  ),
                  const Spacer(),
                  Container(
                    width: 26,
                    height: 8,
                    decoration: BoxDecoration(
                        color: p.primary, borderRadius: BorderRadius.circular(btnRadius)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 8,
            decoration: nav,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: 6,
                    height: 3,
                    decoration: BoxDecoration(
                        color: i == 0 ? p.primary : p.text.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One choice in the Appearance list: a drawing of the look, the theme name
/// written in the look's own heading font, and a one-line description.
class _ThemeTile extends StatelessWidget {
  const _ThemeTile({required this.option, required this.selected, required this.onTap});

  final _ThemeOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final look = option.look;

    return Semantics(
      button: true,
      selected: selected,
      label: '${option.label} theme',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outline.withValues(alpha: 0.4),
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: option.palettes.length * 58.0,
                    height: 74,
                    child: Row(
                      children: [
                        for (final p in option.palettes)
                          Expanded(child: _MiniPreview(p, AppLook.forPalette(p.id))),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: look.displayFamily,
                          fontSize: 17 * look.displayScale,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        option.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected ? Symbols.check_circle_rounded : Symbols.circle,
                  size: 22,
                  color: selected ? scheme.primary : scheme.outline,
                  fill: selected ? 1 : 0,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A logo with a title and a short description, used on the About sheet.
class _AboutLogoCard extends StatelessWidget {
  const _AboutLogoCard({
    required this.asset,
    required this.title,
    required this.body,
  });

  final String asset;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppLook.of(context).cardRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // White tile, so the logo reads the same in every theme.
          Container(
            width: 60,
            height: 60,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Image.asset(
              asset,
              fit: BoxFit.contain,
              semanticLabel: title,
              errorBuilder: (_, _, _) =>
                  Icon(Symbols.school_rounded, color: scheme.primary),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutHeading extends StatelessWidget {
  const _AboutHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w800,
          color: scheme.primary,
        ),
      ),
    );
  }
}

class _AboutFeature extends StatelessWidget {
  const _AboutFeature(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: scheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(text, style: const TextStyle(height: 1.3)),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutFact extends StatelessWidget {
  const _AboutFact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(label,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ),
        ],
      ),
    );
  }
}