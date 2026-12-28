import '../../domain/models/address_alias.dart';
import 'encrypted_record_list.dart';

/// Address names the user has approved on an official page, so that the same
/// difference is not asked again.
class AddressAliasRepository extends EncryptedRecordList<AddressAlias> {
  AddressAliasRepository({super.secureStore, super.cipher});

  @override
  String get storageKey => 'sikayet_address_aliases_enc_v1';

  @override
  String get label => 'Hatırlanan adres adları';

  @override
  AddressAlias fromJson(Map<String, dynamic> json) =>
      AddressAlias.fromJson(json);

  @override
  Map<String, dynamic> toJson(AddressAlias record) => record.toJson();

  @override
  bool isValid(AddressAlias record) => record.isValid;

  @override
  String keyOf(AddressAlias record) => record.key;

  @override
  DateTime approvedAt(AddressAlias record) =>
      record.approvedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
}
