import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Mengatur tombol Back perangkat di layar utama bertab:
///  - Jika sedang bukan di tab Beranda (index 0), tombol Back mengembalikan ke Beranda.
///  - Jika sudah di Beranda, tekan Back dua kali dalam 2 detik untuk keluar aplikasi.
class DashboardBackGuard extends StatefulWidget {
  final int currentTabIndex;
  final VoidCallback onGoHome;
  final Widget child;

  const DashboardBackGuard({
    super.key,
    required this.currentTabIndex,
    required this.onGoHome,
    required this.child,
  });

  @override
  State<DashboardBackGuard> createState() => _DashboardBackGuardState();
}

class _DashboardBackGuardState extends State<DashboardBackGuard> {
  DateTime? _lastBackPress;

  void _handleBack() {
    if (widget.currentTabIndex != 0) {
      widget.onGoHome();
      return;
    }

    final now = DateTime.now();
    if (_lastBackPress != null &&
        now.difference(_lastBackPress!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }

    _lastBackPress = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Tekan kembali sekali lagi untuk keluar'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: widget.child,
    );
  }
}
