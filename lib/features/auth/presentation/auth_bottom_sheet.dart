import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_auth/smart_auth.dart';

import '../providers/auth_modal_provider.dart';
import '../providers/auth_provider.dart';
import '../services/oauth_service.dart';

Future<void> showAuthBottomSheet(
  BuildContext context, {
  AuthStep initialStep = AuthStep.login,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (context) => AuthBottomSheet(initialStep: initialStep),
  );
}

Future<void> showOAuthCompletionSheet(BuildContext context) {
  return showAuthBottomSheet(context, initialStep: AuthStep.completeOAuth);
}

class AuthBottomSheet extends ConsumerStatefulWidget {
  final AuthStep initialStep;

  const AuthBottomSheet({super.key, this.initialStep = AuthStep.login});

  @override
  ConsumerState<AuthBottomSheet> createState() => _AuthBottomSheetState();
}

class _AuthBottomSheetState extends ConsumerState<AuthBottomSheet> {
  // Separate GlobalKeys prevent AnimatedSwitcher duplicate GlobalKey crashes
  final _loginFormKey = GlobalKey<FormState>();
  final _registerFormKey = GlobalKey<FormState>();
  final _activateRoleFormKey = GlobalKey<FormState>();
  final _forgotFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();

  // Controllers
  final _identifierCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();

