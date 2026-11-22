import 'package:integration_test/integration_test_driver.dart';

/// Host-side driver for `flutter drive --profile` runs: waits for the
/// device-side test to finish and writes its `reportData` payload to
/// `integration_response_data.json`.
Future<void> main() => integrationDriver();
