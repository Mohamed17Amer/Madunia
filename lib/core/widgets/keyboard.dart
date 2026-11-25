import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Escape = back (dialogs and sheets already close on Escape by themselves).
class EscapeToPop extends StatelessWidget {
  final Widget child;
  final bool Function() canPop;
  final VoidCallback pop;
  const EscapeToPop({super.key, required this.child, required this.canPop, required this.pop});

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (canPop()) pop();
      },
    },
    child: Focus(autofocus: true, skipTraversal: true, child: child),
  );
}

/// Keeps the cursor in the text field you were typing in.
/// On desktop / web, switching the keyboard language (Alt+Shift, Win+Space)
/// can drop the focus; this puts it back on the same field.
class FocusKeeper extends StatefulWidget {
  final Widget child;
  const FocusKeeper({super.key, required this.child});

  @override
  State<FocusKeeper> createState() => _FocusKeeperState();
}

class _FocusKeeperState extends State<FocusKeeper> {
  FocusNode? _lastText;
  bool get _enabled =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    if (_enabled) FocusManager.instance.addListener(_onFocus);
  }

  @override
  void dispose() {
    if (_enabled) FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  bool _isText(FocusNode? n) =>
      n?.context?.findAncestorStateOfType<EditableTextState>() != null;

  void _onFocus() {
    final f = FocusManager.instance.primaryFocus;
    if (_isText(f)) {
      _lastText = f;
      return;
    }
    final last = _lastText;
    // Focus fell to nothing (not moved to another widget): bring it back.
    final dropped = f == null || f == FocusManager.instance.rootScope || f.context == null;
    if (dropped && last != null && last.context != null && last.canRequestFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (last.context != null && FocusManager.instance.primaryFocus != last) {
          last.requestFocus();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
