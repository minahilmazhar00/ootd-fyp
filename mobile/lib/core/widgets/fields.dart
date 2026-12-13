import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'buttons.dart';

/// Label + white rounded text field ("Item name", "Email address").
class OotdTextField extends StatelessWidget {
  final String label;
  final String hint;
  final TextEditingController? controller;
  final String? Function(String?)? validator;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final Iterable<String>? autofillHints;
  final int maxLines;
  final List<TextInputFormatter>? inputFormatters;

  const OotdTextField({
    super.key,
    required this.label,
    required this.hint,
    this.controller,
    this.validator,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.suffix,
    this.autofillHints,
    this.maxLines = 1,
    this.inputFormatters,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.label),
          const SizedBox(height: AppSpace.sm),
          TextFormField(
            controller: controller,
            validator: validator,
            obscureText: obscure,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            onFieldSubmitted: onSubmitted,
            autofillHints: autofillHints,
            maxLines: maxLines,
            inputFormatters: inputFormatters,
            style: AppText.bodyInk,
            decoration: ootdInputDecoration(hint, suffix: suffix),
          ),
        ],
      ),
    );
  }
}

InputDecoration ootdInputDecoration(String hint, {Widget? suffix, Widget? prefix}) {
  OutlineInputBorder border([Color c = Colors.transparent, double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: AppText.body.copyWith(color: AppColors.hint),
    filled: true,
    fillColor: AppColors.surface,
    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: 15),
    suffixIcon: suffix,
    prefixIcon: prefix,
    border: border(),
    enabledBorder: border(),
    focusedBorder: border(AppColors.lilac, 2),
    errorBorder: border(AppColors.error),
    focusedErrorBorder: border(AppColors.error, 2),
    errorStyle: AppText.meta.copyWith(color: AppColors.error),
  );
}

/// Label + tappable white field that opens a picker ("Select category").
class PickerField extends StatelessWidget {
  final String label;
  final String hint;
  final String? value;
  final Widget? leading;
  final Widget? trailingNote;
  final VoidCallback onTap;
  final String? errorText;

  const PickerField({
    super.key,
    required this.label,
    required this.hint,
    required this.onTap,
    this.value,
    this.leading,
    this.trailingNote,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(label, style: AppText.label)),
            ?trailingNote,
          ]),
          const SizedBox(height: AppSpace.sm),
          Pressable(
            onTap: onTap,
            semanticLabel: '$label: ${value ?? hint}',
            child: Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadii.md),
                border: Border.all(color: errorText != null ? AppColors.error : Colors.transparent),
              ),
              child: Row(children: [
                if (leading != null) ...[leading!, const SizedBox(width: AppSpace.md)],
                Expanded(
                  child: Text(
                    value ?? hint,
                    style: value == null ? AppText.body.copyWith(color: AppColors.hint) : AppText.bodyInk,
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.muted),
              ]),
            ),
          ),
          if (errorText != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(errorText!, style: AppText.meta.copyWith(color: AppColors.error)),
            ),
        ],
      ),
    );
  }
}

/// Bottom sheet with a list of choices; returns the chosen value.
Future<T?> showChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required String Function(T) labelOf,
  Widget Function(T)? leadingOf,
  String Function(T)? groupOf,
  T? selected,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (context, controller) {
        final children = <Widget>[];
        String? lastGroup;
        for (final o in options) {
          final g = groupOf?.call(o);
          if (g != null && g != lastGroup) {
            children.add(Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.lg, AppSpace.xl, AppSpace.xs),
              child: Text(g.toUpperCase(), style: AppText.eyebrow),
            ));
            lastGroup = g;
          }
          final isSel = o == selected;
          children.add(ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
            leading: leadingOf?.call(o),
            title: Text(labelOf(o), style: AppText.bodyInk.copyWith(fontWeight: isSel ? FontWeight.w700 : FontWeight.w400)),
            trailing: isSel ? const Icon(Icons.check_rounded, color: AppColors.cocoa) : null,
            onTap: () => Navigator.pop(context, o),
          ));
        }
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.sm),
            child: Align(alignment: Alignment.centerLeft, child: Text(title, style: AppText.title)),
          ),
          Expanded(child: ListView(controller: controller, children: children)),
        ]);
      },
    ),
  );
}
