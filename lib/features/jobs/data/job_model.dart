typedef JsonMap = Map<String, dynamic>;

class CustomerJobStats {
  final int pending;
  final int accepted;
  final int ongoing;
  final int paymentPending;
  final int paid;
  final int completed;
  final int disputed;
  final int cancelled;
  final int refused;

  const CustomerJobStats({
    this.pending = 0,
    this.accepted = 0,
    this.ongoing = 0,
    this.paymentPending = 0,
    this.paid = 0,
    this.completed = 0,
    this.disputed = 0,
    this.cancelled = 0,
    this.refused = 0,
  });

  factory CustomerJobStats.fromJson(JsonMap rawJson) {
    final JsonMap json = rawJson['data'] is Map
        ? JsonMap.from(rawJson['data'] as Map)
        : rawJson;

    int parseCount(String key) =>
        int.tryParse((json[key] ?? 0).toString()) ?? 0;

    return CustomerJobStats(
      pending: parseCount('PENDING'),
      accepted: parseCount('ACCEPTED'),
      ongoing: parseCount('ONGOING'),
      paymentPending: parseCount('PAYMENT_PENDING'),
      paid: parseCount('PAID'),
      completed: parseCount('COMPLETED'),
      disputed: parseCount('DISPUTED'),
      cancelled: parseCount('CANCELLED'),
      refused: parseCount('REFUSED'),
    );
  }
}

class CustomerJobModel {
  final String id;
  final String? categoryId;
  final List<String> subcategoryIds;
  final String description;
  final double budget;
  final String city;
  final String pickupAddress;
  final String status;
  final String? paymentStatus;
  final String? paymentMethod;
  final int totalAmountKopeks;
  final int platformCommissionKopeks;
  final DateTime? workerCashConfirmedAt;
  final DateTime? customerCashConfirmedAt;
  final String? cashDisputeReason;
  final String timing;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? completedAt;
  final List<String> photos;
  final List<String> completionPhotos;
  final String? workerComment;
  final String? completionComment;

  // Assigned worker details
  final String? workerId;
  final String? workerName;
  final String? workerImage;
  final String? workerMobile;
  final double? workerRating;
  final bool workerCanAcceptCash;

  // Category metadata
  final String? categoryName;
  final String? subcategoryName;

  final String? cashUnavailableReason;

  const CustomerJobModel({
    required this.id,
    this.categoryId,
    this.subcategoryIds = const [],
    required this.description,
    required this.budget,
    required this.city,
    required this.pickupAddress,
    required this.status,
    this.paymentStatus,
    this.paymentMethod,
    this.totalAmountKopeks = 0,
    this.platformCommissionKopeks = 0,
    this.workerCashConfirmedAt,
    this.customerCashConfirmedAt,
    this.cashDisputeReason,
    required this.timing,
    this.createdAt,
    this.updatedAt,
    this.completedAt,
    this.photos = const [],
    this.completionPhotos = const [],
    this.workerComment,
    this.completionComment,
    this.workerId,
    this.workerName,
    this.workerImage,
    this.workerMobile,
    this.workerRating,
    this.workerCanAcceptCash = true,
    this.categoryName,
    this.subcategoryName,

    this.cashUnavailableReason,
  });

  bool get isCashJob => paymentMethod?.toUpperCase() == 'CASH';

  bool get isCashConfirmed =>
      isCashJob && paymentStatus?.toUpperCase() == 'CASH_CONFIRMED';
  bool get isWorkerCashConfirmed => workerCashConfirmedAt != null;

  bool get isCashDisputed =>
      isCashJob && paymentStatus?.toUpperCase() == 'DISPUTED';

  /// COMPLETED cash job where customer has selected CASH and confirmation is pending
  bool get isCashConfirmationPending {
    if (!isCashJob || status != 'COMPLETED') return false;
    return paymentStatus?.toUpperCase() == 'CASH_DUE';
  }

  /// Matches backend PAYMENT_PENDING logic:
  /// COMPLETED job where payment is NULL, PENDING, CASH_DUE, FAILED, or CANCELED
  bool get isPaymentPending {
    if (status != 'COMPLETED') return false;
    final p = paymentStatus?.toUpperCase();
    return p == null ||
        p.isEmpty ||
        p == 'PENDING' ||
        p == 'CASH_DUE' ||
        p == 'FAILED' ||
        p == 'CANCELED';
  }

  /// True only when the customer should see the online card checkout CTA
  bool get isCardPaymentPending => isPaymentPending && !isCashJob;

  /// Matches backend PAID logic:
  /// COMPLETED job where payment is PAID, CAPTURED, AUTHORIZED, or CASH_CONFIRMED
  bool get isPaid {
    if (status != 'COMPLETED') return false;
    final p = paymentStatus?.toUpperCase();
    return p == 'PAID' ||
        p == 'CAPTURED' ||
        p == 'AUTHORIZED' ||
        p == 'CASH_CONFIRMED';
  }

  /// Effective total in kopeks (falls back to budget if backend field is 0)
  int get effectiveAmountKopeks =>
      totalAmountKopeks > 0 ? totalAmountKopeks : (budget * 100).round();

  String get timingLabel {
    switch (timing.toLowerCase()) {
      case 'asap':
        return 'Как можно скорее';
      case 'today':
        return 'Сегодня';
      case 'week':
        return 'На этой неделе';
      case 'flexible':
        return 'Гибкий график';
      default:
        return timing;
    }
  }

