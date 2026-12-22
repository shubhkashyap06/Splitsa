/// Glue between the pure [parseCommand] and the app's data: builds a
/// confirmable draft (or a spoken answer) from what the user said, and
/// commits a confirmed draft through the normal repositories — so voice
/// entries sync, split and show up exactly like hand-typed ones.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/money.dart';
import '../../../core/utils/split_amount.dart';
import '../../../data/local/database.dart';
import '../../../data/local/device_prefs.dart';
import '../../../data/local/local_streams.dart';
import '../../../data/remote/session.dart';
import '../../../data/repositories/expense_repository.dart';
import '../../../data/repositories/pot_repository.dart';
import '../../../data/repositories/profile_repository.dart';
import '../../home/application/home_providers.dart';
import '../../pots/application/pot_providers.dart';
import '../../rooms/application/room_providers.dart';
import '../domain/intent_parser.dart';

/// Something the assistant will do once the user taps Save.
class ActionDraft {
  ActionDraft({
    required this.action,
    required this.amountPaise,
    this.description = '',
    this.category = 'other',
    this.roomId,
    this.payerId,
    this.potId,
  });

  AssistantAction action;
  int amountPaise;
  String description;
  String category;
  String? roomId;
  String? payerId;
  String? potId;

  bool get isExpense =>
      action == AssistantAction.addPersonal ||
      action == AssistantAction.addSplit;
}

class AssistantReply {
  const AssistantReply(this.say, {this.draft, this.openImport = false});

  /// Shown in the chat and read aloud.
  final String say;
  final ActionDraft? draft;
  final bool openImport;
}

const kAssistantHelp =
    'Try: "Spent 250 on lunch", "Paid 1200 for dinner in Flat 4B", '
    '"Aditi paid 600 for groceries", "Set budget to 30k", '
    '"My salary is 65,000", "Add 500 to my pot", "How much is left?", '
    '"Who owes me?" or "Check my messages".';

/// Interprets [text] against the user's current rooms, pots and budget.
AssistantReply respondTo(WidgetRef ref, String text) {
  final me = ref.read(currentUserIdProvider);
  if (me == null) return const AssistantReply('Please sign in first.');

  final rooms = ref.read(roomSummariesProvider) ?? const <RoomSummary>[];
  final pots = ref.read(potViewsProvider) ?? const <PotView>[];
  final profiles = ref.read(profilesByIdProvider).valueOrNull ?? const {};

  final intent = parseCommand(
    text,
    rooms: [for (final r in rooms) NamedRef(r.room.id, r.room.name)],
    pots: [for (final p in pots) NamedRef(p.pot.id, p.pot.name)],
  );

  switch (intent.action) {
    case AssistantAction.help:
      return const AssistantReply(kAssistantHelp);
    case AssistantAction.unknown:
      return const AssistantReply(
        'Sorry, I didn\'t catch an amount or a task. $kAssistantHelp',
      );
    case AssistantAction.openImport:
      return const AssistantReply(
        'Opening your bank messages.',
        openImport: true,
      );
    case AssistantAction.askSummary:
      return AssistantReply(_summary(ref));
    case AssistantAction.askOwe:
      return AssistantReply(_owe(ref, me, profiles, intent.roomId));
    case AssistantAction.setBudget:
      return AssistantReply(
        'Set your monthly budget to ${formatPaise(intent.amountPaise!)}?',
        draft: ActionDraft(
          action: AssistantAction.setBudget,
          amountPaise: intent.amountPaise!,
        ),
      );
    case AssistantAction.setSalary:
      return AssistantReply(
        'Save your monthly salary as ${formatPaise(intent.amountPaise!)}? '
        'Only you can see it.',
        draft: ActionDraft(
          action: AssistantAction.setSalary,
          amountPaise: intent.amountPaise!,
        ),
      );
    case AssistantAction.addToPot:
      final potId =
          intent.potId ??
          pots.where((p) => p.isPersonal).firstOrNull?.pot.id ??
          pots.firstOrNull?.pot.id;
      if (potId == null) {
        return const AssistantReply(
          'You don\'t have a pot yet — create one in the Pots tab first.',
        );
      }
      final name = pots.firstWhere((p) => p.pot.id == potId).pot.name;
      return AssistantReply(
        'Move ${formatPaise(intent.amountPaise!)} into $name?',
        draft: ActionDraft(
          action: AssistantAction.addToPot,
          amountPaise: intent.amountPaise!,
          potId: potId,
        ),
      );
    case AssistantAction.addPersonal:
    case AssistantAction.addSplit:
      return _expenseDraft(intent, me, rooms, profiles);
  }
}

AssistantReply _expenseDraft(
  AssistantIntent intent,
  String me,
  List<RoomSummary> rooms,
  Map<String, ProfilesTableData> profiles,
) {
  final amount = intent.amountPaise!;
  final draft = ActionDraft(
    action: intent.action,
    amountPaise: amount,
    description: intent.description ?? categoryLabel(intent.category),
    category: intent.category,
    roomId: intent.roomId,
    payerId: me,
  );

  if (intent.action == AssistantAction.addPersonal) {
    return AssistantReply(
      'Add ${formatPaise(amount)} for ${draft.description} to your personal '
      'spends?',
      draft: draft,
    );
  }

  if (rooms.isEmpty) {
    return const AssistantReply(
      'You\'re not in any room yet — create one in the Rooms tab to split.',
    );
  }

  // Who paid? "Aditi paid…" → find Aditi in the named room, or any room.
  if (intent.payerHint != null) {
    bool matches(String id) =>
        id != me &&
        (profiles[id]?.displayName ?? '').toLowerCase().split(' ').first ==
            intent.payerHint;
    final candidates = draft.roomId == null
        ? rooms
        : rooms.where((r) => r.room.id == draft.roomId);
    for (final r in candidates) {
      final hit = r.memberIds.where(matches).firstOrNull;
      if (hit != null) {
        draft.payerId = hit;
        draft.roomId ??= r.room.id;
        break;
      }
    }
  }
  if (draft.roomId == null && rooms.length == 1) {
    draft.roomId = rooms.first.room.id;
  }

  final payerName = draft.payerId == me
      ? 'you'
      : profiles[draft.payerId]?.displayName ?? 'someone';
  final room = rooms.where((r) => r.room.id == draft.roomId).firstOrNull;
  final where = room == null
      ? 'Which room should I split it in?'
      : 'in ${room.room.name}, equally between ${room.memberIds.length}?';
  return AssistantReply(
    'Split ${formatPaise(amount)} for ${draft.description}, paid by '
    '$payerName, $where',
    draft: draft,
  );
}

