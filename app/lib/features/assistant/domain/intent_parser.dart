/// Turns a spoken / typed sentence into one assistant action.
///
///   "spent 250 on lunch"                → personal expense
///   "paid 1200 for dinner in Flat 4B"   → split in that room, equally
///   "Aditi paid 600 for groceries"      → split, Aditi as payer
///   "set my budget to 30k"              → budget
///   "my salary is 65,000"               → salary
///   "add 500 to Goa pot"                → pot contribution
///   "how much is left?" / "who owes me" → answers
///   "check my messages"                 → opens the SMS importer
///
/// Pure: rooms and pots are passed in, nothing is read or written here.
library;

import 'text_money.dart';

enum AssistantAction {
  addPersonal,
  addSplit,
  setBudget,
  setSalary,
  addToPot,
  askSummary,
  askOwe,
  openImport,
  help,
  unknown,
}

class NamedRef {
  const NamedRef(this.id, this.name);
  final String id;
  final String name;
}

class AssistantIntent {
  const AssistantIntent({
    required this.action,
    required this.raw,
    this.amountPaise,
    this.description,
    this.category = 'other',
    this.roomId,
    this.potId,
    this.payerHint,
  });

  final AssistantAction action;
  final String raw;
  final int? amountPaise;

  /// Cleaned-up "what for", e.g. "Dinner". Null when nothing was left.
  final String? description;
  final String category;

  /// Matched room (splits) / pot (contributions), if one was named.
  final String? roomId;
  final String? potId;

  /// First name said before "paid" ("Aditi paid 600…"), lower-case.
  /// Null when the speaker paid.
  final String? payerHint;

  bool get isExpense =>
      action == AssistantAction.addPersonal ||
      action == AssistantAction.addSplit;
}

final _question = RegExp(
  r"(\?|^\s*(how|what|whats|what's|show|tell|kitna|kitne|do i|am i|is there)\b)",
);
final _splitWords = RegExp(
  r'\b(split|splitting|share|shared|divide|divided|between|among|amongst|'
  r'everyone|all of us|group|roommates|flatmates|friends|together)\b',
);
final _potWords = RegExp(
  r'\b(pot|potli|save|saving|savings|stash|set aside|put aside|piggy)\b',
);
final _salaryWords = RegExp(
  r'\b(salary|income|earn|earning|earnings|stipend|take home|in hand|paycheck)\b',
);
final _budgetWords = RegExp(r'\bbudget\b');
final _oweWords = RegExp(
  r'\b(owe|owes|owed|owing|balance|balances|settle|settlement|dues|debt|lena|dena)\b',
);
final _summaryWords = RegExp(
  r'\b(how much|spent|spending|spend|left|remaining|summary|status|this month|'
  r'overview|report|budget)\b',
);
final _importWords = RegExp(
  r'\b(sms|message|messages|import|inbox|bank|scan|transactions)\b',
);
final _helpWords = RegExp(r'\b(help|what can you do|commands|how to use)\b');
final _payerPattern = RegExp(r"^\s*([a-z]+)\s+(?:has\s+)?paid\b");

const _filler = {
  'i',
  'we',
  'me',
  'my',
  'mine',
  'a',
  'an',
  'the',
  'of',
  'on',
  'for',
  'to',
  'in',
  'at',
  'and',
  'it',
  'its',
  'is',
  'was',
  'just',
  'please',
  'today',
  'yesterday',
  'tonight',
  'spent',
  'spend',
  'paid',
  'pay',
  'add',
  'added',
  'log',
  'put',
  'record',
  'expense',
  'rupees',
  'rupee',
  'rs',
  'inr',
  'bucks',
  'split',
  'splitting',
  'share',
  'shared',
  'with',
  'between',
  'among',
  'everyone',
  'all',
  'us',
  'group',
  'room',
  'equally',
  'personal',
  'personally',
  'myself',
  'by',
  'has',
  'have',
  'had',
  'got',
  'bought',
  'buy',
  'cost',
  'costs',
  'around',
  'about',
  'roughly',
  'only',
  'k',
  'thousand',
  'lakh',
  'together',
};