  factory CustomerJobModel.fromJson(JsonMap rawJson) {
    final JsonMap json = rawJson['data'] is Map
        ? JsonMap.from(rawJson['data'] as Map)
        : rawJson['job'] is Map
        ? JsonMap.from(rawJson['job'] as Map)
        : rawJson;

    List<String> parseStringList(dynamic value) {
      if (value is List) {
        return value
            .map((e) => e?.toString().trim() ?? '')
            .where((s) => s.isNotEmpty)
            .toList();
      }
      return const [];
    }

    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      return DateTime.tryParse(value.toString());
    }

    int parseKopeks(dynamic value) {
      if (value == null) return 0;
      if (value is int) return value;
      if (value is num) return value.round();
      return int.tryParse(value.toString()) ?? 0;
    }

    bool parseBool(dynamic value, {bool fallback = true}) {
      if (value == null) return fallback;
      if (value is bool) return value;
      final normalized = value.toString().trim().toLowerCase();
      if (normalized == 'true' || normalized == '1') return true;
      if (normalized == 'false' || normalized == '0') return false;
      return fallback;
    }

    String? parseNonEmptyUpper(dynamic value) {
      final s = value?.toString().trim();
      if (s == null || s.isEmpty) return null;
      return s.toUpperCase();
    }

    final parsedBudget =
        double.tryParse((json['budget'] ?? '0').toString()) ?? 0.0;
    final rawTotalKopeks = parseKopeks(
      json['total_amount_kopeks'] ?? json['totalAmountKopeks'],
    );
    final rawRating = json['worker_rating'] ?? json['workerRating'];

    return CustomerJobModel(
      id: (json['id'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      categoryId: (json['category_id'] ?? json['categoryId'])?.toString(),
      subcategoryIds: parseStringList(
        json['subcategory_ids'] ?? json['subcategoryIds'],
      ),
      budget: parsedBudget,
      city: (json['city'] ?? 'Не указан').toString(),
      pickupAddress: (json['pickup_address'] ?? json['pickupAddress'] ?? '')
          .toString(),
      status: (json['status'] ?? 'PENDING').toString().toUpperCase(),
      paymentStatus: parseNonEmptyUpper(
        json['payment_status'] ?? json['paymentStatus'],
      ),
      paymentMethod: parseNonEmptyUpper(
        json['payment_method'] ?? json['paymentMethod'],
      ),
      totalAmountKopeks: rawTotalKopeks > 0
          ? rawTotalKopeks
          : (parsedBudget * 100).round(),
      platformCommissionKopeks: parseKopeks(
        json['platform_commission_kopeks'] ?? json['platformCommissionKopeks'],
      ),
      workerCashConfirmedAt: parseDate(
        json['worker_cash_confirmed_at'] ?? json['workerCashConfirmedAt'],
      ),
      customerCashConfirmedAt: parseDate(
        json['customer_cash_confirmed_at'] ?? json['customerCashConfirmedAt'],
      ),
      cashDisputeReason:
          (json['cash_dispute_reason'] ?? json['cashDisputeReason'])
              ?.toString(),
      timing: (json['timing'] ?? 'flexible').toString(),
      createdAt: parseDate(json['created_at'] ?? json['createdAt']),
      updatedAt: parseDate(json['updated_at'] ?? json['updatedAt']),
      completedAt: parseDate(json['completed_at'] ?? json['completedAt']),
      photos: parseStringList(json['photos'] ?? json['jobs_photos']),
      completionPhotos: parseStringList(
        json['completion_photos'] ?? json['completionPhotos'],
      ),
      workerComment: (json['worker_comment'] ?? json['workerComment'])
          ?.toString(),
      completionComment:
          (json['completion_comment'] ?? json['completionComment'])?.toString(),
      workerId: (json['worker_id'] ?? json['workerId'])?.toString(),
      workerName: (json['worker_name'] ?? json['workerName'])?.toString(),
      workerImage: (json['worker_image'] ?? json['workerImage'])?.toString(),
      workerMobile: (json['worker_mobile'] ?? json['workerMobile'])?.toString(),
      workerRating: rawRating != null
          ? double.tryParse(rawRating.toString())
          : null,
      workerCanAcceptCash: parseBool(
        json['worker_can_accept_cash'] ?? json['workerCanAcceptCash'],
        fallback: true,
      ),
      categoryName: (json['category_name'] ?? json['categoryName'])?.toString(),
      subcategoryName: (json['subcategory_name'] ?? json['subcategoryName'])
          ?.toString(),

      cashUnavailableReason:
          (json['cash_unavailable_reason'] ?? json['cashUnavailableReason'])
              ?.toString(),
    );
  }
}

class PaginatedJobsState {
  final List<CustomerJobModel> items;
  final int page;
  final int total;
  final bool hasMore;
  final bool isLoadingMore;

  const PaginatedJobsState({
    this.items = const [],
    this.page = 1,
    this.total = 0,
    this.hasMore = false,
    this.isLoadingMore = false,
  });

  PaginatedJobsState copyWith({
    List<CustomerJobModel>? items,
    int? page,
    int? total,
    bool? hasMore,
    bool? isLoadingMore,
  }) {
    return PaginatedJobsState(
      items: items ?? this.items,
      page: page ?? this.page,
      total: total ?? this.total,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}