String _summary(WidgetRef ref) {
  final snap = ref.read(budgetSnapshotProvider);
  final salary = ref.read(salaryProvider);
  if (snap == null) return 'Still loading your numbers — try again.';
  var out = 'This month you\'ve spent ${formatPaise(snap.spentPaise)}';
  if (snap.savedInPotsPaise > 0) {
    out += ' and saved ${formatPaise(snap.savedInPotsPaise)} in pots';
  }
  out += '.';
  final left = snap.spendablePaise;
  if (left != null) {
    out += left >= 0
        ? ' ${formatPaise(left)} is left of your '
              '${formatPaise(snap.budgetPaise!)} budget, '
              '${snap.daysLeft} days to go.'
        : ' You\'re ${formatPaise(-left)} over your budget.';
  } else {
    out += ' Set a budget to see what\'s left.';
  }
  if (salary != null) {
    final rest = salary - snap.spentPaise - snap.savedInPotsPaise;
    out += rest >= 0
        ? ' From your ${formatPaise(salary)} salary, '
              '${formatPaise(rest)} is still unspent.'
        : ' That\'s ${formatPaise(-rest)} more than your salary.';
  }
  return out;
}

String _owe(
  WidgetRef ref,
  String me,
  Map<String, ProfilesTableData> profiles,
  String? roomId,
) {
  final debts = ref.read(myDebtsProvider);
  if (debts == null) return 'Still loading balances — try again.';
  final owed = debts.owedToMe.where((t) => roomId == null || t.$1 == roomId);
  final iOwe = debts.iOwe.where((t) => roomId == null || t.$1 == roomId);
  if (owed.isEmpty && iOwe.isEmpty) return 'You\'re all settled up.';

  String name(String id) => nameFor(id, me, profiles);
  final lines = <String>[
    for (final t in owed)
      '${name(t.$2.payerId)} owes you ${formatPaise(t.$2.amountPaise)}',
    for (final t in iOwe)
      'You owe ${name(t.$2.payeeId)} ${formatPaise(t.$2.amountPaise)}',
  ];
  return '${lines.join('. ')}.';
}

/// Saves a confirmed draft. Returns a short confirmation to show / speak.
/// Throws [ExpenseValidationError] / [ProfileValidationError] /
/// [PotValidationError] with a user-readable message.
Future<String> commitDraft(WidgetRef ref, ActionDraft d) async {
  final me = ref.read(currentUserIdProvider);
  if (me == null) throw const ExpenseValidationError('Please sign in first');
  if (d.amountPaise <= 0) {
    throw const ExpenseValidationError('Amount must be more than ₹0');
  }
  final amount = formatPaise(d.amountPaise);
  final description = d.description.trim().isEmpty
      ? categoryLabel(d.category)
      : d.description.trim();

  switch (d.action) {
    case AssistantAction.addPersonal:
      await ref
          .read(expenseRepositoryProvider)
          .addPersonalExpense(
            userId: me,
            description: description,
            amountPaise: d.amountPaise,
            category: d.category,
          );
      return 'Added $amount for $description.';

    case AssistantAction.addSplit:
      final room = (ref.read(roomSummariesProvider) ?? const <RoomSummary>[])
          .where((r) => r.room.id == d.roomId)
          .firstOrNull;
      if (room == null) {
        throw const ExpenseValidationError('Pick a room to split in');
      }
      final members = [...room.memberIds];
      final payer = d.payerId ?? me;
      if (!members.contains(payer)) members.add(payer);
      final shares = splitAmount(
        d.amountPaise,
        members.length,
        members.indexOf(payer),
      );
      await ref
          .read(expenseRepositoryProvider)
          .addSharedExpense(
            roomId: room.room.id,
            paidBy: payer,
            createdBy: me,
            description: description,
            amountPaise: d.amountPaise,
            category: d.category,
            shares: {
              for (var i = 0; i < members.length; i++) members[i]: shares[i],
            },
          );
      return 'Split $amount in ${room.room.name} — about '
          '${formatPaise(d.amountPaise ~/ members.length)} each.';

    case AssistantAction.setBudget:
      await ref.read(profileRepositoryProvider).setBudget(me, d.amountPaise);
      return 'Budget set to $amount a month.';

    case AssistantAction.setSalary:
      await ref.read(salaryProvider.notifier).set(d.amountPaise);
      return 'Salary saved as $amount a month.';

    case AssistantAction.addToPot:
      if (d.potId == null) {
        throw const PotValidationError('Pick a pot first');
      }
      await ref
          .read(potRepositoryProvider)
          .contribute(potId: d.potId!, userId: me, amountPaise: d.amountPaise);
      return 'Moved $amount into your pot.';

    case AssistantAction.askSummary:
    case AssistantAction.askOwe:
    case AssistantAction.openImport:
    case AssistantAction.help:
    case AssistantAction.unknown:
      return '';
  }
}
