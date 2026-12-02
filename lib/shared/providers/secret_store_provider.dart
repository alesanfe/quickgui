import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';

/// Session-secret backend (keyring first, encrypted-file fallback).
/// Tests override this with a fake-runner store instead of touching
/// the real keyring or the user's vault.
final secretStoreProvider = Provider<SecretStore>((ref) => SecretStore());
