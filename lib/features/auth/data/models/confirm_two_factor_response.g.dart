// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'confirm_two_factor_response.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ConfirmTwoFactorResponse _$ConfirmTwoFactorResponseFromJson(
  Map<String, dynamic> json,
) => ConfirmTwoFactorResponse(
  message: json['message'] as String? ?? '',
  refreshRequired: json['refreshRequired'] as bool? ?? true,
);

Map<String, dynamic> _$ConfirmTwoFactorResponseToJson(
  ConfirmTwoFactorResponse instance,
) => <String, dynamic>{
  'message': instance.message,
  'refreshRequired': instance.refreshRequired,
};
