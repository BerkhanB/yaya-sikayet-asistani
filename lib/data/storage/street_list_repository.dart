import '../../domain/models/street_list.dart';
import 'encrypted_record_list.dart';

/// Streets seen on official forms. Encrypted, because the neighbourhoods show
/// where the user has complained.
class StreetListRepository extends EncryptedRecordList<StreetList> {
  StreetListRepository({super.secureStore, super.cipher});

  /// The least recently seen neighbourhoods go first.
  @override
  int get maxRecords => 60;

  @override
  String get storageKey => 'sikayet_street_lists_enc_v1';

  @override
  String get label => 'Formlardan öğrenilen sokaklar';

  @override
  StreetList fromJson(Map<String, dynamic> json) => StreetList.fromJson(json);

  @override
  Map<String, dynamic> toJson(StreetList record) => record.toJson();

  @override
  bool isValid(StreetList record) => record.isValid;

  @override
  String keyOf(StreetList record) => record.key;

  @override
  DateTime approvedAt(StreetList record) => record.seenAt;
}
