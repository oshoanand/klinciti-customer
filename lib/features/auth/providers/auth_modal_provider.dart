import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../services/oauth_service.dart';
import 'auth_provider.dart';

enum AuthStep {
  login,
  register,
  forgotPassword,
  otp,
  resetPassword,
  completeOAuth,
}

enum OtpContext { auth, register, reset }

class AuthModalState {
  final AuthStep step;
  final OtpContext otpContext;
  final String identifier;
  final String verifiedOtp;
  final bool isLoading;
  final OAuthProviderType? activeOAuthProvider;
  final bool oauthOtpSent;
  final String? alertMessage;
  final bool isErrorAlert;

  AuthModalState({
    this.step = AuthStep.login,
    this.otpContext = OtpContext.auth,
    this.identifier = '',
    this.verifiedOtp = '',
    this.isLoading = false,
    this.activeOAuthProvider,
    this.oauthOtpSent = false,
    this.alertMessage,
    this.isErrorAlert = false,
  });

  bool get isAnyLoading => isLoading || activeOAuthProvider != null;

  AuthModalState copyWith({
    AuthStep? step,
    OtpContext? otpContext,
    String? identifier,
    String? verifiedOtp,
    bool? isLoading,
    OAuthProviderType? activeOAuthProvider,
    bool clearOAuthProvider = false,
    bool? oauthOtpSent,
    String? alertMessage,
    bool? isErrorAlert,
    bool clearAlert = false,
  }) {
    return AuthModalState(
      step: step ?? this.step,
      otpContext: otpContext ?? this.otpContext,
      identifier: identifier ?? this.identifier,
      verifiedOtp: verifiedOtp ?? this.verifiedOtp,
      isLoading: isLoading ?? this.isLoading,
      activeOAuthProvider: clearOAuthProvider
          ? null
          : (activeOAuthProvider ?? this.activeOAuthProvider),
      oauthOtpSent: oauthOtpSent ?? this.oauthOtpSent,
      alertMessage: clearAlert ? null : (alertMessage ?? this.alertMessage),
      isErrorAlert: isErrorAlert ?? this.isErrorAlert,
    );
  }
}

final authModalProvider =
    StateNotifierProvider.autoDispose<AuthModalNotifier, AuthModalState>((ref) {
      return AuthModalNotifier(
        ref.watch(apiClientProvider),
        ref.watch(oauthServiceProvider),
        ref,
      );
    });

class AuthModalNotifier extends StateNotifier<AuthModalState> {
  final ApiClient _api;
  final OAuthService _oauth;
  final Ref _ref;

  AuthModalNotifier(this._api, this._oauth, this._ref)
    : super(AuthModalState());

  void setStep(AuthStep step) =>
      state = state.copyWith(step: step, clearAlert: true);

  void clearAlert() => state = state.copyWith(clearAlert: true);

  void resetOAuthPhoneEntry() =>
      state = state.copyWith(oauthOtpSent: false, clearAlert: true);

  String _extractErrorMessage(Object e) {
    if (e is ApiException) return e.message;
    if (e is DioException) return ApiException.fromDioException(e).message;
    return e.toString().replaceFirst('Exception: ', '');
  }

