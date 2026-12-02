// Security-view tile builders — SPICE TLS status and the VM
// security summary tile. Same library (`part of`
// vm_security_view), extension on VmSecurityView.
part of 'vm_security_view.dart';

extension on VmSecurityView {
  /// SEC-03 cert status: off → local-only → pending generation →
  /// active with expiry from `openssl x509 -enddate`. A readable but
  /// expired cert flips the tile red and explains the rotate path.
  Widget _spiceTlsTile(
    BuildContext context,
    bool wantTls,
    bool tcpAccess,
    bool hasTls,
    String tlsDir,
    String tlsCert,
  ) {
    if (!wantTls) {
      return _statusTile(
        context,
        icon: Icons.lock_open,
        ok: true,
        title: 'SPICE TLS',
        subtitle: context.t(
          'Disabled — remote SPICE endpoints serve cleartext channels.',
        ),
      );
    }
    if (!tcpAccess) {
      return _statusTile(
        context,
        icon: Icons.lock_outline,
        ok: true,
        title: 'SPICE TLS',
        subtitle: context.t(
          'Configured — ignored while access is the local unix socket.',
        ),
      );
    }
    if (!hasTls) {
      return _statusTile(
        context,
        icon: Icons.lock_clock,
        ok: true,
        title: 'SPICE TLS',
        subtitle: context.t(
          'Configured — the per-VM CA and server cert are generated '
          'under {0} on first start.',
          args: [tlsDir],
        ),
      );
    }
    return _CertStatusTile(
      certProbe: certProbe,
      tlsCert: tlsCert,
      tlsDir: tlsDir,
      tile: (context, {required icon, required ok, required subtitle}) =>
          _statusTile(
            context,
            icon: icon,
            ok: ok,
            title: 'SPICE TLS',
            subtitle: subtitle,
          ),
    );
  }

  Widget _statusTile(
    BuildContext context, {
    required IconData icon,
    required bool ok,
    required String title,
    required String subtitle,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: ok ? cs.primary : cs.error),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Owns the `certProbe` future for the lifetime of the TLS tile — an
/// inline `FutureBuilder` future would rerun openssl on every rebuild
/// of the security dialog.
class _CertStatusTile extends StatefulWidget {
  const _CertStatusTile({
    required this.certProbe,
    required this.tlsCert,
    required this.tlsDir,
    required this.tile,
  });

  final Future<String?> Function(String certPath) certProbe;
  final String tlsCert;
  final String tlsDir;
  final Widget Function(
    BuildContext context, {
    required IconData icon,
    required bool ok,
    required String subtitle,
  })
  tile;

  @override
  State<_CertStatusTile> createState() => _CertStatusTileState();
}

class _CertStatusTileState extends State<_CertStatusTile> {
  late Future<String?> _probe;

  @override
  void initState() {
    super.initState();
    _probe = widget.certProbe(widget.tlsCert);
  }

  @override
  void didUpdateWidget(covariant _CertStatusTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tlsCert != widget.tlsCert ||
        !identical(oldWidget.certProbe, widget.certProbe)) {
      _probe = widget.certProbe(widget.tlsCert);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _probe,
      builder: (context, snap) {
        var ok = true;
        final String subtitle;
        if (snap.connectionState != ConnectionState.done) {
          subtitle = context.t('Enabled — checking certificate validity…');
        } else {
          final raw = snap.data;
          final expiry = raw == null ? null : parseX509NotAfter(raw);
          if (expiry == null) {
            ok = false;
            subtitle = context.t(
              'Enabled — cert in {0}, but its validity is unreadable.',
              args: [widget.tlsDir],
            );
          } else if (expiry.isBefore(clock.now().toUtc())) {
            ok = false;
            subtitle = context.t(
              'Enabled but the server cert expired on {0} — delete '
              '{1} to regenerate it on the next start.',
              args: [_fmtDate(expiry), widget.tlsDir],
            );
          } else {
            subtitle = context.t(
              'Enabled — every channel is TLS and the server cert is '
              'valid until {0}.',
              args: [_fmtDate(expiry)],
            );
          }
        }
        return widget.tile(
          context,
          icon: ok ? Icons.lock : Icons.lock_reset,
          ok: ok,
          subtitle: subtitle,
        );
      },
    );
  }

  static String _fmtDate(DateTime d) => d.toIso8601String().substring(0, 10);
}
