import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exceptions.dart';
import '../data/auth_repository.dart';
import '../services/oauth_service.dart';
import 'auth_provider.dart';

enum AuthStep {
  login,
  register,
  activateRole,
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

  /// In-memory only: carries the already-verified password from login -> activateRole
  final String pendingUpgradePassword;
  final bool isLoading;
  final OAuthProviderType? activeOAuthProvider;
  final bool oauthOtpSent;
  final bool showRoleUpgradeCta;
  final String? alertMessage;
  final bool isErrorAlert;

  const AuthModalState({
    this.step = AuthStep.login,
    this.otpContext = OtpContext.auth,
    this.identifier = '',
    this.verifiedOtp = '',
    this.pendingUpgradePassword = '',
    this.isLoading = false,
    this.activeOAuthProvider,
    this.oauthOtpSent = false,
    this.showRoleUpgradeCta = false,
    this.alertMessage,
    this.isErrorAlert = false,
  });

  bool get isAnyLoading => isLoading || activeOAuthProvider != null;

  AuthModalState copyWith({
    AuthStep? step,
    OtpContext? otpContext,
    String? identifier,
    String? verifiedOtp,
    String? pendingUpgradePassword,
    bool clearPendingUpgradePassword = false,
    bool? isLoading,
    OAuthProviderType? activeOAuthProvider,
    bool clearOAuthProvider = false,
    bool? oauthOtpSent,
    bool? showRoleUpgradeCta,
    String? alertMessage,
    bool? isErrorAlert,
    bool clearAlert = false,
  }) {
    return AuthModalState(
      step: step ?? this.step,
      otpContext: otpContext ?? this.otpContext,
      identifier: identifier ?? this.identifier,
      verifiedOtp: verifiedOtp ?? this.verifiedOtp,
      pendingUpgradePassword: clearPendingUpgradePassword
          ? ''
          : (pendingUpgradePassword ?? this.pendingUpgradePassword),
      isLoading: isLoading ?? this.isLoading,
      activeOAuthProvider: clearOAuthProvider
          ? null
          : (activeOAuthProvider ?? this.activeOAuthProvider),
      oauthOtpSent: oauthOtpSent ?? this.oauthOtpSent,
      showRoleUpgradeCta: showRoleUpgradeCta ?? this.showRoleUpgradeCta,
      alertMessage: clearAlert ? null : (alertMessage ?? this.alertMessage),
      isErrorAlert: isErrorAlert ?? this.isErrorAlert,
    );
  }
}

final authModalProvider =
    StateNotifierProvider.autoDispose<AuthModalNotifier, AuthModalState>((ref) {
      return AuthModalNotifier(
        ref.watch(authRepositoryProvider),
        ref.watch(oauthServiceProvider),
        ref,
      );
    });

class AuthModalNotifier extends StateNotifier<AuthModalState> {
  final AuthRepository _repo;
  final OAuthService _oauth;
  final Ref _ref;

  AuthModalNotifier(this._repo, this._oauth, this._ref)
    : super(const AuthModalState());

  void setStep(AuthStep step) {
    state = state.copyWith(
      step: step,
      clearAlert: true,
      showRoleUpgradeCta: false,
      clearPendingUpgradePassword: step != AuthStep.activateRole,
    );
  }

  void clearAlert() =>
      state = state.copyWith(clearAlert: true, showRoleUpgradeCta: false);

  void resetOAuthPhoneEntry() =>
      state = state.copyWith(oauthOtpSent: false, clearAlert: true);

  ApiException _toApiException(Object e) {
    if (e is ApiException) return e;
    if (e is DioException) return ApiException.fromDioException(e);
    return ApiException(e.toString().replaceFirst('Exception: ', ''));
  }

