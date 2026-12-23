import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/infrastructure/secrets/api_token_store.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

/// Session-secret backend (keyring first, encrypted-file fallback).
/// Tests override this with a fake-runner store instead of touching
/// the real keyring or the user's vault.
final secretStoreProvider = Provider<SecretStore>((ref) => SecretStore());

/// The remote-API token store, wired through the DI seam so consumers
/// never construct — or even import — the infrastructure type. Tests
/// override [secretStoreProvider]/[preferencesRepositoryProvider] and
/// get the same faked graph here for free.
final apiTokenStoreProvider = Provider<ApiTokenStore>(
  (ref) => ApiTokenStore(
    ref.read(preferencesRepositoryProvider),
    secrets: ref.read(secretStoreProvider),
  ),
);
