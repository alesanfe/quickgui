import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/machines/domain/serial_console.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';

/// DISP-10: embedded serial console — attaches to the VM's
/// `-serial unix:...socket` endpoint, streams into a persisted,
/// searchable scrollback (serial.log inside the VM dir) and can send
/// input. Replaces the external terminal attach for `serial="socket"`.
class VmSerialConsole extends StatefulWidget {
  const VmSerialConsole({required this.vmName, required this.vmDir, super.key});

  final String vmName;
  final String vmDir;

  @override
  State<VmSerialConsole> createState() => _VmSerialConsoleState();
}

class _VmSerialConsoleState extends State<VmSerialConsole> {
  final _back = SerialScrollback();
  final _search = TextEditingController();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Socket? _socket;
  StreamSubscription<List<int>>? _sub;
  IOSink? _log;
  String? _error;
  bool _connected = false;
  bool _follow = true;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    // History first so a stopped VM still shows past output. Sync IO
    // is deliberate: it drains under FakeAsync in widget tests.
    final logFile = File(serialLogPath(widget.vmDir));
    try {
      if (logFile.existsSync()) {
        final len = logFile.lengthSync();
        final start = len > _back.maxBytes ? len - _back.maxBytes : 0;
        final raf = logFile.openSync();
        try {
          raf.setPositionSync(start);
          _back.append(String.fromCharCodes(raf.readSync(len - start)));
        } finally {
          raf.closeSync();
        }
      }
      _log = logFile.openWrite(mode: FileMode.append);
    } catch (_) {
      /* log is best-effort */
    }

    for (final path in serialSocketCandidates(widget.vmDir, widget.vmName)) {
      if (FileStat.statSync(path).type != FileSystemEntityType.unixDomainSock) {
        continue;
      }
      try {
        final s = await Socket.connect(
          InternetAddress(path, type: InternetAddressType.unix),
          0,
          timeout: const Duration(seconds: 3),
        );
        // done completes with the socket's stored write error on an
        // abrupt drop; consume it so it cannot escape the zone as an
        // unhandled async error.
        unawaited(s.done.catchError((Object _) {}));
        if (!mounted) {
          // Disposed while the handshake was in flight — do not
          // leak the socket. destroy() cannot rethrow a stored
          // socket error the way close() does.
          s.destroy();
          return;
        }
        _socket = s;
        _sub = s.listen(
          (chunk) => _ingest(String.fromCharCodes(chunk)),
          onError: (_) => _onTerminal(),
          onDone: _onTerminal,
        );
        setState(() => _connected = true);
        return;
      } catch (e) {
        _error = presentedFailureMessage(context, e);
      }
    }
    if (!mounted) return;
    setState(() {
      _error ??= 'No serial socket — set serial="socket" and start the VM';
    });
  }

  /// Terminal transition — shared by `onError`/`onDone`, idempotent
  /// because either may fire after the other or after dispose.
  void _onTerminal() {
    if (mounted) setState(() => _connected = false);
  }

  void _ingest(String chunk) {
    _back.append(chunk);
    _log?.write(chunk);
    if (mounted) {
      setState(() {});
      if (_follow) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    }
  }

  void _send() {
    final text = _input.text;
    if (text.isEmpty || _socket == null) return;
    _socket!.add('${text.replaceAll(r'\n', '\n')}\r'.codeUnits);
    _input.clear();
  }

  @override
  void dispose() {
    // cancel()/close() complete with the resource's stored error on
    // an abrupt drop — unawaited, that escapes the zone as an
    // unhandled async error. Swallow: teardown is best-effort.
    unawaited((_sub?.cancel() ?? Future.value()).catchError((_) {}));
    // destroy() cannot rethrow a stored socket error the way
    // close() does.
    _socket?.destroy();
    unawaited((_log?.close() ?? Future.value()).catchError((_) {}));
    _search.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _back.filter(_search.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              _connected ? Icons.link : Icons.link_off,
              size: 16,
              color: _connected ? Colors.green : Colors.orange,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _connected
                    ? context.t(
                        'Connected — {0} line(s)',
                        args: ['${lines.length}'],
                      )
                    : (_error == null
                          ? context.t('Offline — showing saved history')
                          : _error!),
                style: Theme.of(context).textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            LabeledIconButton(
              icon: Icons.vertical_align_bottom,
              label: context.t('Follow output'),
              iconSize: 18,
              onPressed: () => setState(() => _follow = !_follow),
              isSelected: _follow,
            ),
          ],
        ),
        FilterSearchField(
          controller: _search,
          hint: context.t('Filter output…'),
          iconSize: 18,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(6),
            ),
            child: lines.isEmpty
                ? Center(
                    child: Text(
                      _back.length == 0
                          ? context.t('No serial output yet')
                          : context.t('No lines match the filter'),
                      style: const TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(8),
                    itemCount: lines.length,
                    itemBuilder: (_, i) => Text(
                      lines[i],
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                enabled: _connected,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: _connected
                      ? context.t('Send to guest — Enter to send')
                      : context.t('Console offline'),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            LabeledIconButton(
              icon: Icons.send,
              label: context.t('Send'),
              iconSize: 18,
              onPressed: _connected ? _send : null,
            ),
          ],
        ),
      ],
    );
  }
}

/// Dialog wrapper used by the VM menu. The console owns its own
/// scroll area, so it bypasses QDialog's SingleChildScrollView.
Future<void> showSerialConsoleDialog(
  BuildContext context, {
  required String vmName,
  required String vmDir,
}) => showDialog<void>(
  context: context,
  builder: (context) => Dialog(
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720, maxHeight: 520),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.t('Serial console — {0}', args: [vmName]),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: VmSerialConsole(vmName: vmName, vmDir: vmDir),
            ),
          ],
        ),
      ),
    ),
  ),
);
