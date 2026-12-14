// Data classes used across the app.

/// One record from the card's travel history (one 16-byte block).
class CardTransaction {
  final int fromStation; // station code as stored on the card
  final int toStation;
  final int balanceAfter; // balance in taka after this record
  final String rawHex; // the original 16 bytes, for checking the parser

  const CardTransaction({
    required this.fromStation,
    required this.toStation,
    required this.balanceAfter,
    required this.rawHex,
  });

  /// A recharge stores 0 as the station where the trip ended.
  bool get isRecharge => toStation == 0;

  List<int>? get _bytes {
    final parts = rawHex.trim().split(' ');
    if (parts.length != 16) return null;
    final b = [for (final p in parts) int.tryParse(p, radix: 16)];
    if (b.any((x) => x == null)) return null;
    return b.cast<int>();
  }

  /// Bytes 4-6, big-endian: year since 2000 (5 bits), month (4), day (5),
  /// hour (5), then 3 unused bits. The card keeps no minutes.
  DateTime? get time {
    final b = _bytes;
    if (b == null) return null;
    final v = (b[4] << 16) | (b[5] << 8) | b[6];
    final month = (v >> 13) & 0x0F, day = (v >> 8) & 0x1F, hour = (v >> 3) & 0x1F;
    if (month < 1 || month > 12 || day < 1 || hour > 23) return null;
    return DateTime(2000 + ((v >> 17) & 0x1F), month, day, hour);
  }

  /// Bytes 14-15, big-endian: a running count of card events (+2 per trip,
  /// +1 per recharge, as seen on real cards).
  int? get counter {
    final b = _bytes;
    return b == null ? null : (b[14] << 8) | b[15];
  }

  Map<String, dynamic> toJson() => {
        'from': fromStation,
        'to': toStation,
        'bal': balanceAfter,
        'raw': rawHex,
      };

  factory CardTransaction.fromJson(Map<String, dynamic> j) => CardTransaction(
        fromStation: j['from'] as int,
        toStation: j['to'] as int,
        balanceAfter: j['bal'] as int,
        rawHex: j['raw'] as String,
      );
}

/// Everything we learned from one tap of the card on the phone.
class CardReading {
  final String cardId; // the card's unique ID (IDm), as hex
  final DateTime readAt;
  final int balance; // taka
  final List<CardTransaction> transactions; // newest first
  final bool isDemo;

  const CardReading({
    required this.cardId,
    required this.readAt,
    required this.balance,
    required this.transactions,
    this.isDemo = false,
  });

  /// Last 4 characters of the ID, for showing "•••• 4821".
  String get shortId =>
      cardId.length <= 4 ? cardId : cardId.substring(cardId.length - 4);

  Map<String, dynamic> toJson() => {
        'id': cardId,
        'at': readAt.toIso8601String(),
        'bal': balance,
        'tx': transactions.map((t) => t.toJson()).toList(),
        'demo': isDemo,
      };

  factory CardReading.fromJson(Map<String, dynamic> j) => CardReading(
        cardId: j['id'] as String,
        readAt: DateTime.parse(j['at'] as String),
        balance: j['bal'] as int,
        transactions: (j['tx'] as List)
            .map((e) => CardTransaction.fromJson(e as Map<String, dynamic>))
            .toList(),
        isDemo: (j['demo'] as bool?) ?? false,
      );
}
