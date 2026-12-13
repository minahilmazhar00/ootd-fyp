import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../state/wardrobe_state.dart';
import 'tag_pickers.dart';

/// Screen 07: "Add a piece". The photo is uploaded straight away so the AI can pre-fill
/// category, colour and material; the user confirms or corrects before saving.
class AddItemScreen extends ConsumerStatefulWidget {
  const AddItemScreen({super.key});

  @override
  ConsumerState<AddItemScreen> createState() => _AddItemScreenState();
}

enum _Stage { empty, tagging, tagged, failed }

class _AddItemScreenState extends ConsumerState<AddItemScreen> {
  final _picker = ImagePicker();
  final _name = TextEditingController();
  _Stage _stage = _Stage.empty;
  XFile? _photo;
  Item? _uploaded;
  String? _category, _colour, _material;
  String? _error;
  bool _saving = false;
  bool _submitted = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.xl, AppSpace.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            OotdButton.primary('Take a photo', icon: Icons.photo_camera_outlined,
                onPressed: () => Navigator.pop(context, ImageSource.camera)),
            const SizedBox(height: AppSpace.sm),
            OotdButton.secondary('Choose from library', icon: Icons.photo_library_outlined,
                onPressed: () => Navigator.pop(context, ImageSource.gallery)),
            const SizedBox(height: AppSpace.md),
            Text('Tip: lay the piece flat on a plain background for the best tags.', style: AppText.meta),
          ]),
        ),
      ),
    );
    if (source == null) return;
    final photo = await _picker.pickImage(source: source, maxWidth: 1600, imageQuality: 85);
    if (photo == null) return;
    // Replacing a photo: drop the previously uploaded copy first.
    if (_uploaded != null) await _discardUpload();
    setState(() {
      _photo = photo;
      _stage = _Stage.tagging;
      _error = null;
    });
    await _upload();
  }

  Future<void> _upload() async {
    try {
      final item = await ref.read(closetProvider.notifier).add(_photo!);
      if (!mounted) return;
      setState(() {
        _uploaded = item;
        _category = item.category;
        _colour = item.colour;
        _material = item.material;
        _stage = _Stage.tagged;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.failed;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _discardUpload() async {
    final item = _uploaded;
    _uploaded = null;
    if (item != null) {
      try {
        await ref.read(closetProvider.notifier).remove(item);
      } catch (_) {}
    }
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    if (_uploaded == null || _category == null) return;
    setState(() => _saving = true);
    try {
      final saved = await ref.read(closetProvider.notifier).edit(
            _uploaded!,
            name: _name.text.trim().isEmpty ? null : _name.text.trim(),
            category: _category,
            colour: _colour,
            material: _material,
          );
      _uploaded = null; // kept
      if (!mounted) return;
      showToast(context, '${saved.displayName} is in your closet');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showToast(context, '$e', icon: Icons.error_outline_rounded);
      }
    }
  }

  Future<bool> _confirmLeave() async {
    if (_uploaded == null) return true;
    final ok = await confirmDialog(
      context,
      title: 'Discard this piece?',
      message: "The photo you added won't be saved to your closet.",
      confirmLabel: 'Discard',
    );
    if (ok) await _discardUpload();
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final aiPercent = _uploaded?.confidence == null ? null : (_uploaded!.confidence! * 100).round();
    final alternatives = _uploaded?.alternatives.where((a) => a.category != _category).take(2).toList() ?? [];
    return PopScope(
      canPop: _uploaded == null,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        body: ScreenBody(
          bottom: OotdButton.primary(
            'Save item',
            loading: _saving,
            onPressed: _stage == _Stage.tagging ? null : _save,
          ),
          children: [
            const PageHeader(eyebrow: 'Closet / New item', title: 'Add a piece', showBack: true),
            const SizedBox(height: AppSpace.xl),
            _PhotoCard(stage: _stage, photo: _photo, aiPercent: aiPercent, onTap: _stage == _Stage.tagging ? null : _choosePhoto),
            if (_submitted && _uploaded == null && _stage != _Stage.tagging)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.sm, left: 4),
                child: Text('Add a photo of your piece first', style: AppText.meta.copyWith(color: AppColors.error)),
              ),
            if (_stage == _Stage.failed) ...[
              const SizedBox(height: AppSpace.md),
              SoftCard(
                color: AppColors.errorSoft,
                child: Row(children: [
                  const Icon(Icons.error_outline_rounded, color: AppColors.error),
                  const SizedBox(width: AppSpace.md),
                  Expanded(child: Text(_error ?? 'Upload failed', style: AppText.meta.copyWith(color: AppColors.error))),
                  SmallPillButton(label: 'Retry', onTap: () {
                    setState(() => _stage = _Stage.tagging);
                    _upload();
                  }),
                ]),
              ),
            ],
            const SizedBox(height: AppSpace.xl),
            OotdTextField(
              label: 'Item name',
              hint: 'e.g. favourite blue jeans',
              controller: _name,
              textInputAction: TextInputAction.done,
            ),
            PickerField(
              label: 'Category',
              hint: _stage == _Stage.tagging ? 'Reading your piece…' : 'Select category',
              value: _category == null ? null : capitalise(_category!),
              trailingNote: aiPercent != null && _category == _uploaded?.category
                  ? TagBadge('AI · $aiPercent% sure', color: aiPercent >= 50 ? AppColors.mint : AppColors.peach)
                  : null,
              errorText: _submitted && _uploaded != null && _category == null ? 'Choose a category' : null,
              onTap: () async {
                final c = await pickCategory(context, _category);
                if (c != null) setState(() => _category = c);
              },
            ),
            if (alternatives.isNotEmpty) ...[
              Text('Or is it…', style: AppText.meta),
              const SizedBox(height: AppSpace.sm),
              Wrap(spacing: AppSpace.sm, children: [
                for (final a in alternatives)
                  PillChip(capitalise(a.category), dense: true, color: AppColors.lilac,
                      onTap: () => setState(() => _category = a.category)),
              ]),
              const SizedBox(height: AppSpace.lg),
            ],
            PickerField(
              label: 'Colour',
              hint: _stage == _Stage.tagging ? 'Reading colours…' : 'Choose a colour',
              value: _colour == null ? null : capitalise(_colour!),
              leading: _colour == null ? null : ColourDot(_colour!),
              onTap: () async {
                final c = await pickColour(context, _colour);
                if (c != null) setState(() => _colour = c);
              },
            ),
            PickerField(
              label: 'Material',
              hint: 'Optional',
              value: _material == null ? null : capitalise(_material!),
              onTap: () async {
                final m = await pickMaterial(context, _material);
                if (m != null) setState(() => _material = m);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoCard extends StatelessWidget {
  final _Stage stage;
  final XFile? photo;
  final int? aiPercent;
  final VoidCallback? onTap;

  const _PhotoCard({required this.stage, required this.photo, required this.aiPercent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: photo == null ? 'Upload a photo' : 'Change photo',
      child: AnimatedContainer(
        duration: AppMotion.medium,
        height: 224,
        decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(AppRadii.xl)),
        clipBehavior: Clip.antiAlias,
        child: photo == null
            ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.add_rounded, size: 44, color: AppColors.cocoa),
                const SizedBox(height: AppSpace.sm),
                Text('Upload a photo', style: AppText.title),
                const SizedBox(height: 4),
                Text('Camera or photo library', style: AppText.meta),
              ])
            : Stack(fit: StackFit.expand, children: [
                Image.file(File(photo!.path), fit: BoxFit.cover),
                AnimatedOpacity(
                  duration: AppMotion.medium,
                  opacity: stage == _Stage.tagging ? 1 : 0,
                  child: Container(
                    color: AppColors.cocoa.withValues(alpha: 0.45),
                    alignment: Alignment.center,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const CircularProgressIndicator(color: AppColors.white, strokeWidth: 2.5),
                      const SizedBox(height: AppSpace.md),
                      Text('Reading your piece…', style: AppText.script(28, color: AppColors.white)),
                    ]),
                  ),
                ),
                if (stage == _Stage.tagged)
                  Positioned(
                    left: 12,
                    top: 12,
                    child: TagBadge(aiPercent == null ? 'Saved · tag it below' : 'AI tagged', color: AppColors.mint),
                  ),
                if (stage != _Stage.tagging)
                  const Positioned(right: 12, top: 12, child: TagBadge('Change photo', color: AppColors.white)),
              ]),
      ),
    );
  }
}
