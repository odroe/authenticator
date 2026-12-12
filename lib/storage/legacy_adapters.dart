import 'package:hive/hive.dart';

import '../entities/account.dart';

/// The original type and field numbers are needed only when reading Hive.
class AccountTypeAdapter() extends TypeAdapter<AccountType> {
  @override
  int get typeId => 0;

  @override
  AccountType read(BinaryReader reader) =>
      AccountType.values[reader.readByte()];

  @override
  void write(BinaryWriter writer, AccountType obj) =>
      writer.writeByte(obj.index);
}

class AccountAdapter() extends TypeAdapter<Account> {
  @override
  int get typeId => 1;

  @override
  Account read(BinaryReader reader) {
    final count = reader.readByte();
    final fields = <int, Object?>{
      for (var i = 0; i < count; i++) reader.readByte(): reader.read(),
    };
    return Account(
      issuer: fields[1] as String,
      name: fields[2] as String?,
      otp: Otp(
        type: fields[0] as AccountType? ?? .TOTP,
        secret: fields[3] as String,
        digits: fields[4] as int? ?? 6,
        period: fields[5] as int? ?? 30,
      ),
    );
  }

  @override
  void write(BinaryWriter writer, Account obj) {
    final values = [
      obj.otp!.type,
      obj.issuer,
      obj.name,
      obj.otp!.secret,
      obj.otp!.digits,
      obj.otp!.period,
    ];
    writer.writeByte(values.length);
    for (final (index, value) in values.indexed) {
      writer
        ..writeByte(index)
        ..write(value);
    }
  }
}
