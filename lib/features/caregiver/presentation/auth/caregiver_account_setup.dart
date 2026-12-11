import 'package:flutter/material.dart';

import '../../../../design_system/alera_colors.dart';
import '../../../../design_system/alera_spacing.dart';
import '../../../../design_system/alera_typography.dart';
import '../../../../design_system/widgets/alera_button.dart';
import '../../../../design_system/widgets/alera_card.dart';
import '../../../../design_system/widgets/alera_text_field.dart';
import '../../data/auth/caregiver_auth_api.dart';
import '../../data/auth/caregiver_session_controller.dart';

/// A restricted, standalone gate page, not an operational route.
class CaregiverAccountSetup extends StatefulWidget {
  final CaregiverSessionController session;
  final CaregiverSetupRequired setup;

  const CaregiverAccountSetup({
    super.key,
    required this.session,
    required this.setup,
  });

  @override
  State<CaregiverAccountSetup> createState() => _CaregiverAccountSetupState();
}

class _CaregiverAccountSetupState extends State<CaregiverAccountSetup> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  String? _validatePassword(String? value) =>
      validCaregiverSetupPassword(value ?? '', value ?? '')
          ? null
          : 'Enter 12–1024 characters, not only whitespace.';

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    FocusScope.of(context).unfocus();
    try {
      await widget.session.completeSetup(
        newPassword: _password.text,
        confirmPassword: _confirmation.text,
      );
    } on CaregiverSetupFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to confirm setup. Sign in again or retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _cancel() {
    _password.clear();
    _confirmation.clear();
    widget.session.cancelSetup();
  }

  Widget _profileField(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: AleraSpacing.medium),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AleraTypography.label),
        const SizedBox(height: AleraSpacing.xSmall),
        Text(value, style: AleraTypography.body),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final profile = widget.setup;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        backgroundColor: AleraColors.background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Account Information Setup',
              style: AleraTypography.pageTitle),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AleraSpacing.large),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Complete your account before continuing.',
                      style: AleraTypography.body),
                  const SizedBox(height: AleraSpacing.medium),
                  AleraCard(
                    padding: const EdgeInsets.all(AleraSpacing.medium),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Your account', style: AleraTypography.sectionTitle),
                        const SizedBox(height: AleraSpacing.medium),
                        _profileField('Full name', profile.fullName),
                        _profileField('Registered email', profile.email),
                        _profileField('Mobile number',
                            profile.phoneNumber ?? 'Not recorded'),
                        _profileField('Household', profile.householdName),
                        Text(profile.householdCode, style: AleraTypography.caption),
                        const SizedBox(height: AleraSpacing.small),
                        const Text('Contact your care administrator to correct these details.',
                            style: AleraTypography.caption),
                      ],
                    ),
                  ),
                  const SizedBox(height: AleraSpacing.large),
                  AleraCard(
                    padding: const EdgeInsets.all(AleraSpacing.medium),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Choose a new password', style: AleraTypography.sectionTitle),
                        const SizedBox(height: AleraSpacing.small),
                        const Text('Use a different password with at least 12 characters.',
                            style: AleraTypography.bodySmall),
                        const SizedBox(height: AleraSpacing.medium),
                        AleraTextField(
                          fieldKey: const Key('setup-new-password'),
                          controller: _password,
                          label: 'New password',
                          hint: 'Enter new password',
                          enabled: !_busy,
                          obscureText: true,
                          autocorrect: false,
                          validator: _validatePassword,
                        ),
                        AleraTextField(
                          fieldKey: const Key('setup-confirm-password'),
                          controller: _confirmation,
                          label: 'Confirm password',
                          hint: 'Re-enter new password',
                          enabled: !_busy,
                          obscureText: true,
                          autocorrect: false,
                          validator: (value) =>
                            value != _password.text ? 'Passwords do not match.' : _validatePassword(value),
                        ),
                        if (_error != null)
                          Text(_error!, key: const Key('setup-error'),
                              style: AleraTypography.errorText),
                        AleraButton(
                          label: _busy ? 'Completing setup…' : 'Complete setup',
                          onPressed: _busy ? null : _submit,
                          variant: AleraButtonVariant.pill,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AleraSpacing.medium),
                  AleraButton(
                    label: 'Sign in again',
                    variant: AleraButtonVariant.secondary,
                    onPressed: _cancel,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
