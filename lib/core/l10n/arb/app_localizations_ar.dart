// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'SCRIPE Coach';

  @override
  String get loginTitle => 'تسجيل الدخول';

  @override
  String get loginEmailLabel => 'البريد الإلكتروني';

  @override
  String get loginUsernameLabel => 'اسم المستخدم أو البريد الإلكتروني';

  @override
  String get loginPasswordLabel => 'كلمة المرور';

  @override
  String get loginSubmit => 'تسجيل الدخول';

  @override
  String get errorNetwork => 'خطأ في الشبكة. يرجى التحقق من اتصالك بالإنترنت.';

  @override
  String get errorTimeout => 'انتهت مهلة الطلب. يرجى المحاولة مرة أخرى.';

  @override
  String get errorServer => 'حدث خطأ من جانبنا. يرجى المحاولة مرة أخرى لاحقًا.';

  @override
  String get errorValidation =>
      'يرجى التحقق من البيانات المدخلة والمحاولة مرة أخرى.';

  @override
  String get errorUnknown => 'حدث خطأ ما. يرجى المحاولة مرة أخرى.';

  @override
  String get errorAuthInvalidCredentials =>
      'اسم المستخدم أو كلمة المرور غير صحيحة.';

  @override
  String get errorAuthAccountLocked =>
      'تم قفل هذا الحساب. يرجى التواصل مع مسؤول مؤسستك.';

  @override
  String get errorAuthAccountDeactivated =>
      'تم إلغاء تفعيل هذا الحساب. يرجى التواصل مع مسؤول مؤسستك.';

  @override
  String get errorTwoFactorInvalidCode =>
      'هذا الرمز غير صحيح. يرجى المحاولة مرة أخرى.';

  @override
  String get errorTwoFactorCodeAlreadyUsed =>
      'تم استخدام هذا الرمز من قبل. يرجى إدخال رمز جديد والمحاولة مرة أخرى.';

  @override
  String get errorTwoFactorNotEnabled =>
      'التحقق بخطوتين غير مفعّل حاليًا لهذا الحساب.';

  @override
  String get errorSessionRevoked =>
      'انتهت صلاحية جلستك أو تم إلغاؤها. يرجى تسجيل الدخول مرة أخرى.';

  @override
  String get errorOfflineLeaseExpired =>
      'انتهت مهلة الوصول دون اتصال. يرجى الاتصال بالإنترنت وتسجيل الدخول مرة أخرى للمتابعة.';

  @override
  String loginQuarantinedNotice(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'تم حفظ $count عنصر غير متزامن بأمان وستتم مزامنتها عند تسجيل الدخول.',
      many:
          'تم حفظ $count عنصرًا غير متزامن بأمان وستتم مزامنتها عند تسجيل الدخول.',
      few:
          'تم حفظ $count عناصر غير متزامنة بأمان وستتم مزامنتها عند تسجيل الدخول.',
      two: 'تم حفظ عنصرين غير متزامنين بأمان وستتم مزامنتهما عند تسجيل الدخول.',
      one: 'تم حفظ عنصر واحد غير متزامن بأمان وستتم مزامنته عند تسجيل الدخول.',
      zero: '',
    );
    return '$_temp0';
  }

  @override
  String get twoFactorTitle => 'التحقق بخطوتين';

  @override
  String get twoFactorCodeLabel => 'رمز التحقق';

  @override
  String get twoFactorSubmit => 'تحقق';

  @override
  String get lockedTitle => 'مقفل';

  @override
  String get lockedMessage => 'تم قفل جلستك بسبب عدم النشاط.';

  @override
  String get lockedReauthButton => 'تسجيل الدخول مرة أخرى';

  @override
  String get offlineBanner =>
      'أنت غير متصل بالإنترنت. قد لا تتوفر بعض الميزات.';

  @override
  String get settingsTitle => 'الإعدادات';

  @override
  String get settingsLanguage => 'اللغة';

  @override
  String get settingsTheme => 'المظهر';

  @override
  String get logout => 'تسجيل الخروج';

  @override
  String get homeTitle => 'الرئيسية';

  @override
  String get homeSyncStatusStub => 'حالة المزامنة: محدثة';

  @override
  String get settingsThemeSystem => 'النظام';

  @override
  String get settingsThemeLight => 'فاتح';

  @override
  String get settingsThemeDark => 'داكن';

  @override
  String get settingsAbout => 'حول التطبيق';

  @override
  String settingsVersion(String version) {
    return 'الإصدار $version';
  }

  @override
  String playersCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count لاعب',
      many: '$count لاعبًا',
      few: '$count لاعبين',
      two: 'لاعبان',
      one: 'لاعب واحد',
      zero: 'لا لاعبين',
    );
    return '$_temp0';
  }

  @override
  String get errorPasswordMismatch => 'كلمات المرور غير متطابقة.';

  @override
  String get errorPasswordPolicyNotMet =>
      'كلمة المرور لا تستوفي متطلبات الأمان.';

  @override
  String get errorOtpInvalidOrExpired =>
      'رمز التحقق غير صالح أو منتهي الصلاحية.';

  @override
  String get errorMustChangePassword => 'يجب تحديث كلمة المرور قبل المتابعة.';

  @override
  String get errorMfaEnrollmentRequired =>
      'مطلوب إعداد التحقق بخطوتين قبل المتابعة.';

  @override
  String get onboardingForceChangeTitle => 'مطلوب تحديث كلمة المرور';

  @override
  String get onboardingMfaEnrollTitle => 'مطلوب إعداد التحقق بخطوتين';
}