  // 1. LOGIN ROUTE
  Future<bool> login(String identifier, String password) async {
    state = state.copyWith(
      isLoading: true,
      identifier: identifier,
      clearAlert: true,
    );
    try {
      final res = await _api.dio.post(
        '/auth/login',
        data: {'identifier': identifier, 'password': password},
      );

      if (res.data['needsVerification'] == true) {
        state = state.copyWith(
          isLoading: false,
          step: AuthStep.otp,
          otpContext: OtpContext.auth,
          alertMessage: 'Необходимо подтвердить аккаунт. Код отправлен.',
          isErrorAlert: false,
        );
        return false;
      }

      await _ref.read(authControllerProvider).saveSession(res.data);

      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 2. OAUTH LOGIN / REGISTER (YANDEX ID, VK ID, MAIL.RU)
  Future<bool> loginWithOAuth(
    OAuthProviderType provider, {
    bool termsAccepted = false,
  }) async {
    if (state.isAnyLoading) return false;

    state = state.copyWith(activeOAuthProvider: provider, clearAlert: true);

    try {
      final authResult = await _oauth.authenticate(provider);

      final requiresOnboarding = await _ref
          .read(authControllerProvider)
          .exchangeOAuth(
            authResult.toExchangePayload(termsAccepted: termsAccepted),
          );

      if (requiresOnboarding) {
        final user = _ref.read(currentUserProvider);
        final existingMobile = (user?['mobile'] ?? '').toString().trim();

        state = state.copyWith(
          clearOAuthProvider: true,
          step: AuthStep.completeOAuth,
          identifier: existingMobile,
          oauthOtpSent: false,
          clearAlert: true,
        );
        return false; // Keep modal open for phone + terms completion
      }

      state = state.copyWith(clearOAuthProvider: true);
      return true; // Fully completed -> close modal
    } on OAuthCancelledException {
      state = state.copyWith(clearOAuthProvider: true);
      return false;
    } catch (e) {
      state = state.copyWith(
        clearOAuthProvider: true,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 2b. SEND SMS OTP FOR OAUTH PHONE COMPLETION
  Future<bool> sendOAuthPhoneOtp(String mobile) async {
    final trimmed = mobile.trim();
    if (trimmed.isEmpty) return false;

    state = state.copyWith(
      isLoading: true,
      identifier: trimmed,
      clearAlert: true,
    );
    try {
      await _api.dio.post(
        '/auth/oauth/send-phone-otp',
        data: {'mobile': trimmed},
      );
      state = state.copyWith(
        isLoading: false,
        oauthOtpSent: true,
        alertMessage: 'Код подтверждения отправлен по SMS',
        isErrorAlert: false,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 2c. COMPLETE OAUTH ONBOARDING (PATCH /api/auth/oauth/complete)
  Future<bool> completeOAuthOnboarding({
    String? mobile,
    String? otp,
    required bool termsAccepted,
  }) async {
    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      final res = await _api.dio.patch(
        '/auth/oauth/complete',
        data: <String, dynamic>{
          if (mobile != null && mobile.trim().isNotEmpty)
            'mobile': mobile.trim(),
          if (otp != null && otp.trim().isNotEmpty) 'otp': otp.trim(),
          'termsAccepted': termsAccepted,
        },
      );

      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final updatedUser = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'] as Map)
          : <String, dynamic>{
              if (mobile != null && mobile.trim().isNotEmpty)
                'mobile': mobile.trim(),
              'terms_accepted': termsAccepted,
              'oauth_completed': true,
            };

      await _ref.read(authControllerProvider).updateCurrentUser(updatedUser);

      state = state.copyWith(isLoading: false, oauthOtpSent: false);
      return true; // Onboarding finished -> close modal
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 3. REGISTER ROUTE
  Future<void> registerUser({
    required String firstName,
    required String lastName,
    required String identifier,
    required String password,
  }) async {
    state = state.copyWith(
      isLoading: true,
      identifier: identifier,
      clearAlert: true,
    );
    try {
      await _api.dio.post(
        '/auth/register',
        data: {
          'firstName': firstName,
          'lastName': lastName,
          'identifier': identifier,
          'password': password,
          'role': 'CUSTOMER',
          'termsAccepted': true,
        },
      );

      state = state.copyWith(
        isLoading: false,
        step: AuthStep.otp,
        otpContext: OtpContext.register,
        alertMessage: 'Код отправлен. Подтвердите контактные данные',
        isErrorAlert: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
    }
  }

  // 4. FORGOT PASSWORD ROUTE
  Future<void> forgotPassword(String identifier) async {
    state = state.copyWith(
      isLoading: true,
      identifier: identifier,
      clearAlert: true,
    );
    try {
      await _api.dio.post(
        '/auth/forgot-password',
        data: {'identifier': identifier},
      );
      state = state.copyWith(
        isLoading: false,
        step: AuthStep.otp,
        otpContext: OtpContext.reset,
        alertMessage: 'Код для сброса пароля отправлен',
        isErrorAlert: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
    }
  }

  // 5. RESEND OTP ROUTE
  Future<bool> resendOtp() async {
    if (state.identifier.isEmpty) return false;
    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      await _api.dio.post(
        '/auth/resend-otp',
        data: {
          'identifier': state.identifier,
          'context': state.otpContext.name.toUpperCase(),
        },
      );
      state = state.copyWith(
        isLoading: false,
        alertMessage: 'Новый код подтверждения отправлен',
        isErrorAlert: false,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 6. VERIFY OTP ROUTE
  Future<bool> verifyOtp(String otp) async {
    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      final res = await _api.dio.post(
        '/auth/verify-otp',
        data: {
          'identifier': state.identifier,
          'otp': otp,
          'context': state.otpContext.name.toUpperCase(),
        },
      );

      if (state.otpContext == OtpContext.reset) {
        state = state.copyWith(
          isLoading: false,
          verifiedOtp: otp,
          step: AuthStep.resetPassword,
        );
        return false;
      } else {
        await _ref.read(authControllerProvider).saveSession(res.data);

        state = state.copyWith(isLoading: false);
        return true;
      }
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 7. RESET PASSWORD ROUTE
  Future<void> resetPassword(String newPassword) async {
    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      await _api.dio.post(
        '/auth/reset-password',
        data: {
          'identifier': state.identifier,
          'otp': state.verifiedOtp,
          'newPassword': newPassword,
        },
      );

      state = state.copyWith(
        isLoading: false,
        step: AuthStep.login,
        alertMessage: 'Пароль успешно изменен. Теперь вы можете войти',
        isErrorAlert: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _extractErrorMessage(e),
        isErrorAlert: true,
      );
    }
  }
}
