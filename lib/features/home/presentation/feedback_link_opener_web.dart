// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

Future<void> openFeedbackLink(String url) async {
  html.window.open(url, '_blank', 'noopener,noreferrer');
}
