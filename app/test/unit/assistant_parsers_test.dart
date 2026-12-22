import 'package:flutter_test/flutter_test.dart';
import 'package:splitsa/features/assistant/domain/intent_parser.dart';
import 'package:splitsa/features/assistant/domain/text_money.dart';
import 'package:splitsa/features/messages/domain/sms_parser.dart';

const rooms = [NamedRef('r1', 'Flat 4B'), NamedRef('r2', 'Goa Trip')];
const pots = [NamedRef('p1', 'Your Potli'), NamedRef('p2', 'New Laptop')];

AssistantIntent p(String s) => parseCommand(s, rooms: rooms, pots: pots);

void main() {
  group('amounts', () {
    test('reads digits, grouping, decimals and scales', () {
      expect(firstAmountPaise('₹1,200'), 120000);
      expect(firstAmountPaise('rs. 99.5'), 9950);
      expect(firstAmountPaise('1.5k'), 150000);
      expect(firstAmountPaise('2 lakh'), 20000000);
      expect(firstAmountPaise('450 rupees'), 45000);
      expect(firstAmountPaise('INR 1,23,456.00'), 12345600);
    });

    test('spelled-out numbers', () {
      expect(
        wordsToDigits('spent two hundred fifty on lunch'),
        'spent 250 on lunch',
      );
      expect(wordsToDigits('salary is sixty five thousand'), 'salary is 65000');
    });

    test('bare numbers inside words are not amounts', () {
      expect(findAmounts('A/c XX1234'), isEmpty);
    });
  });

  group('voice commands', () {
    test('personal expense', () {
      final i = p('I spent 250 on lunch');
      expect(i.action, AssistantAction.addPersonal);
      expect(i.amountPaise, 25000);
      expect(i.description, 'Lunch');
      expect(i.category, 'food');
    });

    test('split in a named room', () {
      final i = p('paid 1200 for dinner in flat 4b');
      expect(i.action, AssistantAction.addSplit);
      expect(i.roomId, 'r1');
      expect(i.description, 'Dinner');
      expect(i.payerHint, isNull);
    });

    test('split by keyword, room matched by a partial name', () {
      final i = p('split 900 for cab with everyone in goa');
      expect(i.action, AssistantAction.addSplit);
      expect(i.roomId, 'r2');
      expect(i.category, 'travel');
    });

    test('someone else paid', () {
      final i = p('Aditi paid 600 for groceries');
      expect(i.action, AssistantAction.addSplit);
      expect(i.payerHint, 'aditi');
      expect(i.category, 'food');
    });

    test('budget and salary', () {
      expect(p('set my budget to 30k').action, AssistantAction.setBudget);
      expect(p('set my budget to 30k').amountPaise, 3000000);
      final s = p('my salary is 65,000');
      expect(s.action, AssistantAction.setSalary);
      expect(s.amountPaise, 6500000);
    });

    test('pot contribution', () {
      final i = p('add 500 to new laptop pot');
      expect(i.action, AssistantAction.addToPot);
      expect(i.potId, 'p2');
      expect(p('save 1000').action, AssistantAction.addToPot);
    });

    test('questions', () {
      expect(
        p('how much is left this month?').action,
        AssistantAction.askSummary,
      );
      expect(p('who owes me').action, AssistantAction.askOwe);
      expect(p('check my bank messages').action, AssistantAction.openImport);
      expect(p('what can you do').action, AssistantAction.help);
      expect(p('blah').action, AssistantAction.unknown);
    });
  });

  group('bank SMS', () {
    test('UPI debit with VPA', () {
      final t = parseTransactionSms(
        'Rs.250.00 debited from A/c XX1234 on 14-12-26 to VPA swiggy@icici '
        'UPI Ref 434512345678. Not you? Call 1800',
      )!;
      expect(t.isDebit, isTrue);
      expect(t.amountPaise, 25000);
      expect(t.merchant, 'Swiggy');
      expect(t.category, 'food');
    });

    test('card spend ignores the balance', () {
      final t = parseTransactionSms(
        'INR 1,499.00 spent on your HDFC Bank Card x4321 at AMAZON on '
        '2026-12-14. Avl Bal: INR 52,340.10',
      )!;
      expect(t.amountPaise, 149900);
      expect(t.merchant, 'Amazon');
      expect(t.category, 'shopping');
    });

    test('salary credit', () {
      final t = parseTransactionSms(
        'Your a/c XX9876 is credited with Rs 65,000.00 on 01-12-26 by '
        'NEFT SALARY ACME LTD. Avl bal Rs 70,120.55',
      )!;
      expect(t.direction, TxnDirection.credit);
      expect(t.isSalary, isTrue);
      expect(t.amountPaise, 6500000);
    });

    test('ignores OTPs, reminders and non-money texts', () {
      expect(
        parseTransactionSms('123456 is your OTP for txn of Rs 500'),
        isNull,
      );
      expect(
        parseTransactionSms('Rs 2,000 will be debited on 5th for EMI'),
        isNull,
      );
      expect(
        parseTransactionSms('Your bill of Rs 799 is due on 20 Dec'),
        isNull,
      );
      expect(parseTransactionSms('Hey, dinner at 8?'), isNull);
    });
  });
}
