import 'package:equatable/equatable.dart';
import 'package:json_annotation/json_annotation.dart';

part 'enable_two_factor_result.g.dart';

/// Mirrors `Identity.Application.Commands.Auth.Enable2FAResult` returned by
/// `POST /api/v1/auth/user/2fa/enable`.
@JsonSerializable()
class EnableTwoFactorResult extends Equatable {
  const EnableTwoFactorResult({
    this.qrCodeDataUri = '',
    this.manualEntryKey = '',
    this.backupCodes = const <String>[],
  });

  @JsonKey(defaultValue: '')
  final String qrCodeDataUri;

  @JsonKey(defaultValue: '')
  final String manualEntryKey;

  final List<String> backupCodes;

  factory EnableTwoFactorResult.fromJson(Map<String, dynamic> json) =>
      _$EnableTwoFactorResultFromJson(json);

  Map<String, dynamic> toJson() => _$EnableTwoFactorResultToJson(this);

  @override
  List<Object?> get props => [qrCodeDataUri, manualEntryKey, backupCodes];
}
