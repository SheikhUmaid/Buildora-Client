import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../widgets/common.dart';

/// A missing page can also return the website's home page with HTTP 200.
Future<({String html, bool offline})> legalDocument(
  String page,
  Future<String?> Function(Uri) fetch,
) async {
  final uri = Uri.https('biltora.com', '/$page/');
  String? html;
  try {
    html = await fetch(uri).timeout(const Duration(seconds: 5));
  } catch (_) {
    // The bundled version remains available on sites with poor connectivity.
  }
  final offline = html == null || !html.contains('data-biltora-page="$page"');
  if (offline) html = await rootBundle.loadString('assets/legal/$page.html');
  final css = await rootBundle.loadString('assets/legal/legal.css');
  // Use the app's navigation bar. Keep the same readable layout offline.
  final content = html
      .replaceFirst('<link rel="icon" href="/favicon.svg">', '')
      .replaceFirst(
        '<link rel="stylesheet" href="/legal.css">',
        '<style>$css header {display:none} .intro {padding-top:18px}</style>',
      );
  return (html: content, offline: offline);
}

class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key, this.deletion = false});
  final bool deletion;

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  String get _page => widget.deletion ? 'delete-account' : 'privacy';
  Uri get _uri => Uri.https('biltora.com', '/$_page/');
  WebViewController? _controller;
  bool _offline = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // This public request never gets the signed-in user's API credentials.
    final client = Dio();
    try {
      final document = await legalDocument(_page, (uri) async {
        final response = await client.getUri<String>(
          uri,
          options: Options(
            responseType: ResponseType.plain,
            followRedirects: false,
          ),
        );
        return response.data;
      });
      if (!mounted) return;
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.disabled);
      await controller.setNavigationDelegate(
        NavigationDelegate(onNavigationRequest: _navigate),
      );
      await controller.loadHtmlString(document.html, baseUrl: _uri.toString());
      if (!mounted) return;
      setState(() {
        _controller = controller;
        _offline = document.offline;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      client.close(force: true);
    }
  }

  NavigationDecision _navigate(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (!mounted || uri == null) return NavigationDecision.prevent;
    if (uri.removeFragment() == _uri || request.url == 'about:blank') {
      return NavigationDecision.navigate;
    }
    if (uri == Uri.https('biltora.com', '/delete-account/')) {
      context.push('/delete-account');
    } else if (uri == Uri.https('biltora.com', '/privacy/')) {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/privacy');
      }
    } else if (uri.scheme == 'mailto' && uri.path == 'info@biltora.com') {
      _open(uri);
    }
    return NavigationDecision.prevent;
  }

  Future<void> _open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The device may have no mail or browser app installed.
    }
    if (mounted) showSnack(context, 'Contact info@biltora.com for help.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: widget.deletion ? 'Account deletion' : 'Privacy policy',
              trailing: CircleIconButton(
                icon: Icons.open_in_new,
                tooltip: 'Open in browser',
                onTap: () => _open(_uri),
              ),
            ),
            if (_offline)
              const Text(
                'Showing the copy saved in this app.',
                style: TextStyle(fontSize: 13),
              ),
            Expanded(
              child: _failed
                  ? Center(
                      child: TextButton(
                        onPressed: () => _open(_uri),
                        child: const Text('Open in browser'),
                      ),
                    )
                  : _controller == null
                  ? const Center(child: CircularProgressIndicator())
                  : WebViewWidget(controller: _controller!),
            ),
          ],
        ),
      ),
    );
  }
}
