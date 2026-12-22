/// "Bank messages" — turns bank / UPI SMS into expenses.
///
/// Android: reads the SMS inbox (after the user grants permission), keeps
/// only completed debits/credits from the last 45 days, and lists the ones
/// not yet imported or dismissed. Everywhere: paste any bank message.
///
/// Messages are parsed on the device; only the expense you choose to save
/// is stored (through the normal repositories). Raw SMS text is never saved.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_sms_inbox/flutter_sms_inbox.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../data/local/device_prefs.dart';
import '../../../data/remote/session.dart';
import '../../assistant/application/assistant_actions.dart';
import '../../assistant/domain/intent_parser.dart';
import '../../rooms/application/room_providers.dart';
import '../domain/sms_parser.dart';

const _scanWindow = Duration(days: 45);

class _Found {
  const _Found({
    required this.fingerprint,
    required this.txn,
    required this.date,
    required this.sender,
  });
  final String fingerprint;
  final ParsedTxn txn;
  final DateTime date;
  final String sender;
}

bool get _canReadInbox =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class MessageImportScreen extends ConsumerStatefulWidget {
  const MessageImportScreen({super.key});

  @override
  ConsumerState<MessageImportScreen> createState() =>
      _MessageImportScreenState();
}

class _MessageImportScreenState extends ConsumerState<MessageImportScreen> {
  final _paste = TextEditingController();
  final _found = <_Found>[];
  final _busy = <String>{};
  bool _scanning = false;
  bool _scanned = false;
  String? _notice;

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _scanInbox() async {
    setState(() {
      _scanning = true;
      _notice = null;
    });
    try {
      final status = await Permission.sms.request();
      if (!mounted) return;
      if (!status.isGranted) {
        setState(
          () => _notice = status.isPermanentlyDenied
              ? 'SMS permission is off. Turn it on in Settings › Apps › '
                    'Splitsa › Permissions, or paste a message below.'
              : 'Splitsa needs SMS permission to read bank messages. '
                    'You can also paste a message below.',
        );
        return;
      }
      final messages = await SmsQuery().querySms(
        kinds: [SmsQueryKind.inbox],
        count: 500,
        sort: true,
      );
      final handled = ref.read(handledSmsProvider);
      final cutoff = DateTime.now().subtract(_scanWindow);
      final out = <_Found>[];
      for (final m in messages) {
        final body = m.body;
        final date = m.date;
        if (body == null || date == null || date.isBefore(cutoff)) continue;
        final txn = parseTransactionSms(body);
        if (txn == null) continue;
        final fp =
            '${date.millisecondsSinceEpoch}|${m.address ?? ''}|${txn.amountPaise}';
        if (handled.contains(fp)) continue;
        out.add(
          _Found(
            fingerprint: fp,
            txn: txn,
            date: date,
            sender: m.address ?? '',
          ),
        );
      }
      out.sort((a, b) => b.date.compareTo(a.date));
      if (!mounted) return;
      setState(() {
        _found
          ..clear()
          ..addAll(out);
        _scanned = true;
        _notice = out.isEmpty
            ? 'No new bank transactions in the last 45 days.'
            : null;
      });
    } catch (e) {
      if (mounted) setState(() => _notice = 'Couldn\'t read messages: $e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _readPasted() {
    final text = _paste.text.trim();
    if (text.isEmpty) return;
    final txn = parseTransactionSms(text);
    if (txn == null) {
      setState(
        () => _notice =
            'That doesn\'t look like a completed bank transaction '
            '(OTPs, reminders and offers are skipped).',
      );
      return;
    }
    final fp = 'paste|${text.hashCode}|${txn.amountPaise}';
    setState(() {
      _notice = null;
      _paste.clear();
      _found.removeWhere((f) => f.fingerprint == fp);
      _found.insert(
        0,
        _Found(
          fingerprint: fp,
          txn: txn,
          date: DateTime.now(),
          sender: 'Pasted',
        ),
      );
    });
  }

  Future<void> _done(_Found f, {String? message}) async {
    await ref.read(handledSmsProvider.notifier).mark(f.fingerprint);
    if (!mounted) return;
    setState(() => _found.remove(f));
    if (message != null) _toast(message);
  }

  Future<void> _run(_Found f, Future<String> Function() action) async {
    setState(() => _busy.add(f.fingerprint));
    try {
      final msg = await action();
      await _done(f, message: msg);
    } catch (e) {
      if (mounted) _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busy.remove(f.fingerprint));
    }
  }

  ActionDraft _draftFor(_Found f, AssistantAction action, {String? roomId}) =>
      ActionDraft(
        action: action,
        amountPaise: f.txn.amountPaise,
        description: f.txn.merchant,
        category: f.txn.category,
        roomId: roomId,
        payerId: ref.read(currentUserIdProvider),
      );

  Future<void> _addPersonal(_Found f) => _run(
    f,
    () => commitDraft(ref, _draftFor(f, AssistantAction.addPersonal)),
  );

  Future<void> _addSplit(_Found f) async {
    final rooms = ref.read(roomSummariesProvider) ?? const <RoomSummary>[];
    if (rooms.isEmpty) {
      _toast('Create a room first to split with friends.');
      return;
    }
    final roomId = rooms.length == 1
        ? rooms.first.room.id
        : await _pickRoom(rooms);
    if (roomId == null || !mounted) return;
    await _run(
      f,
      () => commitDraft(
        ref,
        _draftFor(f, AssistantAction.addSplit, roomId: roomId),
      ),
    );
  }

  Future<String?> _pickRoom(List<RoomSummary> rooms) {
    return showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Split in which room?', style: AppTextStyles.titleSmall),
              const SizedBox(height: AppSpacing.md),
              for (final r in rooms)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(r.room.name, style: AppTextStyles.bodySemibold),
                  subtitle: Text(
                    'Equally between ${r.memberIds.length}',
                    style: AppTextStyles.bodySmall,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(ctx).pop(r.room.id),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setSalary(_Found f) => _run(f, () async {
    await ref.read(salaryProvider.notifier).set(f.txn.amountPaise);
    return 'Salary saved as ${formatPaise(f.txn.amountPaise)} a month';
  });

  @override
  Widget build(BuildContext context) {
    final debits = _found.where((f) => f.txn.isDebit).toList();
    final credits = _found.where((f) => !f.txn.isDebit).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Text('Bank messages', style: AppTextStyles.titleSmall),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        children: [
          Text(
            'Turn bank and UPI messages into expenses in one tap. Messages '
            'are read on your phone — only what you add is saved.',
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: AppSpacing.lg),
          if (_canReadInbox)
            FilledButton.icon(
              onPressed: _scanning ? null : _scanInbox,
              icon: _scanning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sms_outlined),
              label: Text(_scanned ? 'Scan again' : 'Scan my SMS inbox'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.jade,
                foregroundColor: AppColors.onBtn,
                minimumSize: const Size.fromHeight(52),
                shape: const StadiumBorder(),
              ),
            )
          else
            Text(
              'Reading the inbox works on Android. Here, paste a message:',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _paste,
            minLines: 2,
            maxLines: 5,
            style: AppTextStyles.bodyMedium,
            decoration: InputDecoration(
              hintText:
                  'Paste a bank SMS, e.g. "Rs.250 debited from A/c XX1234 '
                  'to swiggy@icici…"',
              filled: true,
              fillColor: AppColors.textPrimary.withValues(alpha: 0.05),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: _readPasted,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              child: const Text('Read message'),
            ),
          ),
          if (_notice != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              _notice!,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (debits.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            Text(
              'MONEY OUT · ${debits.length}',
              style: AppTextStyles.labelCaps,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final f in debits)
              _TxnCard(
                found: f,
                busy: _busy.contains(f.fingerprint),
                actions: [
                  _Action('Personal', Icons.person_outline, () {
                    _addPersonal(f);
                  }),
                  _Action('Split', Icons.group_outlined, () {
                    _addSplit(f);
                  }),
                  _Action('Ignore', Icons.close, () {
                    _done(f);
                  }),
                ],
              ),
          ],
          if (credits.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            Text(
              'MONEY IN · ${credits.length}',
              style: AppTextStyles.labelCaps,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final f in credits)
              _TxnCard(
                found: f,
                busy: _busy.contains(f.fingerprint),
                actions: [
                  if (f.txn.isSalary)
                    _Action('Set as salary', Icons.work_outline, () {
                      _setSalary(f);
                    }),
                  _Action('Ignore', Icons.close, () {
                    _done(f);
                  }),
                ],
              ),
          ],
          const SizedBox(height: 120),
        ],
      ),
    );
  }
}

class _Action {
  const _Action(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

class _TxnCard extends StatelessWidget {
  const _TxnCard({
    required this.found,
    required this.busy,
    required this.actions,
  });
  final _Found found;
  final bool busy;
  final List<_Action> actions;

  @override
  Widget build(BuildContext context) {
    final t = found.txn;
    final tone = t.isDebit ? AppColors.rust : AppColors.jade;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(color: AppColors.cardBorder, width: 1.3),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  t.isSalary ? Icons.work_outline : categoryIcon(t.category),
                  color: tone,
                  size: 18,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.merchant, style: AppTextStyles.bodySemibold),
                    Text(
                      '${relativeDay(found.date)} · ${found.sender}',
                      style: AppTextStyles.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Text(
                '${t.isDebit ? '−' : '+'}${formatPaise(t.amountPaise)}',
                style: AppTextStyles.bodySemibold.copyWith(color: tone),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (busy)
            const LinearProgressIndicator(minHeight: 2)
          else
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final a in actions)
                  ActionChip(
                    avatar: Icon(a.icon, size: 16),
                    label: Text(a.label),
                    onPressed: a.onTap,
                    shape: const StadiumBorder(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
