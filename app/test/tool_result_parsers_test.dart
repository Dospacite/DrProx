import 'package:drprox/domain/link.dart';
import 'package:drprox/domain/tool_results.dart';
import 'package:drprox/domain/tools.dart';
import 'package:drprox/services/tool_result_parsers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tool = Pm3Tool(
    id: 'hw-version',
    groupId: 'device',
    name: 'hw version',
    blurb: 'Device version',
    command: 'hw version',
    parser: ToolParserKind.details,
  );

  test('parser turns aligned PM3 output into fields', () {
    const raw = Pm3Result(
      command: 'hw version',
      output:
          '[+] Device.................. RDV4\n[+] OS...................... Iceman',
    );
    final parsed = ToolResultParsers.parse(tool, raw);
    final fields = parsed.sections.whereType<ResultFields>().single.fields;

    expect(parsed.title, 'Device report');
    expect(fields.first.label, 'Device');
    expect(fields.first.value, 'RDV4');
    expect(parsed.rawOutput, contains('Iceman'));
  });

  test('parser promotes error markers to a failed message', () {
    const raw = Pm3Result(
      command: 'hw version',
      output: '[!] ERROR: no device',
    );
    final parsed = ToolResultParsers.parse(tool, raw);

    expect(parsed.failed, isTrue);
    expect(
      parsed.sections.whereType<ResultMessage>().single.tone,
      ToolResultTone.failure,
    );
  });
}
