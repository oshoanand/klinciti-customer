int parseKopeks(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value.toString()) ?? 0;
}

String formatRubFromKopeks(int kopeks, {bool showSign = false}) {
  final isNegative = kopeks < 0;
  final absRub = kopeks.abs() / 100.0;
  final isWhole = kopeks.abs() % 100 == 0;
  final raw = isWhole ? absRub.toStringAsFixed(0) : absRub.toStringAsFixed(2);

  // Thin space thousands separator (e.g. "5 000")
  final parts = raw.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]} ',
  );
  final formatted = parts.length > 1 ? '$intPart,${parts[1]}' : intPart;

  if (isNegative) return '-$formatted ₽';
  if (showSign && kopeks > 0) return '+$formatted ₽';
  return '$formatted ₽';
}

class WorkerWalletModel {
  final String workerId;
  final int balanceKopeks;
  final int debtLimitKopeks;
  final bool canAcceptCash;
  final bool manualCashBan;
  final DateTime? debtBlockedAt;

  const WorkerWalletModel({
    required this.workerId,
    required this.balanceKopeks,
    required this.debtLimitKopeks,
    required this.canAcceptCash,
    required this.manualCashBan,
    this.debtBlockedAt,
  });

  /// 0.0 to 1.0+ debt ratio against debtLimitKopeks
  double get debtRatio {
    if (balanceKopeks >= 0 || debtLimitKopeks >= 0) return 0;
    return (balanceKopeks.abs() / debtLimitKopeks.abs()).clamp(0.0, 1.0);
  }

  bool get isNearDebtLimit => debtRatio >= 0.75 && canAcceptCash;

  factory WorkerWalletModel.fromJson(Map<String, dynamic> json) {
    return WorkerWalletModel(
      workerId: (json['worker_id'] ?? json['workerId'] ?? '').toString(),
      balanceKopeks: parseKopeks(
        json['balance_kopeks'] ?? json['balanceKopeks'],
      ),
      debtLimitKopeks: parseKopeks(
        json['debt_limit_kopeks'] ?? json['debtLimitKopeks'],
      ),
      canAcceptCash:
          (json['can_accept_cash'] ?? json['canAcceptCash'] ?? true) as bool,
      manualCashBan:
          (json['manual_cash_ban'] ?? json['manualCashBan'] ?? false) as bool,
      debtBlockedAt: (json['debt_blocked_at'] ?? json['debtBlockedAt']) != null
          ? DateTime.tryParse(
              (json['debt_blocked_at'] ?? json['debtBlockedAt']).toString(),
            )
          : null,
    );
  }
}

class LedgerEntryModel {
  final String id;
  final String entryType;
  final int amountKopeks;
  final int balanceAfterKopeks;
  final String? jobId;
  final String? note;
  final DateTime createdAt;

  const LedgerEntryModel({
    required this.id,
    required this.entryType,
    required this.amountKopeks,
    required this.balanceAfterKopeks,
    this.jobId,
    this.note,
    required this.createdAt,
  });

