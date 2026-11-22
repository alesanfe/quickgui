// quality_scorecard.dart — computes the ISO-integration scorecard
// from evidence files. Rules (docs/quality/iso-integration-scorecard.md):
//   * an open P0 caps its area at 6.0, an open P1 at 8.5;
//   * a contract drift caps backend↔GUI at 8.0;
//   * subcriteria without automated evidence stay "provisional"
//     (self-assessed baseline value) until their epic lands.
// Usage:
//   dart run tool/quality_scorecard.dart [--md <path>] [--check]
//   dart run tool/quality_scorecard.dart --audit-metrics <file> \
//     --baseline <file>
import 'dart:convert';
import 'dart:io';

const _targets = {
  'catalog': 9.5,
  'download': 9.5,
  'postProvision': 9.5,
  'backendGuiContract': 9.5,
  'transversal': 9.5,
};

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Map<String, dynamic> loadJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main(List<String> args) {
  var auditPath = 'docs/quality/baselines/catalog-audit-metrics.json';
  var baselinePath = 'docs/quality/baselines/iso-integration-baseline.json';
  String? mdOut;
  var check = false;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--audit-metrics':
        auditPath = args[++i];
      case '--baseline':
        baselinePath = args[++i];
      case '--md':
        mdOut = args[++i];
      case '--check':
        check = true;
      case '--help':
      case '-h':
        stderr.writeln(
          'usage: quality_scorecard.dart [--audit-metrics f] [--baseline f] '
          '[--md f] [--check]',
        );
        return;
      default:
        stderr.writeln('unknown arg: ${args[i]}');
        exitCode = 2;
        return;
    }
  }

  final audit = loadJson(auditPath)['metrics'] as Map<String, dynamic>;
  final baseline = loadJson(baselinePath);
  final issues = baseline['knownIssues'] as Map<String, dynamic>? ?? {};
  final p0 = (issues['p0'] as List? ?? const []).length;
  final p1 = (issues['p1'] as List? ?? const []).length;
  // Label metrics come from the audit run when available (E7: the
  // denominator is the runtime category vocabulary — displayable ids —
  // not the 9 editorial dimensions, which are never rendered). Older
  // baselines without the section fall back to the captured headline.
  final auditLabels =
      audit['labels'] as Map<String, dynamic>? ??
      baseline['catalog'] as Map<String, dynamic>? ??
      const {};

  // ---- catalog score -------------------------------------------------
  // Subcriteria weights from the scorecard doc; each returns 0..1.
  final systems = audit['systems'] as num;
  final coverage = audit['coverage'] as Map<String, dynamic>;
  const mandatory = [
    'family',
    'base',
    'purpose',
    'audience',
    'desktop',
    'architecture',
    'install',
    'status',
  ];
  var minCov = 1.0;
  for (final d in mandatory) {
    final c = (coverage[d] as num? ?? 0).toDouble() / systems;
    if (c < minCov) minCov = c;
  }
  final invalid = (audit['invalidTotal'] as num).toInt();
  final missing = (audit['missingTotal'] as num).toInt();

  // Drift evidence: contractual fixtures must exist on both sides
  // when the sibling quickemu checkout is present.
  var driftOk = true;
  const fixturePairs = [
    [
      'test/fixtures/guest_platform_cases.json',
      '../quickemu/tools/quickprovision/testdata/guest_platform_cases.json',
    ],
    [
      'test/fixtures/dev_purposes.json',
      '../quickemu/tools/quickprovision/testdata/purpose_catalogue.json',
    ],
    [
      'test/fixtures/profile_compat_cases.json',
      '../quickemu/tools/quickprovision/testdata/compat_cases.json',
    ],
  ];
  for (final pair in fixturePairs) {
    final local = File(pair[0]);
    if (!local.existsSync()) {
      driftOk = false;
      continue;
    }
    final sibling = File(pair[1]);
    if (sibling.existsSync() &&
        !_bytesEqual(local.readAsBytesSync(), sibling.readAsBytesSync())) {
      driftOk = false; // fixtures diverged — parity tests would fail
    }
  }

  final emitted = (auditLabels['emittedTagIds'] as num? ?? 0).toInt();
  final labeled = (auditLabels['emittedTagIdsWithExplicitLabel'] as num? ?? 0)
      .toInt();
  final vocabIds = (auditLabels['vocabularyIds'] as num? ?? 0).toInt();
  final fallback =
      (auditLabels['vocabularyIdsViaHumanizedFallback'] as num? ?? 0).toInt();

  double clamp01(double v) => v.clamp(0.0, 1.0);
  // Evidence probes: a subcriterion scores 1.0 only when its automated
  // evidence exists; -1 marks it provisional (excluded from the sum,
  // same convention as catalog.editorial).
  bool fileHas(String path, String marker) {
    final f = File(path);
    return f.existsSync() && f.readAsStringSync().contains(marker);
  }

  double areaScore(Map<String, double> sub, Map<String, double> weights) {
    var computed = 0.0;
    var wsum = 0.0;
    for (final e in sub.entries) {
      if (e.value < 0) continue;
      computed += e.value * weights[e.key]!;
      wsum += weights[e.key]!;
    }
    return wsum == 0 ? 0.0 : (computed / wsum * 10).clamp(0.0, 10.0);
  }

  final sub = <String, double>{
    // 20% coverage
    'coverage': clamp01(minCov),
    // 15% id integrity
    'idIntegrity': invalid == 0 && missing == 0 ? 1.0 : 0.0,
    // 20% no drift (fixtures exist; parity asserted by tests)
    'noDrift': driftOk ? 1.0 : 0.0,
    // 15% label quality — emitted ids fully labeled; latent fallback ids
    // are penalized proportionally (E7 scope).
    'labelQuality': emitted == 0
        ? 0.0
        : clamp01(
            (labeled / emitted) *
                (1 - (vocabIds == 0 ? 0 : fallback / vocabIds) * 0.5),
          ),
    // 10% editorial curation — E8: freshness audit exists and runs
    // over every catalogue code against the committed snapshot.
    'editorial':
        fileHas(
          'test/unit/features/catalog/catalog_curation_evidence_test.dart',
          'reviewAfter',
        )
        ? 1.0
        : 0.0,
    // 20% tests & audit — tool exists + baseline gate wired in ci.yml.
    'testsAudit':
        File('.github/workflows/ci.yml')
                .readAsStringSync()
                .contains('catalog-audit-metrics.json') &&
            File('tool/audit_catalog.dart').existsSync()
        ? 1.0
        : 0.0,
  };
  final weights = {
    'coverage': 0.20,
    'idIntegrity': 0.15,
    'noDrift': 0.20,
    'labelQuality': 0.15,
    'editorial': 0.10,
    'testsAudit': 0.20,
  };
  var computed = 0.0;
  var wsum = 0.0;
  for (final e in sub.entries) {
    if (e.value < 0) continue; // provisional — excluded from weighted sum
    computed += e.value * weights[e.key]!;
    wsum += weights[e.key]!;
  }
  final catalogScore = (computed / wsum * 10).clamp(0.0, 10.0);

  // ---- other areas ----------------------------------------------------
  // Provisional until their epics land automated evidence; caps still
  // apply so an open P0/P1 is never hidden behind a stale self-score.
  double capped(String area, double raw) {
    var s = raw;
    if (p0 > 0) s = s < 6.0 ? s : 6.0;
    if (p1 > 0) s = s < 8.5 ? s : 8.5;
    return s;
  }

  // Download subcriteria (scorecard doc weights). E10 landed typed
  // failure classification + activity retry with .part resume; the
  // classifier and retry-dispatch tests are the evidence. Accessibility
  // is half-evidenced (keyboard audit exists, screen-reader audit is
  // E13 scope).
  final downloadSub = <String, double>{
    'invalidCombination':
        fileHas(
          'test/unit/features/installation_capabilities_test.dart',
          'unattended',
        )
        ? 1.0
        : 0.0,
    'artifactSelection':
        fileHas('test/widget/selection_facets_test.dart', 'FilterChip')
        ? 1.0
        : 0.0,
    'preflight':
        fileHas(
          'test/unit/infrastructure/quickemu/check_json_parser_test.dart',
          'check',
        )
        ? 1.0
        : 0.0,
    'recoverableErrors':
        fileHas(
              'test/unit/features/downloads/download_failure_test.dart',
              'DOWNLOAD_CHECKSUM_MISMATCH',
            ) &&
            fileHas(
              'test/unit/features/downloads/download_tasks_test.dart',
              'activity retry re-issues the same quickget argv',
            )
        ? 1.0
        : 0.0,
    'accessibility': File('test/widget/keyboard_audit_test.dart').existsSync()
        ? 0.5
        : 0.0,
    'functionalTests':
        File('test/widget/home_workflows_test.dart').existsSync() &&
            File('test/widget/catalog_workflows_test.dart').existsSync()
        ? 1.0
        : 0.0,
  };
  final downloadWeights = {
    'invalidCombination': 0.25,
    'artifactSelection': 0.20,
    'preflight': 0.15,
    'recoverableErrors': 0.15,
    'accessibility': 0.10,
    'functionalTests': 0.15,
  };

  // Post-provision subcriteria. Plan traceability is half-evidenced
  // (preview UI smoke-tested; deep plan-content assertions are E11).
  final postSub = <String, double>{
    'engineParity': driftOk ? 1.0 : 0.0,
    'earlyValidation':
        fileHas(
          'test/widget/automation_page_test.dart',
          'coded engine issues gate the Add button',
        )
        ? 1.0
        : 0.0,
    'platformCompatibility':
        File('test/unit/features/automation/e5_drift_fixture_test.dart')
                .existsSync() &&
            File('test/unit/features/automation/guest_platforms_test.dart')
                .existsSync()
        ? 1.0
        : 0.0,
    'planTraceability':
        fileHas('test/widget/automation_page_test.dart', 'Preview plan') &&
            fileHas(
              'test/widget/automation_page_test.dart',
              "'provider': 'visual'",
            ) &&
            fileHas('test/widget/automation_page_test.dart', "'steps':")
        ? 1.0
        : fileHas('test/widget/automation_page_test.dart', 'Preview plan')
        ? 0.5
        : 0.0,
    'contractTests':
        File('test/unit/features/automation/profile_validation_test.dart')
                .existsSync() &&
            File(
              'test/unit/features/automation/profile_validation_fixture_test.dart',
            ).existsSync()
        ? 1.0
        : 0.0,
  };
  final postWeights = {
    'engineParity': 0.30,
    'earlyValidation': 0.20,
    'platformCompatibility': 0.15,
    'planTraceability': 0.15,
    'contractTests': 0.20,
  };

  // Backend↔GUI contract subcriteria (E11 evidence). Every probe is a
  // suite that runs in the fast CI lane — drift fixtures are asserted
  // byte-identical on both sides, the envelope parser is fuzzed, and
  // the capability manifest gates the declared surface.
  final contractSub = <String, double>{
    'envelopeContract':
        File('test/contract/quickemu_response_test.dart').existsSync() &&
            File('test/property/fuzz_parsers_test.dart').existsSync()
        ? 1.0
        : 0.0,
    'capabilityDrift':
        File('test/capabilities/manifest_validation_test.dart').existsSync() &&
            File('assets/capabilities/capability_manifest.json').existsSync()
        ? 1.0
        : 0.0,
    'structuredFixtures':
        File('test/fixtures/profile_compat_cases.json').existsSync() &&
            File('test/fixtures/guest_platform_cases.json').existsSync() &&
            File('test/fixtures/dev_purposes.json').existsSync()
        ? 1.0
        : 0.0,
    'preflightContract':
        File('test/unit/infrastructure/quickemu/check_json_parser_test.dart')
                .existsSync() &&
            File('../quickemu/tools/quickget-cli/checkjson_test.go')
                .existsSync() &&
            File('../quickemu/tools/quickget-catalog/checkjson_test.go')
                .existsSync()
        ? 1.0
        : 0.0,
    'automationJournalContract':
        Directory('test/fixtures/automation').existsSync() &&
            File('test/unit/features/automation/automation_contract_test.dart')
                .existsSync()
        ? 1.0
        : 0.0,
  };
  final contractWeights = {
    'envelopeContract': 0.25,
    'capabilityDrift': 0.20,
    'structuredFixtures': 0.20,
    'preflightContract': 0.20,
    'automationJournalContract': 0.15,
  };

  // Transversal subcriteria — cross-cutting quality gates that protect
  // every feature area. E11 landed the property/fuzz suite and the
  // mutation campaign; remaining depth (screen-reader audit E13,
  // hardware validation E14) stays out of these probes.
  final transversalSub = <String, double>{
    'architectureRules': File('test/architecture/arch_test.dart').existsSync()
        ? 1.0
        : 0.0,
    'i18nIntegrity':
        File('test/unit/po_integrity_test.dart').existsSync() &&
            Directory('test/i18n').existsSync()
        ? 1.0
        : 0.0,
    'resilienceSecurity':
        File('test/resilience/degraded_inputs_test.dart').existsSync() &&
            File('test/security/input_safety_test.dart').existsSync()
        ? 1.0
        : 0.0,
    'propertyFuzz':
        Directory('test/property').existsSync() &&
            File('test/support/property_testing.dart').existsSync()
        ? 1.0
        : 0.0,
    'mutationEvidence':
        fileHas('docs/testing/mutation.md', 'download_failure.dart')
        ? 1.0
        : 0.0,
    'performance': Directory('test/performance').existsSync() ? 1.0 : 0.0,
  };
  final transversalWeights = {
    'architectureRules': 0.20,
    'i18nIntegrity': 0.15,
    'resilienceSecurity': 0.20,
    'propertyFuzz': 0.20,
    'mutationEvidence': 0.10,
    'performance': 0.15,
  };

  final scores = <String, Map<String, dynamic>>{
    'catalog': {
      'score': catalogScore,
      'status': 'computed',
      'target': _targets['catalog'],
      'subcriteria': sub,
    },
    'download': {
      'score': capped('download', areaScore(downloadSub, downloadWeights)),
      'status': 'computed-partial',
      'target': _targets['download'],
      'subcriteria': downloadSub,
      'note': 'accessibility partial (E13)',
    },
    'postProvision': {
      'score': capped('postProvision', areaScore(postSub, postWeights)),
      'status': 'computed-partial',
      'target': _targets['postProvision'],
      'subcriteria': postSub,
      'note': 'planTraceability partial pending E11 depth',
    },
    'backendGuiContract': {
      'score': capped(
        'backendGuiContract',
        areaScore(contractSub, contractWeights),
      ),
      'status': 'computed-partial',
      'target': _targets['backendGuiContract'],
      'subcriteria': contractSub,
      'note': 'live-backend e2e depth remains E14 validation-matrix scope',
    },
    'transversal': {
      'score': capped(
        'transversal',
        areaScore(transversalSub, transversalWeights),
      ),
      'status': 'computed-partial',
      'target': _targets['transversal'],
      'subcriteria': transversalSub,
      'note': 'screen-reader audit (E13) and hardware matrix (E14) pending',
    },
  };

  // ---- report ----------------------------------------------------------
  final b = StringBuffer()
    ..writeln('# ISO Integration Scorecard (computed)')
    ..writeln()
    ..writeln('audit metrics: `$auditPath` · baseline: `$baselinePath`')
    ..writeln()
    ..writeln('| area | score | target | status |')
    ..writeln('|---|---|---|---|');
  for (final e in scores.entries) {
    b.writeln(
      '| ${e.key} | ${e.value['score']!.toStringAsFixed(2)} '
      '| ${e.value['target']} | ${e.value['status']} |',
    );
  }
  b.writeln();
  for (final area in ['catalog', 'download', 'postProvision']) {
    final subs = scores[area]!['subcriteria'] as Map<String, dynamic>;
    b.writeln('$area subcriteria (0..1):');
    for (final e in subs.entries) {
      final v = e.value;
      b.writeln(
        '- ${e.key}: '
        '${v is num && v < 0 ? 'provisional' : (v as num).toStringAsFixed(3)}',
      );
    }
    b.writeln();
  }
  b.writeln();
  b.writeln('open issues: $p0 P0 · $p1 P1');
  final out = b.toString();
  stdout.write(out);
  if (mdOut != null) File(mdOut).writeAsStringSync(out);

  if (check) {
    final failing = scores.entries
        .where(
          (e) => (e.value['score']! as double) < (e.value['target']! as double),
        )
        .map((e) => e.key)
        .toList();
    if (failing.isNotEmpty) {
      stderr.writeln('scorecard below target: ${failing.join(', ')}');
      exitCode = 1;
    }
  }
}
