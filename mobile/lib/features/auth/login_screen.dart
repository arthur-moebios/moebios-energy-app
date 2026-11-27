import 'package:flutter/material.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _isSigningIn = false;
  String? _errorMessage;

  Future<void> _signIn() async {
    setState(() {
      _isSigningIn = true;
      _errorMessage = null;
    });

    try {
      await ref.read(authRepositoryProvider).signIn();
      if (mounted) {
        context.go('/dashboard');
      }
    } on FlutterAppAuthUserCancelledException {
      setState(
        () => _errorMessage = 'A entrada foi cancelada. Você pode tentar novamente quando quiser.',
      );
    } catch (error) {
      setState(() => _errorMessage = friendlyError(error));
    } finally {
      if (mounted) {
        setState(() => _isSigningIn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            children: [
              Image.asset(
                'assets/brand/logo-energy.png',
                width: 230,
                height: 46,
                alignment: Alignment.centerLeft,
              ),
              const SizedBox(height: 52),
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: AppTheme.green.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.bolt_rounded,
                  color: AppTheme.green,
                  size: 30,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Sua energia,\nmais fácil de entender.',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              Text(
                'Acompanhe seus equipamentos, consumo e relatórios em um só lugar.',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Acesso seguro',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'A entrada acontece no site Moebios. O aplicativo não recebe nem salva sua senha.',
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed:
                              _isSigningIn || AppConfig.oauthClientId.isEmpty
                              ? null
                              : _signIn,
                          icon: _isSigningIn
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.lock_open_rounded),
                          label: Text(
                            _isSigningIn
                                ? 'Conectando…'
                                : 'Entrar com minha conta',
                          ),
                        ),
                      ),
                      if (AppConfig.oauthClientId.isEmpty) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'O acesso móvel ainda está sendo configurado no servidor.',
                        ),
                      ],
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Somente leitura. Nenhum comando é enviado aos inversores ou às baterias.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
