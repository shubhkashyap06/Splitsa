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
import '../../../core/utils/split_amount.dart';
import '../../../data/local/database.dart';
import '../../../data/local/local_streams.dart';
import '../../../data/remote/session.dart';
import '../../../shared/widgets/avatar_widget.dart';
import '../../../shared/widgets/icon_badge.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/potli_face.dart';
import '../../../shared/widgets/sheets.dart';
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
      'Hi, I’m Potli. Tell me what you spent, or ask how your month is '
      'going.',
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
      height: height * 0.94,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: AppColors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      'Tell Potli',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.titleSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: _speak ? 'Mute replies' : 'Read replies aloud',
                    onPressed: () {
                      setState(() => _speak = !_speak);
                      if (!_speak) _stopTts();
                    },
                    icon: Icon(
                      _speak ? Icons.volume_up_outlined : Icons.volume_off,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            PotliFace(size: 84, listening: _listening),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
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
                    )
                  else
                    _Suggestions(
                      onAsk: _submit,
                      onImport: _openImport,
                      onManual: _openFullForm,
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

class _Suggestions extends StatelessWidget {
  const _Suggestions({
    required this.onAsk,
    required this.onImport,
    required this.onManual,
  });
  final void Function([String?]) onAsk;
  final VoidCallback onImport;
  final void Function(ExpenseType) onManual;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, VoidCallback onTap, [IconData? icon]) =>
        ActionChip(
          avatar: icon == null
              ? null
              : Icon(icon, size: 16, color: AppColors.textPrimary),
          label: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textPrimary,
              fontFamily: AppTextStyles.family(FontWeight.w700),
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: onTap,
          backgroundColor: AppColors.card,
          side: BorderSide(color: AppColors.cardBorder, width: 1.3),
          shape: const StadiumBorder(),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.md),
        Text('You can say', style: AppTextStyles.bodySemibold),
        const SizedBox(height: 6),
        Wrap(
          spacing: 7,
          runSpacing: 2,
          children: [
            chip('Chai 20', () => onAsk('Chai 20')),
            chip('How much is left?', () => onAsk('How much is left?')),
            chip('Who owes me?', () => onAsk('Who owes me?')),
            chip('What else?', () => onAsk('help')),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Or do it by hand', style: AppTextStyles.bodySemibold),
        const SizedBox(height: 6),
        Wrap(
          spacing: 7,
          runSpacing: 2,
          children: [
            chip(
              'Split a bill',
              () => onManual(ExpenseType.split),
              Icons.group_outlined,
            ),
            chip(
              'Just for me',
              () => onManual(ExpenseType.personal),
              Icons.person_outline,
            ),
            chip('Bank messages', onImport, Icons.sms_outlined),
          ],
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg});
  final _Msg msg;

  @override
  Widget build(BuildContext context) {
    final mine = msg.fromUser;
    const round = Radius.circular(20);
    const tail = Radius.circular(4);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        decoration: BoxDecoration(
          color: mine ? AppColors.btn : AppColors.fog,
          borderRadius: BorderRadius.only(
            topLeft: round,
            topRight: round,
            bottomLeft: mine ? round : tail,
            bottomRight: mine ? tail : round,
          ),
        ),
        child: Text(
          msg.text,
          style: AppTextStyles.bodyLarge.copyWith(
            height: 1.3,
            color: mine ? AppColors.onBtn : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// What the assistant understood. An expense shows as a plain summary first;
/// "Change" opens the same details as editable fields.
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
  bool _editing = false;

  static String _rupees(int paise) =>
      paise % 100 == 0 ? '${paise ~/ 100}' : (paise / 100).toStringAsFixed(2);

  @override
  void didUpdateWidget(_DraftCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.draft, widget.draft)) {
      _amount.text = _rupees(widget.draft.amountPaise);
      _desc.text = widget.draft.description;
      _editing = false;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _desc.dispose();
    super.dispose();
  }

  String get _title => switch (widget.draft.action) {
    AssistantAction.addPersonal => 'Just for you',
    AssistantAction.addSplit => 'Split a bill',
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

    // Nothing missing: show the summary. Otherwise go straight to the fields.
    if (d.isExpense && canSave && !_editing && widget.error == null) {
      return _DraftSummary(
        draft: d,
        room: room,
        me: me,
        profiles: profiles,
        onSave: widget.onSave,
        onChange: () => setState(() => _editing = true),
        onCancel: widget.onCancel,
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: AppColors.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_title, style: AppTextStyles.titleSmall),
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
            Text('Room', style: AppTextStyles.labelSmall),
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
              Text('Who paid', style: AppTextStyles.labelSmall),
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
                'Split equally between ${room.memberIds.length}, about '
                '${formatPaise(d.amountPaise ~/ room.memberIds.length)} each. '
                'For other shares, use “Split a bill”.',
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
                    backgroundColor: AppColors.btn,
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

/// "Dinner, ₹900, split four ways" — with the exact amounts that get saved.
class _DraftSummary extends StatelessWidget {
  const _DraftSummary({
    required this.draft,
    required this.room,
    required this.me,
    required this.profiles,
    required this.onSave,
    required this.onChange,
    required this.onCancel,
  });
  final ActionDraft draft;
  final RoomSummary? room;
  final String? me;
  final Map<String, ProfilesTableData> profiles;
  final VoidCallback onSave;
  final VoidCallback onChange;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final split = draft.action == AssistantAction.addSplit ? room : null;
    final payer = draft.payerId ?? me;
    final members = [...?split?.memberIds];
    if (split != null && payer != null && !members.contains(payer)) {
      members.add(payer);
    }
    // Same maths as saving, so what you see is what is stored.
    final shares = members.isEmpty
        ? const <int>[]
        : splitAmount(
            draft.amountPaise,
            members.length,
            members.indexOf(payer ?? ''),
          );
    final title = draft.description.trim().isEmpty
        ? categoryLabel(draft.category)
        : draft.description;

    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      decoration: AppColors.cardDecoration(),
      child: Column(
        children: [
          Row(
            children: [
              IconBadge(icon: categoryIcon(draft.category), sunny: true),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      split == null
                          ? 'Just for you, today'
                          : '${split.room.name}, '
                                '${nameFor(payer ?? '', me, profiles)} paid',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatPaise(draft.amountPaise),
                style: AppTextStyles.titleLarge,
              ),
            ],
          ),
          if (members.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 10,
              children: [
                for (final (i, id) in members.indexed)
                  SizedBox(
                    width: 68,
                    child: Column(
                      children: [
                        SplitsaAvatar(
                          name: profiles[id]?.displayName ?? '?',
                          tone: toneFor(id),
                          size: 36,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nameFor(id, me, profiles).split(' ').first,
                          style: AppTextStyles.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                        FittedBox(
                          child: Text(
                            formatPaise(shares[i]),
                            style: AppTextStyles.bodySemibold,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: PillButton(label: 'Save', onPressed: onSave),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinePillButton(label: 'Change', onPressed: onChange),
              ),
            ],
          ),
          TextButton(
            onPressed: onCancel,
            child: Text('Don’t save', style: AppTextStyles.bodySmall),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.send,
              onSubmitted: (v) => onSend(v),
              style: AppTextStyles.bodyLarge,
              decoration: InputDecoration(
                hintText: listening ? 'Listening…' : 'Or type it here',
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(100),
                  borderSide: BorderSide(
                    color: AppColors.cardBorder,
                    width: 1.3,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(100),
                  borderSide: BorderSide(
                    color: AppColors.textPrimary,
                    width: 2,
                  ),
                ),
                suffixIcon: IconButton(
                  tooltip: 'Send',
                  icon: Icon(Icons.arrow_upward, color: AppColors.textPrimary),
                  onPressed: () => onSend(),
                ),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Semantics(
            button: true,
            label: listening ? 'Stop listening' : 'Speak',
            child: PressSpring(
              onTap: onMic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: listening ? AppColors.ink : AppColors.sun,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: listening ? AppColors.sun : AppColors.ink,
                    width: listening ? 3 : 1.3,
                  ),
                ),
                child: Icon(
                  listening ? Icons.stop_rounded : Icons.mic_none_rounded,
                  color: listening ? AppColors.sun : AppColors.ink,
                  size: 26,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
