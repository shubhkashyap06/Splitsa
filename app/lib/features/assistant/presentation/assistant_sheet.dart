/// The voice assistant — opened from the raised mic button in the middle of
/// the tab bar. Speak (or type) a task; the assistant shows what it
/// understood as an editable card and only saves when you tap Save.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:go_router/go_router.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../data/local/local_streams.dart';
import '../../../data/remote/session.dart';
import '../../expenses/presentation/add_flow.dart';
import '../../expenses/presentation/widgets/expense_type_sheet.dart';
import '../../pots/application/pot_providers.dart';
import '../../rooms/application/room_providers.dart';
import '../application/assistant_actions.dart';
import '../domain/intent_parser.dart';

/// Speech engine shared across sheet openings (initialise once per run).
final _speech = SpeechToText();
bool? _speechAvailable;

class _Msg {
  const _Msg(this.text, {required this.fromUser});
  final String text;
  final bool fromUser;
}

class AssistantSheet extends ConsumerStatefulWidget {
  const AssistantSheet({super.key, this.autoListen = true});
  final bool autoListen;

  static Future<void> show(BuildContext context, {bool autoListen = true}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: AssistantSheet(autoListen: autoListen),
      ),
    );
  }

  @override
  ConsumerState<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends ConsumerState<AssistantSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _tts = FlutterTts();
  final _messages = <_Msg>[
    const _Msg(
      'Hi! Tap the mic and tell me what you spent, or ask how your month '
      'is going.',
      fromUser: false,
    ),
  ];

  ActionDraft? _draft;
  bool _listening = false;
  bool _speak = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.autoListen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toggleListen());
    }
  }

  @override
  void dispose() {
    if (_listening) _speech.stop();
    _stopTts();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _stopTts() {
    try {
      unawaited(_tts.stop().catchError((_) {}));
    } catch (_) {}
  }

  // ── Voice ────────────────────────────────────────────────────────────────

  Future<bool> _ensureSpeech() async {
    if (_speechAvailable != null) return _speechAvailable!;
    try {
      _speechAvailable = await _speech.initialize(
        onStatus: (s) {
          if (!mounted) return;
          if (s == SpeechToText.doneStatus ||
              s == SpeechToText.notListeningStatus) {
            setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() => _listening = false);
        },
      );
    } catch (_) {
      _speechAvailable = false;
    }
    return _speechAvailable!;
  }

  Future<void> _toggleListen() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    _stopTts();
    final ok = await _ensureSpeech();
    if (!mounted) return;
    if (!ok) {
      _say(
        'Voice isn\'t available here (or mic permission was denied). '
        'You can type instead.',
        speak: false,
      );
      return;
    }
    setState(() {
      _listening = true;
      _error = null;
      _input.clear();
    });
    try {
      await _speech.listen(
        onResult: _onSpeech,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.confirmation,
          pauseFor: const Duration(seconds: 3),
          listenFor: const Duration(seconds: 30),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _listening = false);
    }
  }

  void _onSpeech(SpeechRecognitionResult r) {
    if (!mounted) return;
    setState(() => _input.text = r.recognizedWords);
    if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
      setState(() => _listening = false);
      _submit();
    }
  }

  // ── Conversation ────────────────────────────────────────────────────────

  void _say(String text, {bool speak = true}) {
    setState(() => _messages.add(_Msg(text, fromUser: false)));
    _scrollDown();
    if (speak && _speak) {
      try {
        unawaited(_tts.speak(text).catchError((_) {}));
      } catch (_) {}
    }
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _submit([String? text]) {
    final t = (text ?? _input.text).trim();
    if (t.isEmpty) return;
    _input.clear();
    setState(() {
      _messages.add(_Msg(t, fromUser: true));
      _draft = null;
      _error = null;
    });
    final reply = respondTo(ref, t);
    _say(reply.say);
    if (reply.draft != null) setState(() => _draft = reply.draft);
    if (reply.openImport) _openImport();
  }

  void _openImport() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push('/messages');
  }

  Future<void> _save() async {
    final d = _draft;
    if (d == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final done = await commitDraft(ref, d);
      if (!mounted) return;
      setState(() => _draft = null);
      _say(done);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openFullForm(ExpenseType type) {
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();
    startAddFlow(
      root,
      ref,
      quickAddType: type == ExpenseType.personal ? 'personal' : 'split',
    );
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Container(
      height: height * 0.86,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.md),
            Container(
              width: 40,
              height: 6,
              decoration: BoxDecoration(
                color: AppColors.textPrimary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(100),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.md,
                AppSpacing.md,
                0,
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, color: AppColors.jade, size: 20),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text('Assistant', style: AppTextStyles.titleMedium),
                  ),
                  IconButton(
                    tooltip: _speak ? 'Mute replies' : 'Read replies aloud',
                    onPressed: () {
                      setState(() => _speak = !_speak);
                      if (!_speak) _stopTts();
                    },
                    icon: Icon(
                      _speak ? Icons.volume_up_rounded : Icons.volume_off,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            _QuickActions(
              onAsk: _submit,
              onImport: _openImport,
              onManual: _openFullForm,
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xl,
                  vertical: AppSpacing.md,
                ),
                children: [
                  for (final m in _messages) _Bubble(msg: m),
                  if (_draft != null)
                    _DraftCard(
                      draft: _draft!,
                      saving: _saving,
                      error: _error,
                      onChanged: () => setState(() {}),
                      onSave: _save,
                      onCancel: () => setState(() {
                        _draft = null;
                        _error = null;
                      }),
                    ),
                ],
              ),
            ),
            _InputBar(
              controller: _input,
              listening: _listening,
              onMic: _toggleListen,
              onSend: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Pieces ─────────────────────────────────────────────────────────────────

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.onAsk,
    required this.onImport,
    required this.onManual,
  });
  final void Function([String?]) onAsk;
  final VoidCallback onImport;
  final void Function(ExpenseType) onManual;

  @override
  Widget build(BuildContext context) {
    Widget chip(IconData icon, String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: ActionChip(
        avatar: Icon(icon, size: 16, color: AppColors.textSecondary),
        label: Text(label, style: AppTextStyles.bodySmall),
        onPressed: onTap,
        backgroundColor: AppColors.textPrimary.withValues(alpha: 0.05),
        side: BorderSide(color: AppColors.textPrimary.withValues(alpha: 0.08)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );

    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        children: [
          chip(
            Icons.group_outlined,
            'Add split',
            () => onManual(ExpenseType.split),
          ),
          chip(
            Icons.account_balance_wallet_outlined,
            'Add personal',
            () => onManual(ExpenseType.personal),
          ),
          chip(Icons.sms_outlined, 'Bank messages', onImport),
          chip(
            Icons.pie_chart_outline,
            'How much left?',
            () => onAsk('How much is left this month?'),
          ),
          chip(Icons.swap_horiz, 'Who owes me?', () => onAsk('Who owes me?')),
          chip(Icons.help_outline, 'Help', () => onAsk('help')),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg});
  final _Msg msg;

  @override
  Widget build(BuildContext context) {
    final mine = msg.fromUser;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        decoration: BoxDecoration(
          color: mine ? AppColors.btn : AppColors.card,
          border: mine ? null : Border.all(color: AppColors.cardBorder),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          msg.text,
          style: AppTextStyles.bodyMedium.copyWith(
            color: mine ? AppColors.onBtn : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// What the assistant understood — every field editable before saving.
class _DraftCard extends ConsumerStatefulWidget {
  const _DraftCard({
    required this.draft,
    required this.saving,
    required this.error,
    required this.onChanged,
    required this.onSave,
    required this.onCancel,
  });
  final ActionDraft draft;
  final bool saving;
  final String? error;
  final VoidCallback onChanged;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  @override
  ConsumerState<_DraftCard> createState() => _DraftCardState();
}

class _DraftCardState extends ConsumerState<_DraftCard> {
  late final _amount = TextEditingController(
    text: _rupees(widget.draft.amountPaise),
  );
  late final _desc = TextEditingController(text: widget.draft.description);

  static String _rupees(int paise) =>
      paise % 100 == 0 ? '${paise ~/ 100}' : (paise / 100).toStringAsFixed(2);

  @override
  void didUpdateWidget(_DraftCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.draft, widget.draft)) {
      _amount.text = _rupees(widget.draft.amountPaise);
      _desc.text = widget.draft.description;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _desc.dispose();
    super.dispose();
  }

  String get _title => switch (widget.draft.action) {
    AssistantAction.addPersonal => 'Personal expense',
    AssistantAction.addSplit => 'Split expense',
    AssistantAction.setBudget => 'Monthly budget',
    AssistantAction.setSalary => 'Monthly salary',
    AssistantAction.addToPot => 'Move to pot',
    _ => 'Confirm',
  };

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final me = ref.watch(currentUserIdProvider);
    final rooms = ref.watch(roomSummariesProvider) ?? const <RoomSummary>[];
    final pots = ref.watch(potViewsProvider) ?? const <PotView>[];
    final profiles = ref.watch(profilesByIdProvider).valueOrNull ?? const {};
    final room = rooms.where((r) => r.room.id == d.roomId).firstOrNull;

    final canSave =
        !widget.saving &&
        d.amountPaise > 0 &&
        (d.action != AssistantAction.addSplit || room != null) &&
        (d.action != AssistantAction.addToPot || d.potId != null);

    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(color: AppColors.jade.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(22),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_title.toUpperCase(), style: AppTextStyles.labelCaps),
          const SizedBox(height: AppSpacing.md),

          // Personal ⇄ split toggle for expenses.
          if (d.isExpense) ...[
            SegmentedButton<AssistantAction>(
              segments: const [
                ButtonSegment(
                  value: AssistantAction.addPersonal,
                  label: Text('Just me'),
                  icon: Icon(Icons.person_outline, size: 16),
                ),
                ButtonSegment(
                  value: AssistantAction.addSplit,
                  label: Text('Split'),
                  icon: Icon(Icons.group_outlined, size: 16),
                ),
              ],
              selected: {d.action},
              showSelectedIcon: false,
              onSelectionChanged: (s) {
                d.action = s.first;
                if (d.action == AssistantAction.addSplit &&
                    d.roomId == null &&
                    rooms.length == 1) {
                  d.roomId = rooms.first.room.id;
                }
                widget.onChanged();
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ],

          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: AppTextStyles.titleMedium,
            decoration: const InputDecoration(
              prefixText: '₹ ',
              labelText: 'Amount',
              isDense: true,
            ),
            onChanged: (v) {
              d.amountPaise = parseRupeesToPaise(v) ?? 0;
              widget.onChanged();
            },
          ),
          if (d.isExpense) ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _desc,
              style: AppTextStyles.bodyMedium,
              decoration: InputDecoration(
                labelText: 'For',
                isDense: true,
                prefixIcon: Icon(categoryIcon(d.category), size: 18),
              ),
              onChanged: (v) => d.description = v,
            ),
          ],

          if (d.action == AssistantAction.addSplit) ...[
            const SizedBox(height: AppSpacing.md),
            Text('ROOM', style: AppTextStyles.labelSmall),
            const SizedBox(height: AppSpacing.xs),
            if (rooms.isEmpty)
              Text(
                'No rooms yet — create one in the Rooms tab.',
                style: AppTextStyles.bodySmall,
              ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final r in rooms)
                  ChoiceChip(
                    label: Text(r.room.name),
                    selected: r.room.id == d.roomId,
                    onSelected: (_) {
                      d.roomId = r.room.id;
                      if (!r.memberIds.contains(d.payerId)) d.payerId = me;
                      widget.onChanged();
                    },
                  ),
              ],
            ),
            if (room != null && room.memberIds.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text('PAID BY', style: AppTextStyles.labelSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final id in room.memberIds)
                    ChoiceChip(
                      label: Text(nameFor(id, me, profiles)),
                      selected: id == (d.payerId ?? me),
                      onSelected: (_) {
                        d.payerId = id;
                        widget.onChanged();
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Split equally between ${room.memberIds.length} — about '
                '${formatPaise(d.amountPaise ~/ room.memberIds.length)} each. '
                'Use "Add split" for custom shares.',
                style: AppTextStyles.bodySmall,
              ),
            ],
          ],

          if (d.action == AssistantAction.addToPot && pots.length > 1) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final p in pots)
                  ChoiceChip(
                    label: Text(p.pot.name),
                    selected: p.pot.id == d.potId,
                    onSelected: (_) {
                      d.potId = p.pot.id;
                      widget.onChanged();
                    },
                  ),
              ],
            ),
          ],

          if (widget.error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              widget.error!,
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.rust),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: widget.saving ? null : widget.onCancel,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: FilledButton(
                  onPressed: canSave ? widget.onSave : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.jade,
                    foregroundColor: AppColors.onBtn,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  child: widget.saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.listening,
    required this.onMic,
    required this.onSend,
  });
  final TextEditingController controller;
  final bool listening;
  final VoidCallback onMic;
  final void Function([String?]) onSend;

  @override
  Widget build(BuildContext context) {
    final tone = listening ? AppColors.rust : AppColors.jade;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The big mic — the centre of the experience.
          Semantics(
            button: true,
            label: listening ? 'Stop listening' : 'Speak',
            child: GestureDetector(
              onTap: onMic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: listening ? 84 : 72,
                height: listening ? 84 : 72,
                decoration: BoxDecoration(
                  color: tone,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: tone.withValues(alpha: 0.4),
                      blurRadius: listening ? 32 : 20,
                      spreadRadius: listening ? 4 : 0,
                    ),
                  ],
                ),
                child: Icon(
                  listening ? Icons.stop_rounded : Icons.mic_rounded,
                  color: AppColors.onBtn,
                  size: 34,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            listening ? 'Listening… tap to stop' : 'Tap to speak',
            style: AppTextStyles.labelSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: controller,
            textInputAction: TextInputAction.send,
            onSubmitted: (v) => onSend(v),
            style: AppTextStyles.bodyMedium,
            decoration: InputDecoration(
              hintText: 'Or type: "spent 250 on lunch"',
              isDense: true,
              filled: true,
              fillColor: AppColors.textPrimary.withValues(alpha: 0.05),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                tooltip: 'Send',
                icon: Icon(Icons.send_rounded, color: AppColors.jade),
                onPressed: () => onSend(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