  bool _termsAccepted = false;
  bool _termsError = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialStep != AuthStep.login) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(authModalProvider.notifier).setStep(widget.initialStep);
        }
      });
    }
  }

  // --- VALIDATORS (Matching Backend Zod Rules) ---
  String? _validateIdentifier(String? val) {
    if (val == null || val.trim().isEmpty) return 'Поле обязательно';
    final trimmed = val.trim();
    final isEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(trimmed);
    if (isEmail) return null;
    final cleanedPhone = trimmed.replaceAll(RegExp(r'[\s\-\(\)\+]'), '');
    final isPhone = RegExp(r'^(7|8)\d{10}$').hasMatch(cleanedPhone);
    if (isPhone) return null;
    return 'Введите корректный email или номер телефона';
  }

  String? _validatePassword(String? val) {
    if (val == null || val.length < 8) return 'Минимум 8 символов';
    if (!RegExp(r'^[a-zA-Z0-9]+$').hasMatch(val)) return 'Только буквы и цифры';
    return null;
  }

  String? _validateName(String? val, String fieldLabel) {
    if (val == null || val.trim().length < 2) {
      return '$fieldLabel (мин. 2 символа)';
    }
    return null;
  }

  @override
  void dispose() {
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    super.dispose();
  }

  GlobalKey<FormState>? _activeFormKey(AuthStep step) {
    switch (step) {
      case AuthStep.login:
        return _loginFormKey;
      case AuthStep.register:
        return _registerFormKey;
      case AuthStep.activateRole:
        return _activateRoleFormKey;
      case AuthStep.forgotPassword:
        return _forgotFormKey;
      case AuthStep.resetPassword:
        return _resetFormKey;
      case AuthStep.otp:
      case AuthStep.completeOAuth:
        return null;
    }
  }

  Future<void> _submit(AuthModalState state) async {
    final activeKey = _activeFormKey(state.step);
    if (activeKey != null && !(activeKey.currentState?.validate() ?? false)) {
      return;
    }

    final notifier = ref.read(authModalProvider.notifier);
    bool shouldClose = false;

    if (state.step == AuthStep.login) {
      shouldClose = await notifier.login(
        _identifierCtrl.text.trim(),
        _passwordCtrl.text,
      );
    } else if (state.step == AuthStep.register) {
      if (!_termsAccepted) {
        setState(() => _termsError = true);
        return;
      }
      await notifier.registerUser(
        firstName: _firstNameCtrl.text.trim(),
        lastName: _lastNameCtrl.text.trim(),
        identifier: _identifierCtrl.text.trim(),
        password: _passwordCtrl.text,
      );
    } else if (state.step == AuthStep.activateRole) {
      if (!_termsAccepted) {
        setState(() => _termsError = true);
        return;
      }
      await notifier.activateCustomerProfile(
        firstName: _firstNameCtrl.text.trim(),
        lastName: _lastNameCtrl.text.trim(),
      );
    } else if (state.step == AuthStep.forgotPassword) {
      await notifier.forgotPassword(_identifierCtrl.text.trim());
    } else if (state.step == AuthStep.resetPassword) {
      await notifier.resetPassword(_passwordCtrl.text);
    }

    if (shouldClose && mounted) Navigator.pop(context);
  }

  Future<void> _handleOAuth(OAuthProviderType provider) async {
    final state = ref.read(authModalProvider);
    final notifier = ref.read(authModalProvider.notifier);

    final shouldClose = await notifier.loginWithOAuth(
      provider,
      termsAccepted: state.step == AuthStep.register ? _termsAccepted : false,
    );
    if (shouldClose && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authModalProvider);
    final notifier = ref.read(authModalProvider.notifier);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return Container(
      margin: EdgeInsets.only(bottom: bottomInset, top: 40),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.only(top: 16, right: 16),
              child: IconButton(
                icon: const Icon(LucideIcons.x, color: Colors.grey),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, 8, 24, bottomPadding + 8),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                transitionBuilder: (Widget child, Animation<double> animation) {
                  return SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.05, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  );
                },
                child: _buildCurrentStep(state, notifier),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentStep(AuthModalState state, AuthModalNotifier notifier) {
    switch (state.step) {
      case AuthStep.login:
        return KeyedSubtree(
          key: const ValueKey(AuthStep.login),
          child: _buildLoginForm(state, notifier),
        );
      case AuthStep.register:
        return KeyedSubtree(
          key: const ValueKey(AuthStep.register),
          child: _buildRegisterForm(state, notifier),
        );
      case AuthStep.activateRole:
        return KeyedSubtree(
          key: const ValueKey(AuthStep.activateRole),
          child: _buildActivateRoleForm(state, notifier),
        );
      case AuthStep.forgotPassword:
        return KeyedSubtree(
          key: const ValueKey(AuthStep.forgotPassword),
          child: _buildForgotPasswordForm(state, notifier),
        );
      case AuthStep.otp:
        return _OtpFormWidget(
          key: const ValueKey(AuthStep.otp),
          state: state,
          notifier: notifier,
          onClose: () => Navigator.pop(context),
          alertWidget: _buildAlert(state, notifier),
        );
      case AuthStep.resetPassword:
        return KeyedSubtree(
          key: const ValueKey(AuthStep.resetPassword),
          child: _buildResetPasswordForm(state, notifier),
        );
      case AuthStep.completeOAuth:
        return _OAuthCompleteStepWidget(
          key: const ValueKey(AuthStep.completeOAuth),
          state: state,
          notifier: notifier,
          alertWidget: _buildAlert(state, notifier),
          onCompleted: () => Navigator.pop(context),
        );
    }
  }

  // ==========================================
  // STEP 1: LOGIN
  // ==========================================
  Widget _buildLoginForm(AuthModalState state, AuthModalNotifier notifier) {
    return Form(
      key: _loginFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Вход в аккаунт',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Введите ваш номер телефона или почту для продолжения',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 24),

          _buildAlert(state, notifier),

          _buildTextField(
            'Телефон или почта',
            _identifierCtrl,
            validator: _validateIdentifier,
          ),
          const SizedBox(height: 16),

          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: state.isAnyLoading
                  ? null
                  : () => notifier.setStep(AuthStep.forgotPassword),
              child: const Text(
                'Забыли пароль?',
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ),
          ),

          _buildTextField(
            'Пароль',
            _passwordCtrl,
            isPassword: true,
            validator: _validatePassword,
          ),
          const SizedBox(height: 24),

          _buildSubmitButton(state, 'Войти'),

          const SizedBox(height: 28),
          _buildOAuthSection(state),

          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Нет аккаунта? ',
                style: TextStyle(color: Colors.grey, fontSize: 14),
              ),
              GestureDetector(
                onTap: state.isAnyLoading
                    ? null
                    : () => notifier.setStep(AuthStep.register),
                child: const Text(
                  'Зарегистрироваться',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ==========================================
  // STEP 2: REGISTER
  // ==========================================
  Widget _buildRegisterForm(AuthModalState state, AuthModalNotifier notifier) {
    return Form(
      key: _registerFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Создать аккаунт',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Введите ваши данные. Если вы уже исполнитель Klinciti, укажите ваш действующий номер и пароль.',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 24),

          _buildAlert(state, notifier),

          Row(
            children: [
              Expanded(
                child: _buildTextField(
                  'Имя',
                  _firstNameCtrl,
                  validator: (v) => _validateName(v, 'Введите имя'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildTextField(
                  'Фамилия',
                  _lastNameCtrl,
                  validator: (v) => _validateName(v, 'Введите фамилию'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildTextField(
            'Телефон или почта',
            _identifierCtrl,
            validator: _validateIdentifier,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            'Пароль',
            _passwordCtrl,
            isPassword: true,
            validator: _validatePassword,
          ),

          const SizedBox(height: 20),
          _buildTermsCheckbox(),

          const SizedBox(height: 24),
          _buildSubmitButton(state, 'Зарегистрироваться'),

          const SizedBox(height: 24),
          _buildOAuthSection(state),

          const SizedBox(height: 24),
          Center(
            child: GestureDetector(
              onTap: state.isAnyLoading
                  ? null
                  : () => notifier.setStep(AuthStep.login),
              child: const Text(
                'Уже есть аккаунт? Войти',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ==========================================
  // STEP 2B: ACTIVATE CUSTOMER ROLE (ON 403 ROLE_NOT_ENABLED)
  // ==========================================
  Widget _buildActivateRoleForm(
    AuthModalState state,
    AuthModalNotifier notifier,
  ) {
    return Form(
      key: _activateRoleFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 52,
              width: 52,
              decoration: BoxDecoration(
                color: const Color(0xFFE0F2FE),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                LucideIcons.user_plus,
                color: Color(0xFF0284C7),
                size: 26,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Подключить профиль клиента',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F9FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFBAE6FD)),
            ),
            child: Text(
              'Аккаунт ${state.identifier} уже зарегистрирован как исполнитель Klinciti. '
              'Подключите профиль клиента — ваш номер и пароль сохранятся.',
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF0C4A6E),
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 20),

          _buildAlert(state, notifier),

          Row(
            children: [
              Expanded(
                child: _buildTextField(
                  'Имя',
                  _firstNameCtrl,
                  validator: (v) => _validateName(v, 'Введите имя'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildTextField(
                  'Фамилия',
                  _lastNameCtrl,
                  validator: (v) => _validateName(v, 'Введите фамилию'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          _buildTermsCheckbox(),

          const SizedBox(height: 24),
          _buildSubmitButton(state, 'Подключить и получить код'),
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              onPressed: state.isAnyLoading
                  ? null
                  : () => notifier.setStep(AuthStep.login),
              child: const Text(
                'Вернуться ко входу',
                style: TextStyle(
                  color: Colors.grey,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ==========================================
  // STEP 3: FORGOT PASSWORD
  // ==========================================
  Widget _buildForgotPasswordForm(
    AuthModalState state,
    AuthModalNotifier notifier,
  ) {
    return Form(
      key: _forgotFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            height: 56,
            width: 56,
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              LucideIcons.key_round,
              color: Color(0xFF0F172A),
              size: 28,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Восстановление пароля',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Введите ваш email или номер телефона, и мы отправим вам код для сброса пароля.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 14),
          ),
          const SizedBox(height: 32),

          _buildAlert(state, notifier),

          _buildTextField(
            '+7 (999) 000-00-00 или email',
            _identifierCtrl,
            validator: _validateIdentifier,
          ),
          const SizedBox(height: 24),

          _buildSubmitButton(state, 'Получить код'),
          const SizedBox(height: 24),
          TextButton(
            onPressed: state.isAnyLoading
                ? null
                : () => notifier.setStep(AuthStep.login),
            child: const Text(
              'Вернуться ко входу',
              style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ==========================================
  // STEP 5: RESET PASSWORD
  // ==========================================
  Widget _buildResetPasswordForm(
    AuthModalState state,
    AuthModalNotifier notifier,
  ) {
    return Form(
      key: _resetFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Новый пароль',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Придумайте надежный пароль для вашего аккаунта.',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 24),

          _buildAlert(state, notifier),

          const Text(
            'НОВЫЙ ПАРОЛЬ',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 6),
          _buildTextField(
            '••••••••',
            _passwordCtrl,
            isPassword: true,
            validator: _validatePassword,
          ),

          const SizedBox(height: 16),
          const Text(
            'ПОВТОРИТЕ ПАРОЛЬ',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 6),
          _buildTextField(
            '••••••••',
            _confirmPasswordCtrl,
            isPassword: true,
            validator: (v) {
              if (v != _passwordCtrl.text) return 'Пароли не совпадают';
              return null;
            },
          ),

          const SizedBox(height: 32),
          _buildSubmitButton(state, 'Сохранить пароль'),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // --- SHARED TERMS CHECKBOX ---
  Widget _buildTermsCheckbox() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: Checkbox(
            value: _termsAccepted,
            activeColor: const Color(0xFF0F172A),
            onChanged: (val) {
              setState(() {
                _termsAccepted = val ?? false;
                _termsError = false;
              });
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Я принимаю Пользовательское соглашение и Политику обработки данных.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              if (_termsError)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Необходимо принять соглашение',
                    style: TextStyle(
                      color: Colors.red,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // --- OAUTH SECTION (YANDEX ID + VK ID + MAIL.RU) ---

  Widget _buildOAuthSection(AuthModalState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Или продолжить через',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.grey,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _buildOAuthBtn(
                text: 'Яндекс',
                bg: Colors.white,
                fg: Colors.black,
                borderColor: Colors.grey.shade300,
                isLoading:
                    state.activeOAuthProvider == OAuthProviderType.yandex,
                isDisabled: state.isAnyLoading,
                onTap: () => _handleOAuth(OAuthProviderType.yandex),
                customIcon: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFC3F1D),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Я',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'sans-serif',
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildOAuthBtn(
                text: 'ВКонтакте',
                bg: const Color(0xFF0077FF),
                fg: Colors.white,
                borderColor: const Color(0xFF0077FF),
                isLoading: state.activeOAuthProvider == OAuthProviderType.vk,
                isDisabled: state.isAnyLoading,
                onTap: () => _handleOAuth(OAuthProviderType.vk),
                customIcon: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'VK',
                    style: TextStyle(
                      color: Color(0xFF0077FF),
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      fontFamily: 'sans-serif',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildOAuthBtn(
          text: 'Войти через Mail.ru',
          bg: const Color(0xFF005FF9),
          fg: Colors.white,
          borderColor: const Color(0xFF005FF9),
          isLoading: state.activeOAuthProvider == OAuthProviderType.mailRu,
          isDisabled: state.isAnyLoading,
          onTap: () => _handleOAuth(OAuthProviderType.mailRu),
          customIcon: Container(
            width: 20,
            height: 20,
            decoration: const BoxDecoration(
              color: Color(0xFFFFC107),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: const Text(
              '@',
              style: TextStyle(
                color: Color(0xFF005FF9),
                fontSize: 13,
                fontWeight: FontWeight.w900,
                height: 1.0,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // --- UI HELPERS ---

  Widget _buildTextField(
    String hint,
    TextEditingController ctrl, {
    bool isPassword = false,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: ctrl,
      obscureText: isPassword && _obscurePassword,
      validator: validator,
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: Colors.grey.shade100,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  _obscurePassword ? LucideIcons.eye : LucideIcons.eye_off,
                  size: 18,
                  color: Colors.grey.shade600,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              )
            : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildAlert(AuthModalState state, AuthModalNotifier notifier) {
    if (state.alertMessage == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: state.isErrorAlert ? Colors.red.shade50 : Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: state.isErrorAlert
              ? Colors.red.shade200
              : Colors.green.shade200,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                state.isErrorAlert
                    ? LucideIcons.circle_alert
                    : LucideIcons.circle_check,
                color: state.isErrorAlert ? Colors.red : Colors.green,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  state.alertMessage!,
                  style: TextStyle(
                    color: state.isErrorAlert
                        ? Colors.red.shade900
                        : Colors.green.shade900,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (state.showRoleUpgradeCta && state.step != AuthStep.register) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: state.isAnyLoading
                    ? null
                    : () => notifier.setStep(AuthStep.register),
                icon: const Icon(LucideIcons.user_plus, size: 15),
                label: const Text(
                  'Подключить профиль клиента',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSubmitButton(AuthModalState state, String text) {
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: ElevatedButton(
        onPressed: state.isAnyLoading ? null : () => _submit(state),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
        child: state.isLoading
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : Text(
                text,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
      ),
    );
  }

  Widget _buildOAuthBtn({
    required String text,
    required Color bg,
    required Color fg,
    required Color borderColor,
    required Widget customIcon,
    required VoidCallback onTap,
    bool isLoading = false,
    bool isDisabled = false,
  }) {
    return Opacity(
      opacity: (isDisabled && !isLoading) ? 0.6 : 1.0,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: isDisabled ? null : onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isLoading)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(color: fg, strokeWidth: 2),
                  )
                else ...[
                  customIcon,
                  const SizedBox(width: 8),
                  Text(
                    text,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// SEPARATE WIDGET FOR OTP TO HANDLE TIMER, SMS & SHAKE
// ==========================================
class _OtpFormWidget extends StatefulWidget {
  final AuthModalState state;
  final AuthModalNotifier notifier;
  final VoidCallback onClose;
  final Widget alertWidget;

  const _OtpFormWidget({
    super.key,
    required this.state,
    required this.notifier,
    required this.onClose,
    required this.alertWidget,
  });

  @override
  State<_OtpFormWidget> createState() => _OtpFormWidgetState();
}

class _OtpFormWidgetState extends State<_OtpFormWidget>
    with SingleTickerProviderStateMixin {
  final _otpCtrl = TextEditingController();
  final _focusNode = FocusNode();
  final _smartAuth = SmartAuth.instance;

  Timer? _timer;
  int _secondsLeft = 50;
  bool _canResend = false;
  bool _isShaking = false;

  late final AnimationController _shakeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  late final Animation<double> _shakeAnimation = Tween<double>(
    begin: 0,
    end: 1,
  ).animate(CurvedAnimation(parent: _shakeController, curve: Curves.linear));

  @override
  void initState() {
    super.initState();
    _startTimer();
    _listenForSms();

    _shakeController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (mounted) setState(() => _isShaking = false);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(context).requestFocus(_focusNode);
      }
    });
  }

  @override
  void didUpdateWidget(_OtpFormWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.isErrorAlert && !oldWidget.state.isErrorAlert) {
      setState(() => _isShaking = true);
      _shakeController.forward(from: 0);
      _otpCtrl.clear();
      FocusScope.of(context).requestFocus(_focusNode);
    }
  }

  Future<void> _listenForSms() async {
    try {
      final res = await _smartAuth.getSmsWithUserConsentApi();

      if (res.hasData && res.requireData.code != null && mounted) {
        setState(() {
          _otpCtrl.text = res.requireData.code!;
        });
        _submitOtp();
      }
    } catch (_) {
      // Allow manual entry if User Consent API is unavailable
    }
  }

  void _startTimer() {
    setState(() {
      _secondsLeft = 50;
      _canResend = false;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft > 0) {
        setState(() => _secondsLeft--);
      } else {
        setState(() => _canResend = true);
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _shakeController.dispose();
    _smartAuth.removeUserConsentApiListener();
    _timer?.cancel();
    _otpCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _submitOtp() async {
    if (_otpCtrl.text.length != 6 || widget.state.isLoading || _isShaking) {
      return;
    }

    widget.notifier.clearAlert();

    final shouldClose = await widget.notifier.verifyOtp(_otpCtrl.text.trim());
    if (shouldClose && mounted) {
      widget.onClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool hasError = widget.state.isErrorAlert;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          height: 56,
          width: 56,
          decoration: BoxDecoration(
            color: hasError
                ? Colors.red.withValues(alpha: 0.1)
                : const Color(0xFF0F172A).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(
            hasError ? LucideIcons.shield_alert : LucideIcons.shield_check,
            color: hasError ? Colors.red : const Color(0xFF0F172A),
            size: 28,
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Подтверждение',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'Мы отправили 6-значный проверочный код на\n${widget.state.identifier}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.grey, fontSize: 14, height: 1.4),
        ),
        const SizedBox(height: 32),

        widget.alertWidget,

        AnimatedBuilder(
          animation: _shakeAnimation,
          builder: (context, child) {
            final sineValue = math.sin(_shakeAnimation.value * math.pi * 4);
            return Transform.translate(
              offset: Offset(sineValue * 8, 0),
              child: child,
            );
          },
          child: GestureDetector(
            onTap: () => FocusScope.of(context).requestFocus(_focusNode),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: 0.0,
                  child: TextField(
                    controller: _otpCtrl,
                    focusNode: _focusNode,
                    readOnly: _isShaking,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 6,
                    onChanged: (val) {
                      if (hasError) widget.notifier.clearAlert();
                      setState(() {});
                      if (val.length == 6) _submitOtp();
                    },
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(6, (index) {
                    final isFocused =
                        _focusNode.hasFocus && _otpCtrl.text.length == index;
                    final hasValue = _otpCtrl.text.length > index;
                    final char = hasValue ? _otpCtrl.text[index] : '';

                    Color borderColor = Colors.transparent;
                    if (hasError) {
                      borderColor = Colors.red;
                    } else if (isFocused) {
                      borderColor = const Color(0xFF0F172A);
                    } else if (hasValue) {
                      borderColor = Colors.grey.shade400;
                    }

                    return Container(
                      width: 45,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: (isFocused || hasError)
                            ? Colors.white
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: borderColor,
                          width: (isFocused || hasError) ? 2 : 1,
                        ),
                      ),
                      child: Text(
                        char,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: hasError
                              ? Colors.red
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 24),

        Text(
          _canResend
              ? 'Код не пришел?'
              : 'Запросить новый код можно через 0:${_secondsLeft.toString().padLeft(2, '0')}',
          style: const TextStyle(color: Colors.grey, fontSize: 13),
        ),
        if (_canResend) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: (_isShaking || widget.state.isLoading)
                ? null
                : () async {
                    final ok = await widget.notifier.resendOtp();
                    if (ok && mounted) _startTimer();
                  },
            child: const Text(
              'Отправить код снова',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
        ],

        const SizedBox(height: 24),

        SizedBox(
          height: 48,
          width: double.infinity,
          child: ElevatedButton(
            onPressed:
                widget.state.isLoading ||
                    _isShaking ||
                    _otpCtrl.text.length != 6
                ? null
                : _submitOtp,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            child: widget.state.isLoading
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Text(
                    'Подтвердить код',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ==========================================
// POST-OAUTH PHONE & TERMS COMPLETION WIDGET
// ==========================================
class _OAuthCompleteStepWidget extends ConsumerStatefulWidget {
  final AuthModalState state;
  final AuthModalNotifier notifier;
  final Widget alertWidget;
  final VoidCallback onCompleted;

  const _OAuthCompleteStepWidget({
    super.key,
    required this.state,
    required this.notifier,
    required this.alertWidget,
    required this.onCompleted,
  });

  @override
  ConsumerState<_OAuthCompleteStepWidget> createState() =>
      _OAuthCompleteStepWidgetState();
}

class _OAuthCompleteStepWidgetState
    extends ConsumerState<_OAuthCompleteStepWidget> {
  final _phoneFormKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _smartAuth = SmartAuth.instance;

  Timer? _timer;
  int _secondsLeft = 0;
  bool _termsAccepted = false;
  bool _termsError = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    final existingMobile = (user?['mobile'] ?? '').toString().trim();
    if (existingMobile.isNotEmpty) {
      _phoneCtrl.text = existingMobile;
    }
    _termsAccepted = user?['terms_accepted'] == true;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _smartAuth.removeUserConsentApiListener();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  String? _validatePhone(String? val) {
    if (val == null || val.trim().isEmpty) return 'Введите номер телефона';
    final cleaned = val.replaceAll(RegExp(r'[\s\-\(\)\+]'), '');
    if (!RegExp(r'^(7|8)\d{10}$').hasMatch(cleaned)) {
      return 'Введите корректный номер (+7 999 000-00-00)';
    }
    return null;
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsLeft = 50);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft > 0) {
        setState(() => _secondsLeft--);
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> _listenForSms() async {
    try {
      final res = await _smartAuth.getSmsWithUserConsentApi();
      if (res.hasData && res.requireData.code != null && mounted) {
        setState(() => _otpCtrl.text = res.requireData.code!);
      }
    } catch (_) {
      // Allow manual entry if User Consent API is unavailable
    }
  }

  Future<void> _sendOtp() async {
    if (!(_phoneFormKey.currentState?.validate() ?? false)) return;
    final sent = await widget.notifier.sendOAuthPhoneOtp(_phoneCtrl.text);
    if (sent && mounted) {
      _otpCtrl.clear();
      _startCooldown();
      _listenForSms();
    }
  }

  Future<void> _submitCompletion({required bool needsPhoneVerification}) async {
    if (!_termsAccepted) {
      setState(() => _termsError = true);
      return;
    }

    if (needsPhoneVerification) {
      if (!(_phoneFormKey.currentState?.validate() ?? false)) return;
      if (_otpCtrl.text.trim().length != 6) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Введите 6-значный код из SMS')),
        );
        return;
      }
    }

    final ok = await widget.notifier.completeOAuthOnboarding(
      mobile: needsPhoneVerification ? _phoneCtrl.text : null,
      otp: needsPhoneVerification ? _otpCtrl.text : null,
      termsAccepted: _termsAccepted,
    );

    if (ok && mounted) {
      widget.onCompleted();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final existingMobile = (user?['mobile'] ?? '').toString().trim();
    final isMobileVerified = user?['mobile_verified'] != null;
    final bool hasVerifiedPhone = existingMobile.isNotEmpty && isMobileVerified;
    final bool needsPhoneVerification = !hasVerifiedPhone;
    final bool otpSent = widget.state.oauthOtpSent;
    final formattedMobile = existingMobile.startsWith('+')
        ? existingMobile
        : '+$existingMobile';

    return Form(
      key: _phoneFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 48,
              width: 48,
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                LucideIcons.smartphone,
                color: Color(0xFF0F172A),
                size: 24,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Завершите регистрацию',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            needsPhoneVerification
                ? 'Укажите и подтвердите номер телефона, чтобы исполнители могли связаться с вами по заказу.'
                : 'Подтвердите согласие с правилами сервиса для продолжения работы.',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 20),

          widget.alertWidget,

          if (hasVerifiedPhone) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.green.shade200),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.circle_check,
                    color: Colors.green,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Телефон подтвержден: $formattedMobile',
                      style: TextStyle(
                        color: Colors.green.shade900,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            TextFormField(
              controller: _phoneCtrl,
              enabled: !otpSent && !widget.state.isLoading,
              keyboardType: TextInputType.phone,
              validator: _validatePhone,
              decoration: InputDecoration(
                hintText: '+7 (999) 000-00-00',
                prefixIcon: const Icon(LucideIcons.phone, size: 18),
                filled: true,
                fillColor: Colors.grey.shade100,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            if (otpSent) ...[
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: widget.state.isLoading
                      ? null
                      : () {
                          _otpCtrl.clear();
                          widget.notifier.resetOAuthPhoneEntry();
                        },
                  child: const Text(
                    'Изменить номер',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ),
              ),
              TextFormField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 8,
                ),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: '••••••',
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: _secondsLeft > 0
                    ? Text(
                        'Повторная отправка через 0:${_secondsLeft.toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                        ),
                      )
                    : TextButton(
                        onPressed: widget.state.isLoading ? null : _sendOtp,
                        child: const Text(
                          'Отправить код повторно',
                          style: TextStyle(
                            color: Color(0xFF0F172A),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
              ),
            ] else ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 46,
                child: OutlinedButton(
                  onPressed: widget.state.isLoading ? null : _sendOtp,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0F172A),
                    side: const BorderSide(color: Color(0xFF0F172A)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: widget.state.isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'Получить SMS-код',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
              ),
            ],
          ],

          const SizedBox(height: 20),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: _termsAccepted,
                  activeColor: const Color(0xFF0F172A),
                  onChanged: (val) {
                    setState(() {
                      _termsAccepted = val ?? false;
                      _termsError = false;
                    });
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Я принимаю Пользовательское соглашение и Политику обработки данных.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    if (_termsError)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'Необходимо принять соглашение',
                          style: TextStyle(
                            color: Colors.red,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed:
                  widget.state.isLoading ||
                      (needsPhoneVerification &&
                          (!otpSent || _otpCtrl.text.trim().length != 6))
                  ? null
                  : () => _submitCompletion(
                      needsPhoneVerification: needsPhoneVerification,
                    ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              child: widget.state.isLoading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text(
                      'Подтвердить и продолжить',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),

          const SizedBox(height: 12),
          Center(
            child: TextButton(
              onPressed: widget.state.isLoading
                  ? null
                  : () async {
                      await ref.read(authControllerProvider).clearSession();
                      if (context.mounted) Navigator.pop(context);
                    },
              child: const Text(
                'Выйти и выбрать другой аккаунт',
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
