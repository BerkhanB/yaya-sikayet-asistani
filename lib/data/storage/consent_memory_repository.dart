import 'encrypted_record_list.dart';

/// Encrypted local record proving the user previously checked a specific KVKK /
/// disclosure checkbox on a specific portal + form type with a matching text hash.
class ConsentApprovalRecord {
  final String portalId;
  final String formType;
  final String checkboxKey;
  final String textHash;
  final DateTime approvedAt;
  final String labelPreview;

  const ConsentApprovalRecord({
    required this.portalId,
    required this.formType,
    required this.checkboxKey,
    required this.textHash,
    required this.approvedAt,
    this.labelPreview = '',
  });

  String get compositeKey => '$portalId|$formType|$checkboxKey';

  String get formattedDate =>
      '${approvedAt.day.toString().padLeft(2, '0')}.'
      '${approvedAt.month.toString().padLeft(2, '0')}.'
      '${approvedAt.year}';

  Map<String, dynamic> toJson() => {
        'portalId': portalId,
        'formType': formType,
        'checkboxKey': checkboxKey,
        'textHash': textHash,
        'approvedAt': approvedAt.toIso8601String(),
        'labelPreview': labelPreview,
      };

  factory ConsentApprovalRecord.fromJson(Map<String, dynamic> json) {
    return ConsentApprovalRecord(
      portalId: (json['portalId'] ?? '') as String,
      formType: (json['formType'] ?? '') as String,
      checkboxKey: (json['checkboxKey'] ?? '') as String,
      textHash: (json['textHash'] ?? '') as String,
      approvedAt: DateTime.tryParse((json['approvedAt'] ?? '') as String) ??
          DateTime.now(),
      labelPreview: (json['labelPreview'] ?? '') as String,
    );
  }
}

/// Local encrypted per-portal KVKK consent approvals (S-33).
/// Legacy `autoCheckConsents: true` NEVER counts as an approval record.
class ConsentMemoryRepository
    extends EncryptedRecordList<ConsentApprovalRecord> {
  ConsentMemoryRepository({super.secureStore, super.cipher});

  @override
  String get storageKey => 'sikayet_consent_memory_enc_v1';

  @override
  String get label => 'KVKK onay kayıtları';

  @override
  ConsentApprovalRecord fromJson(Map<String, dynamic> json) =>
      ConsentApprovalRecord.fromJson(json);

  @override
  Map<String, dynamic> toJson(ConsentApprovalRecord record) => record.toJson();

  @override
  bool isValid(ConsentApprovalRecord record) =>
      record.portalId.trim().isNotEmpty &&
      record.formType.trim().isNotEmpty &&
      record.checkboxKey.trim().isNotEmpty &&
      record.textHash.trim().isNotEmpty;

  @override
  String keyOf(ConsentApprovalRecord record) => record.compositeKey;

  @override
  DateTime approvedAt(ConsentApprovalRecord record) => record.approvedAt;
}
