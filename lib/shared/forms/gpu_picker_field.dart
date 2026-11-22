import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// GPU passthrough field with host detection (V-04): the text field
/// keeps the quickemu PCI address (`0000:01:00.0`) and a "Detect on
/// this host" action lists the host's GPU/3D controllers from `lspci`
/// so users do not have to look up addresses by hand.
///
/// [detectGpus] returns named `{pciAddress, label}` records; [iommuAvailable]
/// reports VT-d/AMD-Vi — passthrough without it cannot work, so the
/// picker warns instead of letting the user think it will.
class GpuPickerField extends StatelessWidget {
  const GpuPickerField({
    required this.controller,
    required this.label,
    this.helper,
    this.errorText,
    this.detectGpus,
    this.iommuAvailable,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;
  final String? errorText;
  final Future<List<({String pciAddress, String label})>> Function()?
  detectGpus;
  final Future<bool> Function()? iommuAvailable;

  Future<void> _detect(BuildContext context) async {
    final detect = detectGpus;
    if (detect == null) return;
    final gpus = await detect();
    final iommu = await iommuAvailable?.call() ?? true;
    if (!context.mounted) return;
    if (gpus.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t('No passthrough devices found — is lspci installed?'),
          ),
        ),
      );
      return;
    }
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t('Passthrough devices on this host')),
        children: [
          if (!iommu)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                context.t(
                  'No IOMMU groups detected — GPU passthrough requires '
                  'VT-d (Intel) or AMD-Vi enabled in the firmware.',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          for (final (pciAddress: address, :label) in gpus)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, address),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.isEmpty ? address : label),
                    if (label.isNotEmpty)
                      Text(
                        address,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (picked != null && context.mounted) {
      controller.text = picked;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: controller,
          decoration: InputDecoration(
            labelText: label,
            helperText: helper,
            helperMaxLines: 6,
            errorText: errorText,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
        ),
        if (detectGpus != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.memory, size: 18),
              label: Text(context.t('Detect on this host')),
              onPressed: () => _detect(context),
            ),
          ),
      ],
    );
  }
}
