// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/layouts/login_scaffold.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Pendaftaran akun Mash Chat di dalam aplikasi.
/// Email harus sudah terdaftar di Mash Mail; kode OTP dikirim ke inbox Mash Mail.
class MashSignUpPage extends StatefulWidget {
  const MashSignUpPage({super.key});

  @override
  State<MashSignUpPage> createState() => _MashSignUpPageState();
}

class _MashSignUpPageState extends State<MashSignUpPage> {
  static const _api = 'https://mail.mash99.my.id/api/matrix';
  static const _mailUrl = 'https://mail.mash99.my.id';

  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _codeSent = false;
  bool _loading = false;
  bool _showPassword = false;
  bool _mailboxMissing = false;
  String? _error;
  String _username = '';
  late String _homeserver;
  DateTime? _canResendAt;

  @override
  void initState() {
    super.initState();
    _homeserver = AppSettings.presetHomeserver.value;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String get _email => _emailController.text.trim().toLowerCase();

  Future<(int, Map<String, dynamic>)> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await http
        .post(
          Uri.parse('$_api/$path'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    var data = <String, dynamic>{};
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    return (response.statusCode, data);
  }

  Future<void> _requestCode() async {
    final email = _email;
    if (!email.contains('@')) {
      setState(() => _error = 'Masukkan alamat Mash Mail yang valid.');
      return;
    }
    final resendAt = _canResendAt;
    if (_codeSent && resendAt != null && DateTime.now().isBefore(resendAt)) {
      setState(() => _error = 'Tunggu 1 menit sebelum meminta kode lagi.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _mailboxMissing = false;
    });
    try {
      final (status, data) = await _post('start', {'email': email});
      if (!mounted) return;
      if (status == 200 && data['ok'] == 1) {
        setState(() {
          _codeSent = true;
          _username = data['username']?.toString() ?? '';
          _homeserver = data['homeserver']?.toString() ?? _homeserver;
          _canResendAt = DateTime.now().add(const Duration(seconds: 60));
        });
      } else if (data['error'] == 'mailbox_not_found') {
        setState(() {
          _mailboxMissing = true;
          _error =
              data['message']?.toString() ??
              'Email ini belum terdaftar di Mash Mail.';
        });
      } else {
        setState(
          () => _error =
              data['message']?.toString() ?? 'Gagal mengirim kode. Coba lagi.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Tidak dapat terhubung ke Mash Mail. Periksa koneksi internet.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _register() async {
    final code = _codeController.text.trim();
    final password = _passwordController.text;
    if (code.length != 6) {
      setState(() => _error = 'Kode harus 6 digit.');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Password minimal 8 karakter.');
      return;
    }
    if (password != _confirmController.text) {
      setState(() => _error = 'Konfirmasi password tidak sama.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (status, data) = await _post('verify', {
        'email': _email,
        'code': code,
        'password': password,
      });
      if (!mounted) return;
      if (status != 200 || data['ok'] != 1) {
        setState(
          () => _error = data['message']?.toString() ?? 'Pendaftaran gagal.',
        );
        return;
      }
      final username = data['username'].toString();
      final homeserver = Uri.https(
        data['homeserver']?.toString() ?? _homeserver,
        '',
      );
      final client = await Matrix.of(context).getLoginClient();
      await client.checkHomeserver(homeserver);
      await client.login(
        LoginType.mLoginPassword,
        identifier: AuthenticationUserIdentifier(user: username),
        password: password,
        initialDeviceDisplayName: PlatformInfos.appDisplayName,
      );
      await AppSettings.defaultHomeserver.setItem(homeserver.host);
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      router.go('/backup');
    } on MatrixException catch (e) {
      if (mounted) setState(() => _error = e.errorMessage);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Akun sudah dibuat, tetapi login otomatis gagal. Silakan masuk secara manual.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeEmail() {
    setState(() {
      _codeSent = false;
      _error = null;
      _mailboxMissing = false;
      _codeController.clear();
      _passwordController.clear();
      _confirmController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = _error;
    return LoginScaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const Text('Buat akun Mash Chat'),
        backgroundColor: theme.colorScheme.surface,
        surfaceTintColor: theme.colorScheme.surface,
        scrolledUnderElevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _codeSent
                ? 'Masukkan kode 6 digit yang dikirim ke inbox Mash Mail Anda, lalu buat password.'
                : 'Masukkan email Mash Mail Anda. Kode verifikasi akan dikirim ke inbox Mash Mail.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _emailController,
            readOnly: _loading || _codeSent,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: 'Email Mash Mail',
              hintText: 'nama@mash99.my.id',
              prefixIcon: const Icon(Icons.mail_outline),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!_codeSent)
            ElevatedButton(
              onPressed: _loading ? null : _requestCode,
              child: _loading
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : const Text('Kirim kode'),
            ),
          if (_codeSent) ...[
            Text(
              'ID Matrix Anda: @$_username:$_homeserver',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => launchUrlString(_mailUrl),
              icon: const Icon(Icons.open_in_new_outlined),
              label: const Text('Buka Mash Mail untuk melihat kode'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _codeController,
              readOnly: _loading,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Kode OTP',
                prefixIcon: const Icon(Icons.pin_outlined),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _passwordController,
              readOnly: _loading,
              obscureText: !_showPassword,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Buat password (minimal 8 karakter)',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                    _showPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _confirmController,
              readOnly: _loading,
              obscureText: !_showPassword,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Ulangi password',
                prefixIcon: const Icon(Icons.lock_outline),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loading ? null : _register,
              child: _loading
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : const Text('Daftar'),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: _loading ? null : _changeEmail,
                  child: const Text('Ganti email'),
                ),
                TextButton(
                  onPressed: _loading ? null : _requestCode,
                  child: const Text('Kirim ulang kode'),
                ),
              ],
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          if (_mailboxMissing) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => launchUrlString(_mailUrl),
              icon: const Icon(Icons.open_in_new_outlined),
              label: const Text('Buat email di Mash Mail'),
            ),
          ],
        ],
      ),
    );
  }
}
