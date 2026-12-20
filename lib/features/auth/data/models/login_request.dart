import 'package:json_annotation/json_annotation.dart';

part 'login_request.g.dart';

/// Wire-identical to the real backend request DTO
/// (`Identity.Application.DTOs.Auth.LoginRequest`,
/// `SCRIPE-Backend/src/Modules/Identity/Identity.Application/DTOs/Auth/LoginRequest.cs:8-12`):
///
/// ```csharp
/// public sealed record LoginRequest(
///     [Required] string Username,
///     [Required] string Password,
///     string? DeviceInfo
/// );
/// ```
///
/// Two deliberate departures from a generic "login form" DTO, both because
/// the backend genuinely has no other shape to bind to:
///
/// - The field is `username`, not `email`. `CustomerAccountLoginCommandHandler.Handle`
///   resolves it via `IUserRepository.GetByUsernameOrEmailAsync`, so an
///   email address works too -- it is just not a separate field.
/// - There is a single free-form `deviceInfo` string, not a `deviceId` /
///   `deviceName` pair. The backend only ever stores it verbatim on the
///   issued `RefreshToken.DeviceInfo` for session-list display; callers
///   compose whatever string they want (this app should combine
///   `TokenVault.obtainDeviceId()` with a platform label before calling
///   `AuthApi.login`, since that composition is a policy choice for the
///   caller, not something this DTO should hardcode).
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
