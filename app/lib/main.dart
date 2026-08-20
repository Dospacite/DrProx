import 'package:flutter/material.dart';

import 'design/theme.dart';
import 'services/pm3_controller.dart';
import 'services/pm3_runtime.dart';
import 'services/tool_workspace.dart';
import 'ui/home.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DrProxApp());
}

class DrProxApp extends StatefulWidget {
  const DrProxApp({super.key});

  @override
  State<DrProxApp> createState() => _DrProxAppState();
}

class _DrProxAppState extends State<DrProxApp> with WidgetsBindingObserver {
  ThemeMode _mode = ThemeMode.system;
  Pm3Controller? _controller;
  ToolWorkspace? _workspace;
  Object? _bootError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  /// The client resources must be on disk before any terminal starts, so the
  /// app shows a boot screen until staging finishes rather than racing it.
  Future<void> _boot() async {
    try {
      await Pm3Runtime.prepare();
      final controller = Pm3Controller();
      await controller.initialize();
      final workspace = await ToolWorkspace.create(controller);
      if (mounted) {
        setState(() {
          _controller = controller;
          _workspace = workspace;
        });
      } else {
        workspace.dispose();
        controller.dispose();
      }
    } catch (e) {
      if (mounted) setState(() => _bootError = e);
    }
  }

  void _toggleTheme() {
    final resolved = _mode == ThemeMode.system
        ? (MediaQuery.platformBrightnessOf(context) == Brightness.dark
              ? ThemeMode.dark
              : ThemeMode.light)
        : _mode;
    setState(() {
      _mode = resolved == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _workspace?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller?.reconcile();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DrProx',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: drLightTheme(),
      darkTheme: drDarkTheme(),
      home: _controller != null && _workspace != null
          ? Home(
              controller: _controller!,
              workspace: _workspace!,
              onToggleTheme: _toggleTheme,
            )
          : _Boot(error: _bootError),
    );
  }
}

/// Shown while the runtime stages, or if staging failed.
class _Boot extends StatelessWidget {
  const _Boot({this.error});
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.bg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: error == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Dr',
                          style: context.t.hero.copyWith(
                            fontSize: 48,
                            color: c.accent,
                          ),
                        ),
                        Text(
                          'Prox',
                          style: context.t.hero.copyWith(fontSize: 48),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.accent,
                      ),
                    ),
                  ],
                )
              : DrNotice(
                  title: 'Could not start',
                  body: 'Restart the app and try again.',
                  tone: DrNoticeTone.danger,
                ),
        ),
      ),
    );
  }
}
