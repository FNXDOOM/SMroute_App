/// A payment record from `GET /payments/mine` (backend PaymentResponse
/// schema — backend/schemas/payment.py). Amounts arrive in paise and are
/// exposed in rupees.
class PaymentTransaction {
  final int id;
  final int? rideRequestId;
  final String label;
  final double amount;
  final String currency;
  final String kind;
  final DateTime? createdAt;
  final String status;
  final String purpose;
  final String? razorpayOrderId;
  final String? razorpayPaymentId;
  final bool verified;
  final String? failureReason;

  const PaymentTransaction({
    required this.id,
    this.rideRequestId,
    required this.label,
    required this.amount,
    this.currency = 'INR',
    required this.kind,
    required this.createdAt,
    this.status = 'paid',
    this.purpose = 'ride',
    this.razorpayOrderId,
    this.razorpayPaymentId,
    this.verified = false,
    this.failureReason,
  });

  /// Backend stores amounts in paise; the UI shows rupees.
  static double _paiseToRupees(num paise) => paise / 100.0;

  /// True for ride-fare payments regardless of backend/test purpose spelling.
  static bool isRidePurpose(String purpose) =>
      purpose == 'ride' || purpose == 'ride_fare';

  /// Human label: backend has no free-text description, so build one from
  /// purpose + ride reference, e.g. "Ride #12 payment".
  static String _labelFrom(Map<String, dynamic> json) {
    final purpose = (json['purpose'] ?? 'ride').toString();
    final rideId = json['ride_request_id'];
    final ridePart = rideId == null ? '' : ' #$rideId';
    final suffix = switch (purpose) {
      'ride' || 'ride_fare' => 'Ride$ridePart',
      'wallet_topup' => 'Wallet top-up',
      _ => purpose,
    };
    return '$suffix payment';
  }

  factory PaymentTransaction.fromJson(Map<String, dynamic> json) {
    final id = int.tryParse(json['id']?.toString() ?? '');
    if (id == null) {
      throw const FormatException('Payment record missing valid id');
    }
    final rawAmount = json['amount'];
    final paise = rawAmount is num
        ? rawAmount.toDouble()
        : double.tryParse(rawAmount?.toString() ?? '') ?? 0.0;
    final status = (json['status'] ?? 'pending').toString();
    final rideId = json['ride_request_id'] == null
        ? null
        : int.tryParse(json['ride_request_id'].toString());
    final verifiedRaw = json['verified'];
    final verified = verifiedRaw == true || verifiedRaw == 1;
    return PaymentTransaction(
      id: id,
      rideRequestId: rideId,
      label: _labelFrom(json),
      amount: _paiseToRupees(paise),
      currency: (json['currency'] ?? 'INR').toString(),
      kind: status == 'refunded' ? 'credit' : 'debit',
      createdAt: json['created_at'] == null
          ? null
          : DateTime.tryParse(json['created_at'].toString()),
      status: status,
      purpose: (json['purpose'] ?? 'ride').toString(),
      razorpayOrderId: json['razorpay_order_id']?.toString(),
      razorpayPaymentId: json['razorpay_payment_id']?.toString(),
      verified: verified,
      failureReason: json['failure_reason']?.toString(),
    );
  }

  /// Credit only when the record is a refund (backend amounts are always
  /// positive paise; direction comes from status/kind, not the sign).
  bool get isCredit => kind == 'credit';

  /// True when the backend marked this payment as captured/verified.
  bool get isPaid => status == 'paid';

  /// True when checkout started or authorized but capture is not confirmed yet.
  bool get isPending => status == 'pending' || status == 'created';
}
