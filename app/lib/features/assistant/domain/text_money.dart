/// Shared, pure helpers for reading money and spend categories out of
/// free text — used by the voice assistant and the bank-SMS importer.
library;

const _units = {
  'zero': 0,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
};

const _scales = {
  'hundred': 100,
  'thousand': 1000,
  'lakh': 100000,
  'lakhs': 100000,
  'lac': 100000,
  'crore': 10000000,
};

/// Turns spelled-out numbers into digits: "two hundred fifty" → "250",
/// "fifteen thousand" → "15000". Leaves everything else untouched.
String wordsToDigits(String input) {
  final tokens = input.split(RegExp(r'\s+'));
  final out = <String>[];
  var total = 0;
  var current = 0;
  var inNumber = false;

  void flush() {
    if (inNumber) out.add('${total + current}');
    total = 0;
    current = 0;
    inNumber = false;
  }

  for (final raw in tokens) {
    final t = raw.toLowerCase();
    if (_units.containsKey(t)) {
      current += _units[t]!;
      inNumber = true;
    } else if (inNumber && _scales.containsKey(t)) {
      final scale = _scales[t]!;
      if (current == 0) current = 1;
      if (scale == 100) {
        current *= 100;
      } else {
        total += current * scale;
        current = 0;
      }
    } else if (inNumber && t == 'and') {
      continue;
    } else {
      flush();
      out.add(raw);
    }
  }
  flush();
  return out.join(' ');
}

/// One money amount found in text, in paise, with where it was found.
class FoundAmount {
  const FoundAmount(
    this.paise,
    this.start,
    this.end, {
    this.hasCurrency = false,
  });
  final int paise;
  final int start;
  final int end;

  /// Written with ₹ / Rs / INR / rupees — not just a bare number (which in
  /// an SMS could be an account or reference number).
  final bool hasCurrency;
}

final _amountPattern = RegExp(
  r'(?:(\b(?:rs\.?|inr|rupees?)\s*|₹\s*)|(?<![\w.]))'
  r'(\d{1,3}(?:,\d{2,3})+|\d+)(?:\.(\d{1,2}))?(?![\d])'
  r'(?:\s*(k|thousand|lakhs?|lac|crore)\b)?'
  r'(\s*(?:rs\b\.?|rupees?\b|bucks\b|inr\b))?',
  caseSensitive: false,
);

/// Every amount in [text] ("₹1,200", "1.5k", "2 lakh", "450 rupees").
List<FoundAmount> findAmounts(String text) {
  final found = <FoundAmount>[];
  for (final m in _amountPattern.allMatches(text)) {
    final whole = int.tryParse(m.group(2)!.replaceAll(',', ''));
    if (whole == null) continue;
    final frac = (m.group(3) ?? '').padRight(2, '0');
    final base = whole * 100 + int.parse(frac);
    final mult = switch (m.group(4)?.toLowerCase()) {
      'k' || 'thousand' => 1000,
      'lakh' || 'lakhs' || 'lac' => 100000,
      'crore' => 10000000,
      _ => 1,
    };
    final paise = base * mult;
    if (paise <= 0) continue;
    found.add(
      FoundAmount(
        paise,
        m.start,
        m.end,
        hasCurrency: m.group(1) != null || m.group(5) != null,
      ),
    );
  }
  return found;
}

/// The first amount in [text], or null.
int? firstAmountPaise(String text) {
  final all = findAmounts(text);
  return all.isEmpty ? null : all.first.paise;
}

/// Keyword → category key (keys match the Add sheet and the logic engine's
/// fixed-cost set, so voice/SMS entries don't skew Insights).
const _categoryKeywords = <String, List<String>>{
  'rent': ['rent', 'landlord', 'hostel'],
  'electricity': ['electricity', 'electric', 'power bill', 'bescom'],
  'wifi': ['wifi', 'wi-fi', 'internet', 'broadband', 'fiber'],
  'subscriptions': [
    'netflix',
    'spotify',
    'prime video',
    'hotstar',
    'subscription',
    'youtube',
  ],
  'gas': ['gas cylinder', 'cylinder', 'lpg', 'gas bill'],
  'food': [
    'food',
    'lunch',
    'dinner',
    'breakfast',
    'snack',
    'coffee',
    'chai',
    'zomato',
    'swiggy',
    'restaurant',
    'cafe',
    'pizza',
    'biryani',
    'grocer',
    'blinkit',
    'zepto',
    'bigbasket',
    'instamart',
    'milk',
    'vegetable',
    'drinks',
    'beer',
  ],
  'travel': [
    'uber',
    'ola ',
    'rapido',
    'cab',
    'taxi',
    'auto ',
    'metro',
    ' bus',
    'train',
    'irctc',
    'flight',
    'indigo',
    'petrol',
    'fuel',
    'diesel',
    'toll',
    'parking',
    'travel',
    'hotel',
  ],
  'entertainment': [
    'movie',
    'cinema',
    'pvr',
    'inox',
    'bookmyshow',
    'concert',
    'gaming',
    'event',
  ],
  'health': [
    'medicine',
    'pharmacy',
    'doctor',
    'hospital',
    'gym',
    'apollo',
    'pharmeasy',
    'clinic',
  ],
  'shopping': [
    'amazon',
    'flipkart',
    'myntra',
    'ajio',
    'meesho',
    'shopping',
    'clothes',
    'shoes',
  ],
};

/// Best-guess category key for a description / merchant. 'other' if none.
String guessCategory(String text) {
  final t = ' ${text.toLowerCase()} ';
  for (final entry in _categoryKeywords.entries) {
    for (final k in entry.value) {
      if (t.contains(k)) return entry.key;
    }
  }
  return 'other';
}

/// "zomato order" → "Zomato order".
String capitalise(String s) {
  final t = s.trim();
  if (t.isEmpty) return t;
  return t[0].toUpperCase() + t.substring(1);
}
