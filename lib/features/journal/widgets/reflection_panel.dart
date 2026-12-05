import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/database/database_service.dart';
import '../../../core/entries_changes.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/fade_slide_in.dart';
import '../../auth/services/auth_service.dart';
import '../../exercises/widgets/suggested_exercise_card.dart';
import '../models/thinking_patterns.dart';
import 'followup_chat.dart';
import '../services/reflection_engine.dart';

const _reasons = <String, String>{
  'not_relevant': 'Not relevant',
  'too_generic': 'Too generic',
  'felt_wrong': 'Felt wrong',
  'too_long': 'Too long',
  'other': 'Other',
};

/// Shows the saved reflection of one entry in its five parts and lets the user
/// accept, edit or dismiss a draft (FR-23) and rate it (FR-24). Every
/// reflection is labelled as support, not therapy (FR-22).
class ReflectionPanel extends StatefulWidget {
  const ReflectionPanel({super.key, required this.entryId, this.version = 0});

  final int entryId;

  /// Change this number to make the panel reload (after a new reflection).
  final int version;

  @override
  State<ReflectionPanel> createState() => _ReflectionPanelState();
}

class _ReflectionPanelState extends State<ReflectionPanel> {
  Map<String, dynamic>? _r;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ReflectionPanel old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version || old.entryId != widget.entryId) _load();
  }

  Future<void> _load() async {
    try {
      final r = await DatabaseService.getReflection(widget.entryId);
      if (!mounted) return;
      setState(() {
        _r = r;
        _loaded = true;
      });
      // A rating that could not be sent earlier is sent now, quietly.
      if (r != null &&
          r['rating'] != null &&
          r['rating_sent'] == 0 &&
          r['server_reflection_id'] != null) {
        _send(r['rating'] as String, r['rating_reason'] as String?);
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<bool> _send(String rating, String? reason) async {
    final id = _r?['server_reflection_id'] as String?;
    if (id == null) return false;
    try {
      final res = await AuthService.instance.authorizedPost(
        '/reflections/$id/feedback',
               {'rating': rating, 'reasonCode': ?reason},
      );
      if (res.statusCode == 204 || res.statusCode == 200) {
        await DatabaseService.markRatingSent(widget.entryId);
        return true;
      }
    } catch (_) {}
    return false;
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _accept() async {
    await DatabaseService.acceptReflection(widget.entryId);
    entriesChanged.value++;
    await _load();
    if (mounted) _snack('Reflection saved with your entry.');
  }

  Future<void> _dismiss() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dismiss this reflection?'),
        content: const Text(
            'The draft and any conversation about it will be deleted. Your entry stays.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Dismiss')),
        ],
      ),
    );
    if (ok != true) return;
    await DatabaseService.deleteReflection(widget.entryId);
    entriesChanged.value++;
    await _load();
  }

  Future<void> _edit() async {
    final controller =
        TextEditingController(text: (_r?['reflection_text'] as String?) ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit reflection'),
        content: TextField(
          controller: controller,
          maxLines: 10,
          minLines: 5,
          maxLength: 3000,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    if (text == null || text.isEmpty) return;
    await DatabaseService.editReflection(widget.entryId, text);
    entriesChanged.value++;
    await _load();
  }

  Future<void> _rate(String rating) async {
    String? reason;
    if (rating == 'not_helpful') {
      reason = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('What was wrong? (optional)',
                    style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in _reasons.entries)
                      ActionChip(
                        label: Text(e.value),
                        onPressed: () => Navigator.of(ctx).pop(e.key),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(''),
                    child: const Text('Skip')),
                Text('Only your rating is sent. Your entry text is not.',
                    style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      );
      if (reason == null) return; // closed the sheet: no rating
      if (reason.isEmpty) reason = null;
    }
    await DatabaseService.setReflectionRating(widget.entryId,
        rating: rating, reason: reason);
    await _load();
    final sent = await _send(rating, reason);
    if (!mounted) return;
    _snack(sent || _r?['server_reflection_id'] == null
        ? 'Thanks for your feedback.'
        : 'Thanks. Your rating is saved and will be sent when possible.');
    await _load();
  }

  String _label(String? source) => switch (source) {
        'cloud' => 'AI-generated support, not therapy.',
        'device' => 'AI-generated on this phone. Support, not therapy.',
        'quick' => 'Basic reflection made on this phone. It is not AI and '
            'not therapy.',
        _ => 'Support only, not therapy.',
      };

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final muted = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final r = _r;

    if (r == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No reflection saved for this entry. You can add one with Save & reflect.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final draft = r['status'] == 'draft';
    final edited = r['edited'] == 1;
    final parts = edited ? null : ReflectionParts.decode(r['parts_json'] as String?);
    final rating = r['rating'] as String?;

    // One soft block with a colored bar on the left; blocks fade in one by one.
    Widget block({
      required int index,
      required Color bar,
      required IconData icon,
      required String title,
      required Widget body,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: FadeSlideIn(
          delay: Duration(milliseconds: 160 * index),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 6, color: bar),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(icon, size: 18, color: scheme.primary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(title,
                                    style: text.labelLarge?.copyWith(color: scheme.primary)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          body,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Each part has its own look, so the reflection reads like one short note
    // written for the person, not a stack of identical boxes.
    Widget reveal(int index, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FadeSlideIn(delay: Duration(milliseconds: 90 * index), child: child),
        );

    Widget tinted({required Color tint, required Widget child}) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Color.alphaBlend(tint.withValues(alpha: 0.22), scheme.surface),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: tint.withValues(alpha: 0.45)),
          ),
          child: child,
        );

    Widget label(IconData icon, String title) => Row(
          children: [
            Icon(icon, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: text.labelLarge?.copyWith(
                      color: scheme.primary, fontWeight: FontWeight.w800)),
            ),
          ],
        );

    List<Widget> structured(ReflectionParts p) {
      final name = ThinkingPatterns.nameOf(p.pattern);
      var i = 0;
      return [
        // 1. The opening: large and warm, no box title.
        reveal(
          i++,
          tinted(
            tint: MoodColors.peach,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label(Symbols.favorite_rounded, 'I hear you'),
                const SizedBox(height: 10),
                SelectableText(
                  p.acknowledgement,
                  style: text.titleMedium?.copyWith(height: 1.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
        // 2. A pattern, as a small tag, only when one was found.
        if (name != null)
          reveal(
            i++,
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(Symbols.psychology_alt_rounded, 'A pattern that might be showing up'),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(name,
                          style: TextStyle(
                              fontWeight: FontWeight.w700, color: scheme.onSecondaryContainer)),
                    ),
                    if (p.patternNote != null) ...[
                      const SizedBox(height: 10),
                      SelectableText(p.patternNote!, style: const TextStyle(height: 1.45)),
                    ],
                    const SizedBox(height: 8),
                    Text('Only a suggestion, not a diagnosis.', style: muted),
                  ],
                ),
              ),
            ),
          ),
        // 3. Questions: one list with thin dividers.
        if (p.questions.isNotEmpty)
          reveal(
            i++,
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(Symbols.help_rounded, 'Questions to sit with'),
                    const SizedBox(height: 6),
                    for (var q = 0; q < p.questions.length; q++) ...[
                      if (q > 0)
                        Divider(height: 1, color: scheme.outline.withValues(alpha: 0.25)),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Icon(Symbols.chat_bubble_rounded,
                                  size: 15, color: MoodColors.sky),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SelectableText(p.questions[q],
                                  style: const TextStyle(height: 1.45)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        // 4. The balanced thought: set apart like a quote.
        if (p.balanced.isNotEmpty)
          reveal(
            i++,
            tinted(
              tint: MoodColors.sage,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(Symbols.balance_rounded, 'A more balanced thought'),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Symbols.format_quote_rounded,
                          size: 28, color: scheme.primary.withValues(alpha: 0.6)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SelectableText(
                          p.balanced,
                          style: text.titleMedium?.copyWith(height: 1.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        // 5. One small step, with a filled icon so it reads as the action.
        if (p.nextStep.isNotEmpty)
          reveal(
            i++,
            tinted(
              tint: MoodColors.butter,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                    child: Icon(Symbols.flag_rounded, size: 20, color: scheme.onPrimary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('One small next step',
                            style: text.labelLarge?.copyWith(
                                color: scheme.primary, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        SelectableText(p.nextStep, style: const TextStyle(height: 1.45)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ];
    }

    ButtonStyle rateStyle(bool selected) => OutlinedButton.styleFrom(
          backgroundColor: selected ? scheme.primaryContainer : null,
          side: BorderSide(color: selected ? scheme.primary : scheme.outline),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Text('Your reflection', style: text.titleLarge),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: draft ? scheme.tertiaryContainer : scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  draft ? 'Draft' : (edited ? 'Edited' : 'Saved'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        KeyedSubtree(
          key: ValueKey('reflection-${widget.version}-${widget.entryId}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: parts != null
                ? structured(parts)
                : [
                    block(
                      index: 0,
                      bar: MoodColors.peach,
                      icon: Symbols.psychology_alt_rounded,
                      title: edited ? 'Your edited reflection' : 'Reflection',
                      body: SelectableText(r['reflection_text'] as String),
                    ),
                  ],
          ),
        ),
        if (draft)
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _accept,
                  icon: const Icon(Symbols.check_rounded),
                  label: const Text('Accept'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: _edit, child: const Text('Edit')),
              const SizedBox(width: 4),
              TextButton(onPressed: _dismiss, child: const Text('Dismiss')),
            ],
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _edit,
              icon: const Icon(Symbols.edit_rounded),
              label: const Text('Edit'),
            ),
          ),
        if (draft)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('This draft is kept on your phone until you decide.', style: muted),
          ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Was this reflection helpful?', style: text.titleSmall),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: rateStyle(rating == 'helpful'),
                        onPressed: () => _rate('helpful'),
                        icon: Icon(Symbols.thumb_up_rounded,
                            size: 18, fill: rating == 'helpful' ? 1 : 0),
                        label: const Text('Helpful'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: rateStyle(rating == 'not_helpful'),
                        onPressed: () => _rate('not_helpful'),
                        icon: Icon(Symbols.thumb_down_rounded,
                            size: 18, fill: rating == 'not_helpful' ? 1 : 0),
                        label: const Text('Not helpful'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'If not helpful, you can pick a reason. Your entry text is never sent.',
                  style: muted,
                ),
                if (rating == 'not_helpful' && r['rating_reason'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Reason: ${_reasons[r['rating_reason']] ?? r['rating_reason']}',
                      style: muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        // The follow-up conversation needs the AI, so only AI reflections get it.
        if (r['source'] == 'cloud')
          FollowUpChat(
            key: ValueKey('chat-${widget.entryId}-${r['id']}'),
            entryId: widget.entryId,
            reflectionText: r['reflection_text'] as String,
          ),
        if (!draft)
          SuggestedExerciseCard(
            entryId: widget.entryId,
            patternId: r['thinking_pattern'] as String?,
          ),
        const SizedBox(height: 12),
        // Support, not therapy: always visible (FR-22), as a quiet footnote.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Symbols.info_rounded, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(child: Text(_label(r['source'] as String?), style: muted)),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(Symbols.lock_rounded, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Saved with your entry, encrypted on this phone.', style: muted),
            ),
          ],
        ),
      ],
    );
  }
}