  factory LedgerEntryModel.fromJson(Map<String, dynamic> json) {
    return LedgerEntryModel(
      id: json['id'].toString(),
      entryType: json['entry_type'].toString(),
      amountKopeks: parseKopeks(json['amount_kopeks']),
      balanceAfterKopeks: parseKopeks(json['balance_after_kopeks']),
      jobId: json['job_id']?.toString(),
      note: json['note']?.toString(),
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class WorkerLedgerResponse {
  final WorkerWalletModel wallet;
  final List<LedgerEntryModel> entries;

  const WorkerLedgerResponse({required this.wallet, required this.entries});

  factory WorkerLedgerResponse.fromJson(Map<String, dynamic> json) {
    return WorkerLedgerResponse(
      wallet: WorkerWalletModel.fromJson(
        Map<String, dynamic>.from(json['wallet'] as Map),
      ),
      entries: (json['entries'] as List? ?? const [])
          .map((e) => LedgerEntryModel.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class AdminCashSummary {
  final int totalDebtKopeks;
  final int debtorCount;
  final int blockedWorkersCount;
  final int openDisputesCount;

  const AdminCashSummary({
    required this.totalDebtKopeks,
    required this.debtorCount,
    required this.blockedWorkersCount,
    required this.openDisputesCount,
  });

  factory AdminCashSummary.fromJson(Map<String, dynamic> json) {
    return AdminCashSummary(
      totalDebtKopeks: parseKopeks(json['totalDebtKopeks']),
      debtorCount: (json['debtorCount'] as num?)?.toInt() ?? 0,
      blockedWorkersCount: (json['blockedWorkersCount'] as num?)?.toInt() ?? 0,
      openDisputesCount: (json['openDisputesCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class AdminDebtorItem {
  final String workerId;
  final String name;
  final String mobile;
  final int balanceKopeks;
  final int debtLimitKopeks;
  final bool canAcceptCash;
  final bool manualCashBan;
  final DateTime? debtBlockedAt;

  const AdminDebtorItem({
    required this.workerId,
    required this.name,
    required this.mobile,
    required this.balanceKopeks,
    required this.debtLimitKopeks,
    required this.canAcceptCash,
    required this.manualCashBan,
    this.debtBlockedAt,
  });

  factory AdminDebtorItem.fromJson(Map<String, dynamic> json) {
    return AdminDebtorItem(
      workerId: json['worker_id'].toString(),
      name: (json['name'] ?? 'Исполнитель').toString(),
      mobile: (json['mobile'] ?? '—').toString(),
      balanceKopeks: parseKopeks(json['balance_kopeks']),
      debtLimitKopeks: parseKopeks(json['debt_limit_kopeks']),
      canAcceptCash: (json['can_accept_cash'] ?? true) as bool,
      manualCashBan: (json['manual_cash_ban'] ?? false) as bool,
      debtBlockedAt: json['debt_blocked_at'] != null
          ? DateTime.tryParse(json['debt_blocked_at'].toString())
          : null,
    );
  }
}

class AdminCashDisputeItem {
  final String jobId;
  final String? workerId;
  final String customerId;
  final int totalAmountKopeks;
  final int platformCommissionKopeks;
  final String reason;
  final DateTime updatedAt;

  const AdminCashDisputeItem({
    required this.jobId,
    required this.workerId,
    required this.customerId,
    required this.totalAmountKopeks,
    required this.platformCommissionKopeks,
    required this.reason,
    required this.updatedAt,
  });

  factory AdminCashDisputeItem.fromJson(Map<String, dynamic> json) {
    return AdminCashDisputeItem(
      jobId: json['id'].toString(),
      workerId: json['worker_id']?.toString(),
      customerId: json['customer_id'].toString(),
      totalAmountKopeks: parseKopeks(json['total_amount_kopeks']),
      platformCommissionKopeks: parseKopeks(json['platform_commission_kopeks']),
      reason: (json['cash_dispute_reason'] ?? 'Спор по оплате').toString(),
      updatedAt:
          DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class AdminCashOverview {
  final AdminCashSummary summary;
  final List<AdminDebtorItem> debtors;
  final List<AdminCashDisputeItem> openDisputes;

  const AdminCashOverview({
    required this.summary,
    required this.debtors,
    required this.openDisputes,
  });

  factory AdminCashOverview.fromJson(Map<String, dynamic> json) {
    return AdminCashOverview(
      summary: AdminCashSummary.fromJson(
        Map<String, dynamic>.from(json['summary'] as Map),
      ),
      debtors: (json['debtors'] as List? ?? const [])
          .map((e) => AdminDebtorItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      openDisputes: (json['openDisputes'] as List? ?? const [])
          .map(
            (e) => AdminCashDisputeItem.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
    );
  }
}
