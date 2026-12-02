import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/create/domain/ovf_descriptor.dart';

void main() {
  // `byte * 2^10` carries a caret — inside an adjacent-string chain it
  // trips the VGA whitespace lint, so the units live in their own
  // consts and interpolate into the XML instead.
  const kibUnits = 'byte * 2^10';
  const mibUnits = 'byte * 2^20';

  group('OvfDescriptor.parse memory units', () {
    test('KiB units on a non-RAM item must not rescale the RAM quantity', () {
      // The RAM <Item> declares MiB; an unrelated Item (here a disk
      // capacity resource) declares KiB. Scanning the whole document
      // for 'byte * 2^10' would divide the RAM quantity by 1024 and
      // produce a 2 MiB guest instead of 2048 MiB.
      const xml =
          '<Envelope><VirtualSystem>'
          '<Item><rasd:ResourceType>4</rasd:ResourceType>'
          '<rasd:AllocationUnits>$mibUnits</rasd:AllocationUnits>'
          '<rasd:VirtualQuantity>2048</rasd:VirtualQuantity></Item>'
          '<Item><rasd:ResourceType>17</rasd:ResourceType>'
          '<rasd:AllocationUnits>$kibUnits</rasd:AllocationUnits>'
          '<rasd:VirtualQuantity>512</rasd:VirtualQuantity></Item>'
          '</VirtualSystem></Envelope>';
      expect(OvfDescriptor.parse(xml).memoryMb, 2048);
    });

    test('KiB units on the RAM item itself do rescale to MiB', () {
      const xml =
          '<Envelope><VirtualSystem>'
          '<Item><rasd:ResourceType>4</rasd:ResourceType>'
          '<rasd:AllocationUnits>$kibUnits</rasd:AllocationUnits>'
          '<rasd:VirtualQuantity>2097152</rasd:VirtualQuantity></Item>'
          '</VirtualSystem></Envelope>';
      expect(OvfDescriptor.parse(xml).memoryMb, 2048);
    });

    test('absent RAM units default to MiB even when another item uses KiB', () {
      const xml =
          '<Envelope><VirtualSystem>'
          '<Item><rasd:ResourceType>4</rasd:ResourceType>'
          '<rasd:VirtualQuantity>1024</rasd:VirtualQuantity></Item>'
          '<Item><rasd:ResourceType>17</rasd:ResourceType>'
          '<rasd:AllocationUnits>$kibUnits</rasd:AllocationUnits>'
          '<rasd:VirtualQuantity>512</rasd:VirtualQuantity></Item>'
          '</VirtualSystem></Envelope>';
      expect(OvfDescriptor.parse(xml).memoryMb, 1024);
    });
  });
}
