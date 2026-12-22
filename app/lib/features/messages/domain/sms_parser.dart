/// Reads bank / UPI / wallet SMS and pulls out the transaction: amount,
/// direction (money out vs in), merchant, and whether it looks like salary.
///
/// Pure and offline. Nothing here leaves the phone.
library;

import '../../assistant/domain/text_money.dart';

enum TxnDirection { debit, credit }

class ParsedTxn {
  const ParsedTxn({
    required this.amountPaise,
    required this.direction,
    required this.merchant,
    required this.category,
    required this.isSalary,
  });

  final int amountPaise;
  final TxnDirection direction;

  /// "Swiggy", "Rahul Sharma", or a fallback like "Card / UPI payment".
  final String merchant;

  /// Category key guessed from the merchant / message.
  final String category;

  /// A credit that mentions salary / payroll.
  final bool isSalary;

  bool get isDebit => direction == TxnDirection.debit;
}

final _debitWords = RegExp(
  r'\b(debited|debit|spent|paid|sent|withdrawn|withdrawal|purchase|purchased|'
  r'txn of|transaction of|charged|dr\b|deducted|payment of|transferred to)',
  caseSensitive: false,
);

final _creditWords = RegExp(
  r'\b(credited|credit(?!\s*card)|received|deposited|refund|refunded|cr\b|'
  r'added to your)',
  caseSensitive: false,
);

/// Messages that mention money but aren't a completed transaction.
final _ignoreWords = RegExp(
  r'\b(otp|one time password|will be debited|due on|due date|is due|'
  r'minimum amount|min amt|bill generated|statement|requested money|'
  r'request money|collect request|has requested|failed|declined|reversed|'
  r'offer|cashback up to|loan approved|pre-approved|emi of)\b',
  caseSensitive: false,
);

final _balanceWords = RegExp(
  r'(avl\.? bal|available balance|avail bal|bal:|balance|a/c bal|clr bal)',
  caseSensitive: false,
);

final _salaryWords = RegExp(
  r'\b(salary|sal\b|payroll|wages|stipend)',
  caseSensitive: false,
);

/// Merchant after "at / to / towards / for / VPA / Info:" — stops at the
/// usual trailing noise ("on 12-05", "Ref", "UPI", "Avl Bal").
final _merchantPattern = RegExp(
  r'(?:\bat\b|\bto\b|\btowards\b|\bvpa\b|\binfo[:\-]?|\btrf to\b|\bfor\b)\s+'
  r'([A-Za-z0-9@&._\-\* ]{2,40}?)'
  r'(?=\s+(?:on|ref|upi|via|using|from|avl|bal|txn|dt|date|is|was|has)\b|'
  r'[.,;(]\s|[,;(]|\.$|\s*-\s|$)',
  caseSensitive: false,
);

/// Parses [body]. Returns null for OTPs, reminders, promos and anything
/// that isn't clearly a completed debit or credit.
ParsedTxn? parseTransactionSms(String body) {
  final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || _ignoreWords.hasMatch(text)) return null;

  final debit = _debitWords.firstMatch(text);
  final credit = _creditWords.firstMatch(text);
  if (debit == null && credit == null) return null;

  // Whichever keyword appears first wins ("debited … credited to X's a/c"
  // is a debit; "credited … debited from Y" is a credit).
  final TxnDirection direction;
  if (debit != null && credit != null) {
    direction = debit.start <= credit.start
        ? TxnDirection.debit
        : TxnDirection.credit;
  } else {
    direction = debit != null ? TxnDirection.debit : TxnDirection.credit;
  }

  final amount = _transactionAmount(text);
  if (amount == null) return null;

  final merchant = _merchant(text, direction);
  final isSalary =
      direction == TxnDirection.credit && _salaryWords.hasMatch(text);
  return ParsedTxn(
    amountPaise: amount,
    direction: direction,
    merchant: isSalary && merchant == 'Money received' ? 'Salary' : merchant,
    category: guessCategory('$merchant $text'),
    isSalary: isSalary,
  );
}

/// The transaction amount — the first currency-marked amount that isn't
/// the account balance.
int? _transactionAmount(String text) {
  final amounts = findAmounts(text).where((a) => a.hasCurrency).toList();
  if (amounts.isEmpty) return null;
  final balance = _balanceWords.firstMatch(text);
  for (final a in amounts) {
    final isBalance =
        balance != null &&
        a.start >= balance.start &&
        a.start - balance.end < 12;
    if (!isBalance) return a.paise;
  }
  return null;
}

String _merchant(String text, TxnDirection direction) {
  for (final m in _merchantPattern.allMatches(text)) {
    var name = m
        .group(1)!
        .trim()
        .replaceFirst(
          RegExp(r'^(vpa|upi|merchant)[:\s\-]+', caseSensitive: false),
          '',
        );
    // Skip "to your a/c", "to A/c XX1234", "for Rs" and the like.
    final lower = name.toLowerCase();
    if (lower.startsWith('your') ||
        lower.startsWith('a/c') ||
        lower.startsWith('ac ') ||
        lower.startsWith('acct') ||
        lower.startsWith('account') ||
        lower.startsWith('rs') ||
        lower.startsWith('inr') ||
        RegExp(r'^[x\*\d ]+$', caseSensitive: false).hasMatch(name)) {
      continue;
    }
    // UPI handles: "swiggy@icici" → "swiggy".
    if (name.contains('@')) name = name.split('@').first;
    name = name.replaceAll(RegExp(r'[._\-]+'), ' ').trim();
    if (name.length < 2) continue;
    return _titleCase(name);
  }
  return direction == TxnDirection.debit
      ? 'Card / UPI payment'
      : 'Money received';
}

String _titleCase(String s) => s
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map(
      (w) => w.length <= 3 && w.toUpperCase() == w
          ? w
          : w[0].toUpperCase() + w.substring(1).toLowerCase(),
    )
    .join(' ');