/// Parses [input]. [rooms] / [pots] let it recognise "in Flat 4B" / "to Goa".
AssistantIntent parseCommand(
  String input, {
  List<NamedRef> rooms = const [],
  List<NamedRef> pots = const [],
}) {
  final raw = input.trim();
  final text = wordsToDigits(
    raw.toLowerCase().replaceAll(RegExp(r'[!]'), ' '),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();

  final amounts = findAmounts(text);
  final amount = amounts.isEmpty ? null : amounts.first.paise;
  final isQuestion = _question.hasMatch(text);

  final room = _bestMatch(text, rooms);
  final pot = _bestMatch(text, pots);

  AssistantIntent make(
    AssistantAction a, {
    String? roomId,
    String? potId,
    String? payer,
  }) {
    final desc =
        a == AssistantAction.addPersonal || a == AssistantAction.addSplit
        ? _description(text, amounts, [?room?.name, ?pot?.name])
        : null;
    return AssistantIntent(
      action: a,
      raw: raw,
      amountPaise: amount,
      description: desc,
      category: guessCategory(desc ?? text),
      roomId: roomId,
      potId: potId,
      payerHint: payer,
    );
  }

  if (raw.isEmpty) {
    return AssistantIntent(action: AssistantAction.unknown, raw: raw);
  }

  // ── Settings: salary / budget ───────────────────────────────────────────
  if (_salaryWords.hasMatch(text) && amount != null && !isQuestion) {
    return make(AssistantAction.setSalary);
  }
  if (_budgetWords.hasMatch(text) && amount != null && !isQuestion) {
    return make(AssistantAction.setBudget);
  }

  // ── Questions / navigation (no amount) ─────────────────────────────────
  if (amount == null) {
    if (_helpWords.hasMatch(text)) return make(AssistantAction.help);
    if (_oweWords.hasMatch(text)) {
      return make(AssistantAction.askOwe, roomId: room?.id);
    }
    if (_importWords.hasMatch(text)) return make(AssistantAction.openImport);
    if (_summaryWords.hasMatch(text) || _salaryWords.hasMatch(text)) {
      return make(AssistantAction.askSummary);
    }
    return make(AssistantAction.unknown);
  }

  // ── Pot contribution ───────────────────────────────────────────────────
  final spendVerb = RegExp(
    r'\b(spent|spend|paid|bought|split)\b',
  ).hasMatch(text);
  if (_potWords.hasMatch(text) || (pot != null && room == null && !spendVerb)) {
    return make(AssistantAction.addToPot, potId: pot?.id);
  }

  // ── Expenses ────────────────────────────────────────────────────────────
  final payerMatch = _payerPattern.firstMatch(text);
  final payer =
      payerMatch == null ||
          const {
            'i',
            'we',
            'me',
            'just',
            'already',
            'have',
          }.contains(payerMatch.group(1))
      ? null
      : payerMatch.group(1);

  final isSplit = _splitWords.hasMatch(text) || room != null || payer != null;
  if (isSplit) {
    return make(AssistantAction.addSplit, roomId: room?.id, payer: payer);
  }
  return make(AssistantAction.addPersonal);
}

const _weakNameWords = {'the', 'trip', 'room', 'flat', 'group', 'pot', 'fund'};

/// The ref whose name best appears in [text] (whole words), or null.
NamedRef? _bestMatch(String text, List<NamedRef> refs) {
  NamedRef? best;
  var bestScore = 0;
  for (final r in refs) {
    final name = r.name.toLowerCase().trim();
    if (name.isEmpty) continue;
    var score = 0;
    if (RegExp('\\b${RegExp.escape(name)}\\b').hasMatch(text)) {
      score = 100 + name.length;
    } else {
      for (final w in name.split(RegExp(r'\s+'))) {
        if (w.length < 3 || _weakNameWords.contains(w)) continue;
        if (RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(text)) score += 10;
      }
    }
    if (score > bestScore) {
      bestScore = score;
      best = r;
    }
  }
  return best;
}

/// What the money was for, with amounts, filler and names stripped.
String? _description(
  String text,
  List<FoundAmount> amounts,
  List<String> namesToDrop,
) {
  // Blank out the amounts first so "on 250 lunch" → "on lunch".
  final buf = StringBuffer();
  var last = 0;
  for (final a in amounts) {
    buf.write(text.substring(last, a.start));
    buf.write(' ');
    last = a.end;
  }
  buf.write(text.substring(last));
  var t = buf.toString();

  for (final n in namesToDrop) {
    t = t.replaceAll(n.toLowerCase(), ' ');
  }
  // Prefer the "on X" / "for X" phrase, cut before "with / in / split …".
  final forPhrase = RegExp(r'\b(?:on|for)\s+(.+)').firstMatch(t);
  if (forPhrase != null) t = forPhrase.group(1)!;
  t = t.split(RegExp(r'\b(with|between|among|split|in|and split)\b')).first;

  final words = t
      .replaceAll(RegExp(r'[^a-z0-9& ]'), ' ')
      .split(' ')
      .where((w) => w.isNotEmpty && !_filler.contains(w))
      .where((w) => !RegExp(r'^\d+$').hasMatch(w))
      .toList();
  if (words.isEmpty) return null;
  return capitalise(words.take(5).join(' '));
}
