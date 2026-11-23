// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'enable_two_factor_result.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EnableTwoFactorResult _$EnableTwoFactorResultFromJson(
  Map<String, dynamic> json,
) => EnableTwoFactorResult(
  qrCodeDataUri: json['qrCodeDataUri'] as String? ?? '',
  manualEntryKey: json['manualEntryKey'] as String? ?? '',
  backupCodes:
      (json['backupCodes'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const <String>[],
);

Map<String, dynamic> _$EnableTwoFactorResultToJson(
  EnableTwoFactorResult instance,
) => <String, dynamic>{
  'qrCodeDataUri': instance.qrCodeDataUri,
  'manualEntryKey': instance.manualEntryKey,
  'backupCodes': instance.backupCodes,
};
