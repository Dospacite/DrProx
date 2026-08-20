import 'package:drprox/domain/generated_tools.dart';
import 'package:drprox/domain/tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'generated catalog covers meaningful commands without duplicate ids',
    () {
      expect(generatedTools.length, greaterThan(600));
      expect(
        generatedTools.map((tool) => tool.id).toSet().length,
        generatedTools.length,
      );
      expect(
        generatedTools.every(
          (tool) =>
              tool.name.isNotEmpty &&
              tool.blurb.isNotEmpty &&
              tool.args.every(
                (arg) =>
                    arg.flag.isEmpty ||
                    RegExp(r'^--?[^\s,]+$').hasMatch(arg.flag),
              ),
        ),
        isTrue,
      );
      expect(generatedTools.any((tool) => tool.command == 'hw dbg'), isFalse);
      expect(
        generatedTools.any(
          (tool) =>
              tool.command.contains('debug') ||
              tool.command.contains('selftest') ||
              RegExp(r'(?:^| )test(?:_|$)').hasMatch(tool.command),
        ),
        isFalse,
      );
      expect(
        generatedTools.any((tool) => tool.command.endsWith(' help')),
        isFalse,
      );
      expect(generatedTools.any((tool) => tool.command == 'auto'), isTrue);
      expect(
        generatedTools.any(
          (tool) => const {
            'analyse dates',
            'hf fudan rdbl',
            'hf fudan wrbl',
            'hf mfp ndefformat',
            'hf mfp ndefwrite',
            'hf ntag424 view',
            'lf destron sim',
            'lf motorola sim',
            'lf simbidir',
          }.contains(tool.command),
        ),
        isFalse,
      );
      expect(
        generatedTools
            .singleWhere((tool) => tool.command == 'hf 14a reader')
            .name,
        'ISO 14443-A Reader',
      );
      expect(
        generatedTools
            .singleWhere((tool) => tool.command == 'analyse chksum')
            .args
            .singleWhere((arg) => arg.key == 'data')
            .required,
        isTrue,
      );
      expect(
        generatedTools
            .singleWhere((tool) => tool.command == 'analyse chksum')
            .args
            .singleWhere((arg) => arg.key == 'mask')
            .required,
        isFalse,
      );
      final raw = generatedTools.singleWhere(
        (tool) => tool.command == 'hf 14a raw',
      );
      final bytes = raw.args.singleWhere((arg) => arg.key == 'hex');
      expect((bytes.required, bytes.toggle, bytes.flag), (true, false, ''));
      expect(raw.render(const {'hex': 'AABB'}), 'hf 14a raw AABB');
      final provision = generatedTools.singleWhere(
        (tool) => tool.command == 'hf saflok provision',
      );
      final provisionData = provision.args.singleWhere((arg) => arg.key == 'd');
      expect((provisionData.required, provisionData.toggle), (true, false));
      final piv = generatedTools.singleWhere(
        (tool) => tool.command == 'piv getdata',
      );
      expect(
        piv.args.singleWhere((arg) => arg.key == 'select').flag,
        '--select',
      );
      final ksxInit = generatedTools.singleWhere(
        (tool) => tool.command == 'hf ksx6924 init',
      );
      final mpda = ksxInit.args.singleWhere(
        (arg) => arg.key == 'mpda-4-bytes-hex',
      );
      expect((mpda.required, mpda.toggle, mpda.flag), (true, false, ''));
      final catalog = ToolCatalog(
        categories: generatedToolCategories,
        tools: generatedTools,
      );
      expect(
        catalog.rootCategories.map((category) => category.id),
        containsAll(<String>['hf', 'lf']),
      );
      expect(
        catalog.childrenOf('hf').map((category) => category.id),
        containsAll(<String>['hf-14a', 'hf-mifare']),
      );
      expect(
        catalog.childrenOf('hf-mifare').map((category) => category.id),
        containsAll(<String>['hf-mf', 'hf-mfdes', 'hf-mfp', 'hf-mfu']),
      );
      expect(
        generatedTools
            .singleWhere((tool) => tool.command == 'hf 14a reader')
            .groupId,
        'hf-14a',
      );
      expect(
        generatedTools
            .singleWhere((tool) => tool.command == 'hf search')
            .groupId,
        'hf',
      );
      expect(
        generatedTools
            .firstWhere((tool) => tool.command.startsWith('hf mfdes '))
            .groupId,
        'hf-mfdes',
      );
      expect(
        catalog.rootCategories.fold<int>(
          0,
          (total, category) => total + catalog.toolCountUnder(category.id),
        ),
        generatedTools.length,
      );
      for (final tool in generatedTools) {
        final suffix = tool.usage.startsWith(tool.command)
            ? tool.usage.substring(tool.command.length)
            : tool.usage;
        final requiredUsage = suffix.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
        for (final match in RegExp(r'<([^>]+)>').allMatches(suffix)) {
          final prefix = suffix.substring(0, match.start).trimRight();
          final previousRaw = RegExp(r'(\S+)$').firstMatch(prefix)?.group(1);
          final previous = previousRaw?.endsWith(']') ?? false
              ? ''
              : previousRaw?.replaceFirst(RegExp(r'^[\[({]+'), '');
          if (previous?.startsWith('-') ?? false) continue;
          final valueType = match.group(1)!;
          final key = valueType
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
              .replaceAll(RegExp(r'^-+|-+$'), '');
          final arg = tool.args.singleWhere((arg) => arg.key == key);
          expect(arg.flag, isEmpty, reason: tool.command);
          if (requiredUsage.contains('<$valueType>')) {
            expect(arg.required, isTrue, reason: tool.command);
          }
        }
      }
    },
  );

  test('categories can contain both tools and child categories', () {
    final catalog = ToolCatalog(
      categories: const [
        ToolCategory(id: 'parent', title: 'Parent', summary: ''),
        ToolCategory(
          id: 'child',
          title: 'Child',
          summary: '',
          parentId: 'parent',
        ),
      ],
      tools: const [
        Pm3Tool(
          id: 'leaf-command',
          groupId: 'parent',
          name: 'Leaf command',
          blurb: '',
          command: 'parent leaf',
          parser: ToolParserKind.structured,
        ),
      ],
    );

    expect(catalog.childrenOf('parent').single.id, 'child');
    expect(catalog.toolsIn('parent').single.id, 'leaf-command');
    expect(catalog.toolCountUnder('parent'), 1);
  });
}