  // 1. LOGIN ROUTE (Sends appContext: 'CUSTOMER' & handles 403 ROLE_NOT_ENABLED)
  Future<bool> login(String identifier, String password) async {
    if (state.isAnyLoading) return false;
    final trimmedId = identifier.trim();

    state = state.copyWith(
      isLoading: true,
      identifier: trimmedId,
      clearAlert: true,
      showRoleUpgradeCta: false,
    );

    try {
      final result = await _repo.login(
        identifier: trimmedId,
        password: password,
      );

      if (result.needsVerification) {
        state = state.copyWith(
          isLoading: false,
          step: AuthStep.otp,
          otpContext: OtpContext.auth,
          alertMessage: 'Необходимо подтвердить аккаунт. Код отправлен.',
          isErrorAlert: false,
        );
        return false;
      }

      await _ref.read(authControllerProvider).saveAuthSession(result);

      state = state.copyWith(
        isLoading: false,
        clearPendingUpgradePassword: true,
      );
      return true;
    } catch (e) {
      final apiErr = _toApiException(e);

      // Existing Worker account logging into Customer app -> offer 1-step Customer activation
      if (apiErr.isRoleNotEnabled) {
        state = state.copyWith(
          isLoading: false,
          step: AuthStep.activateRole,
          identifier: trimmedId,
          pendingUpgradePassword: password,
          clearAlert: true,
          showRoleUpgradeCta: false,
        );
        return false;
      }

      state = state.copyWith(
        isLoading: false,
        alertMessage: apiErr.message,
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 1b. ACTIVATE CUSTOMER PROFILE FOR EXISTING WORKER ACCOUNT
  Future<void> activateCustomerProfile({
    required String firstName,
    required String lastName,
  }) async {
    if (state.isAnyLoading) return;

    if (state.identifier.isEmpty || state.pendingUpgradePassword.isEmpty) {
      state = state.copyWith(
        step: AuthStep.register,
        clearPendingUpgradePassword: true,
        alertMessage: 'Введите номер телефона и пароль от вашего аккаунта.',
        isErrorAlert: true,
      );
      return;
    }

    await registerUser(
      firstName: firstName,
      lastName: lastName,
      identifier: state.identifier,
      password: state.pendingUpgradePassword,
    );
  }

  // 2. OAUTH LOGIN / REGISTER (YANDEX ID, VK ID, MAIL.RU)
  Future<bool> loginWithOAuth(
    OAuthProviderType provider, {
    bool termsAccepted = false,
  }) async {
    if (state.isAnyLoading) return false;

    state = state.copyWith(
      activeOAuthProvider: provider,
      clearAlert: true,
      showRoleUpgradeCta: false,
    );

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
        return false;
      }

      state = state.copyWith(clearOAuthProvider: true);
      return true;
    } on OAuthCancelledException {
      state = state.copyWith(clearOAuthProvider: true);
      return false;
    } catch (e) {
      final apiErr = _toApiException(e);
      state = state.copyWith(
        clearOAuthProvider: true,
        alertMessage: apiErr.message,
        isErrorAlert: true,
        showRoleUpgradeCta: apiErr.isRoleNotEnabled,
      );
      return false;
    }
  }

  // 2b. SEND SMS OTP FOR OAUTH PHONE COMPLETION
  Future<bool> sendOAuthPhoneOtp(String mobile) async {
    if (state.isAnyLoading) return false;
    final trimmed = mobile.trim();
    if (trimmed.isEmpty) return false;

    state = state.copyWith(
      isLoading: true,
      identifier: trimmed,
      clearAlert: true,
    );
    try {
      final res = await _repo.sendOAuthPhoneOtp(trimmed);
      state = state.copyWith(
        isLoading: false,
        oauthOtpSent: true,
        alertMessage: res.message,
        isErrorAlert: false,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _toApiException(e).message,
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
    if (state.isAnyLoading) return false;

    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      final updatedUser = await _repo.completeOAuthOnboarding(
        mobile: mobile,
        otp: otp,
        termsAccepted: termsAccepted,
      );

      await _ref.read(authControllerProvider).updateCurrentUser(updatedUser);

      state = state.copyWith(isLoading: false, oauthOtpSent: false);
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _toApiException(e).message,
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 3. REGISTER ROUTE (Also handles Worker -> Customer role upgrade on same phone/email)
  Future<void> registerUser({
    required String firstName,
    required String lastName,
    required String identifier,
    required String password,
  }) async {
    if (state.isAnyLoading) return;
    final trimmedId = identifier.trim();

    state = state.copyWith(
      isLoading: true,
      identifier: trimmedId,
      clearAlert: true,
      showRoleUpgradeCta: false,
    );
    try {
      final result = await _repo.register(
        firstName: firstName.trim(),
        lastName: lastName.trim(),
        identifier: trimmedId,
        password: password,
        termsAccepted: true,
      );

      state = state.copyWith(
        isLoading: false,
        clearPendingUpgradePassword: true,
        step: AuthStep.otp,
        otpContext: OtpContext.register,
        alertMessage: result.message,
        isErrorAlert: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _toApiException(e).message,
        isErrorAlert: true,
      );
    }
  }

  // 4. FORGOT PASSWORD ROUTE
  Future<void> forgotPassword(String identifier) async {
    if (state.isAnyLoading) return;
    final trimmedId = identifier.trim();

    state = state.copyWith(
      isLoading: true,
      identifier: trimmedId,
      clearAlert: true,
    );
    try {
      final msg = await _repo.forgotPassword(trimmedId);
      state = state.copyWith(
        isLoading: false,
        step: AuthStep.otp,
        otpContext: OtpContext.reset,
        alertMessage: msg,
        isErrorAlert: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _toApiException(e).message,
        isErrorAlert: true,
      );
    }
  }

  // 5. RESEND OTP ROUTE
  Future<bool> resendOtp() async {
    if (state.isAnyLoading || state.identifier.isEmpty) return false;
    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      final res = await _repo.resendOtp(
        identifier: state.identifier,
        context: state.otpContext.name.toUpperCase(),
      );
      state = state.copyWith(
        isLoading: false,
        alertMessage: res.message,
        isErrorAlert: false,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _toApiException(e).message,
        isErrorAlert: true,
      );
      return false;
    }
  }

  // 6. VERIFY OTP ROUTE (Sends appContext: 'CUSTOMER')
  Future<bool> verifyOtp(String otp) async {
    if (state.isAnyLoading) return false;
    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      final result = await _repo.verifyOtp(
        identifier: state.identifier,
        otp: otp.trim(),
        context: state.otpContext.name.toUpperCase(),
      );

      if (state.otpContext == OtpContext.reset) {
        state = state.copyWith(
          isLoading: false,
          verifiedOtp: otp.trim(),
          step: AuthStep.resetPassword,
        );
        return false;
      }

      await _ref.read(authControllerProvider).saveAuthSession(result);
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      final apiErr = _toApiException(e);
      state = state.copyWith(
        isLoading: false,
        alertMessage: apiErr.message,
        isErrorAlert: true,
        showRoleUpgradeCta: apiErr.isRoleNotEnabled,
      );
      return false;
    }
  }

  // 7. RESET PASSWORD ROUTE
  Future<void> resetPassword(String newPassword) async {
    if (state.isAnyLoading) return;
    state = state.copyWith(isLoading: true, clearAlert: true);
    try {
      final msg = await _repo.resetPassword(
        identifier: state.identifier,
        otp: state.verifiedOtp,
        newPassword: newPassword,
      );

      state = state.copyWith(
        isLoading: false,
        step: AuthStep.login,
        alertMessage: '$msg. Теперь вы можете войти',
        isErrorAlert: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        alertMessage: _toApiException(e).message,
        isErrorAlert: true,
      );
    }
  }
}
