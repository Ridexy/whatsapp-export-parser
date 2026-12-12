import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

const _sample = 'example/WhatsApp Chat with Weekend Plans.txt';

ProcessResult _run(List<String> args) => Process.runSync(
    Platform.resolvedExecutable,
    ['run', 'bin/whatsapp_export_parser.dart', ...args]);

void main() {
  test('summary of the sample export', () {
    final r = _run([_sample]);
    expect(r.exitCode, 0);
    expect(r.stdout, contains('Weekend Plans'));
    expect(r.stdout, contains('Members:    4'));
  });

  test('json keeps multi-line messages and polls', () {
    final r = _run([_sample, '--json']);
    final json = jsonDecode(r.stdout as String) as Map<String, dynamic>;
    final messages = (json['messages'] as List).cast<Map<String, dynamic>>();
    expect(messages.firstWhere((m) => m['sender'] == 'Chidi')['text'],
        contains("I'll be late"));
    expect(messages.where((m) => m['kind'] == 'poll'), hasLength(1));
    expect(messages.firstWhere((m) => m['edited'] == true)['text'],
        'Okay beach it is. Meet at 10am');
  });

  test('--no-names hides members', () {
    final r = _run([_sample, '--no-names']);
    expect(r.stdout, isNot(contains('Tunde')));
  });

  test('missing file exits non-zero', () {
    expect(_run(['nope.txt']).exitCode, isNot(0));
  });
}
