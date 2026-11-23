import 'package:equatable/equatable.dart';
import 'package:json_annotation/json_annotation.dart';

part 'confirm_two_factor_response.g.dart';

/// Response payload returned by `POST /api/v1/auth/user/2fa/confirm`.
@JsonSerializable()
class ConfirmTwoFactorResponse extends Equatable {
  const ConfirmTwoFactorResponse({
    this.message = '',
    this.refreshRequired = true,
  });

  @JsonKey(defaultValue: '')
  final String message;

  /// Indicates that an access token refresh is required to clear any
  /// pending `mfa_enroll=true` claim.
  @JsonKey(defaultValue: true)
  final bool refreshRequired;

  factory ConfirmTwoFactorResponse.fromJson(Map<String, dynamic> json) =>
      _$ConfirmTwoFactorResponseFromJson(json);

  Map<String, dynamic> toJson() => _$ConfirmTwoFactorResponseToJson(this);

  @override
  List<Object?> get props => [message, refreshRequired];
}
