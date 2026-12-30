import 'dart:io';

// Run from Buildora-Client when the public Biltora pages change.
void main() {
  const source = '../biltora-web/public';
  final assets = Directory('assets/legal')..createSync(recursive: true);
  for (final page in ['privacy', 'delete-account']) {
    File('$source/$page/index.html').copySync('${assets.path}/$page.html');
  }
  File('$source/legal.css').copySync('${assets.path}/legal.css');
}
