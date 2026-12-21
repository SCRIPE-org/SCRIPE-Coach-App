import 'package:json_annotation/json_annotation.dart';

part 'login_request.g.dart';

/// Customer account credentials sent to POST /auth/customer-account/login.
///
/// The backend accepts an email address or username in `username` through
/// `ICustomerAccountRepository.GetByUsernameOrEmailAsync`. The app sends
/// optional device metadata in `deviceInfo` and leaves `staySignedIn` out
/// so the backend LoginRequest default of false applies.
@JsonSerializable()
class LoginRequest {
  const LoginRequest({
    required this.username,
    required this.password,
    this.deviceInfo,
  });

  final String username;
  final String password;
  final String? deviceInfo;

  factory LoginRequest.fromJson(Map<String, dynamic> json) =>
      _$LoginRequestFromJson(json);

  Map<String, dynamic> toJson() => _$LoginRequestToJson(this);
}
