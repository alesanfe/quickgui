# Keyboard navigation audit (ACC-02)

Formal tab-order verification for Quickgui. Orca-verification.md covers
screen-reader output; this protocol covers *reachability and order*:
every interactive element must be reachable by keyboard alone, in an
order that matches the visual flow, and focus must never be trapped or
lost.

## Automated baseline

`test/widget/keyboard_audit_test.dart` pins the contract: every dialog
and page below is pumped and driven through `Tab` presses, asserting
that (a) focus moves, (b) every focusable is visited before wrapping,
and (c) `Esc`/`Enter` trigger the expected dismiss/submit where wired.

The suite cannot measure *sense* of the order — the manual pass below
covers that.

## Global contract

| Context | Keys | Expected |
|---|---|---|
| Everywhere | `F1` | shortcut reference opens; `Esc` closes it |
| Everywhere | `Ctrl+1..7` | section switch (Home/Machines/Create/Downloads/Activity/Settings/Diagnostics) |
| Everywhere | `Ctrl+N`, `Ctrl+F`, `Ctrl+R` | new VM, focus filter, refresh |
| Dialogs | `Tab` / `Shift+Tab` | forward/back through fields→actions, wraps at ends |
| Dialogs | `Enter` in single-field dialogs | submits (validated fields) |
| Dialogs | `Esc` | cancels — must not trigger the destructive action |
| Console | `F11`, `Ctrl+Alt+G`, `Esc` | fullscreen, pointer grab, release |
| Lists | `Arrow keys` on VM rows | move selection without activating |

## Manual pass (~20 min, per release)

Drive each surface below with `Tab` only; write down the focus order
and compare against the visual top→down/left→right flow. A divergence
is a bug; a skipped focusable is a bug; a focus that leaves the modal
and lands behind the scrim is a bug.

### Priority surfaces

1. **Create wizard** — highest field density: name → OS → release →
   edition → options → footer buttons. Error banners must not steal
   focus.
2. **VM menu → Clone / Move / Delete** — destructive dialogs: first
   focus lands on the *safe* control (field or Cancel), never on the
   destructive button.
3. **Snapshot dialog** — tag field → create → per-row actions → close.
   Row buttons must be reachable without entering a nested tab group
   that needs Escape to leave.
4. **Settings dialogs** (conf-edit, pools, security panel) — dropdown
   fields participate in the same traversal as text fields.
5. **Hotplug / guest-agent / guest-browser dialogs** — mode toggles and
   per-row actions all reachable; the picker list scrolls by keyboard.
6. **Batch toolbar** — disabled buttons are skipped in traversal but
   still announced (DisabledReason semantics).
7. **Report-a-problem wizard** — step transitions must move focus into
   the new step (focus must not stay on the removed Next button).
8. **PIN lock dialog** — autofocus on the PIN field; failed attempts
   keep focus in the field.

### What "good" looks like

- The first Tab inside a dialog lands on the first editable field
  (autofocus where we set it: validated text dialogs, clone name, PIN,
  console text-send) or on Cancel for pure-confirmation dialogs.
- `Tab` never lands on decorative text, dividers or the scrim.
- Reaching the last actionable control wraps to the first — the modal
  boundary holds.
- After `Esc` or submit, focus returns to the control that opened the
  dialog (Flutter restores this automatically — verify on the VM menu).

## Findings register

| Date | Surface | Finding | Status |
|---|---|---|---|
| 2026-11-14 | Report-a-problem wizard | Step 0→1 switch stranded focus on the removed "Review diagnostics" button (and Back did the same in reverse). Fixed: each transition requests focus on the new step (Back / description field); step 0 now autofocuses the description field. Pinned by `keyboard_audit_test.dart` report-wizard group. | fixed |
| 2026-11-14 | Create wizard (Stepper) | Pressing Back on step 1 removed the Back control (step 0 has none) and stranded focus on a removed widget. A per-step Continue FocusNode is impossible — the Stepper mounts every step's controls in collapsed cross-fades — so transitions now focus a labelled container wrapping the step; Tab walks in naturally. Pinned by `create_wizard_test.dart`. | fixed |
| 2026-11-14 | PIN lock dialog | Wrong PIN popped the dialog and reported via snackbar — a keyboard user had to reopen the dialog to retry. The dialog now verifies inside itself: a rejected PIN keeps it open with an inline error and focus stays in the field. Extracted to `shared/dialogs/pin_dialog.dart`; pinned by `keyboard_audit_test.dart` PIN group. | fixed |
| 2026-11-14 | SSH connect dialog | No autofocus — the username field (primary field) required a manual Tab before typing. Fixed: `autofocus: true`; Tab traversal reaches fields and all action buttons, Esc dismisses. Pinned by `keyboard_audit_test.dart` ssh group. | fixed |
| 2026-11-14 | Clone-lab dialog | No autofocus — "Name prefix" (primary field) required a manual Tab. Fixed: `autofocus: true`. Dialog is a private manager method — verified by inspection; widget-level entry point pending refactor. | fixed |
| 2026-11-14 | Resize-disk dialog | The `SizeField` amount input had no autofocus — keyboard users landed on the dialog chrome. Fixed: `SizeField` gained an `autofocus` parameter wired to the inner `TextFormField`, enabled here. Pinned by `keyboard_audit_test.dart` size-field group. | fixed |
| 2026-11-14 | Hotplug dialog (USB/disk/detach) | No autofocus on the USB device field. Fixed: `autofocus: true` on the primary field. | fixed |
| 2026-11-14 | Quick conf-edit dialog | No autofocus — the first key's field (text or dropdown) now autofocuses (`e.key == keys.entries.first.key` on both branches). | fixed |
| 2026-11-14 | Guest file-transfer dialog | No autofocus on the Local path field. Fixed: `autofocus: true`. | fixed |
| 2026-11-14 | Edit-tags dialog | No autofocus on the tags field. Fixed: `autofocus: true`. | fixed |
| — | — | — | remaining surfaces pending manual pass |

## Known platform notes

- `FocusTraversalGroup` wraps the manager list so row-arrow navigation
  does not interleave with toolbar controls.
- Wayland/XWayland: `Ctrl+Alt+G` is sent to the app even when the
  pointer is grabbed — documented in the shortcut reference.
